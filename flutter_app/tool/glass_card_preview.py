#!/usr/bin/env python3
"""Generate a still preview of the liquid-glass refraction card.

This is the *shader-free* companion to the real render harness: it draws the
same scene the harness renders on device (wallpaper grid + glow patch, a rounded
glass surface over it) with the same optics the fragment program implements —
convex edge lensing, interior magnification, fresnel rim and the two slope-driven
specular highlights, combined at the reference's ~92% body tint.

It exists so reviewers have an image to look at even where CI artifacts or a
Flutter device are unavailable, and so the *shape* of the effect (rim bending,
highlight placement, edge darkening) can be reviewed without a renderer.

What it is not: a substitute for the real frame. The authoritative proof is the
harness output plus `probe_glass_refraction.py`'s measurement of those frames.

Output: PPM (no dependencies).  `python3 tool/glass_card_preview.py out.ppm`
The committed preview (`docs/images/liquid_glass_card_preview.png`) was produced
from this script's PPM output.
"""

from __future__ import annotations

import math
import sys

WIDTH, HEIGHT = 720, 420
CARD = (110, 210, 500, 170)  # left, top, width, height (logical px)
GLOW = (150, 248, 260, 96)   # the patch behind the glass
THICKNESS = 20.0
LENSING = 1.0
MAGNIFY = 0.045
SPECULAR = 0.85
SHININESS = 38.0
DISPERSION = 0.035
LIGHT = (-0.6, -0.8)
TINT = (0.956, 0.965, 1.0, 0.92)   # GlassTokens.light
RIM = (1.0, 1.0, 1.0, 0.80)


def backdrop(x: float, y: float) -> tuple[float, float, float]:
    """Wallpaper: gradient + grid + three blobs (same idea as the harness)."""
    u, v = x / WIDTH, y / HEIGHT
    r = 0.75 + 0.22 * u - 0.18 * v
    g = 0.83 + 0.10 * v - 0.12 * u
    b = 1.00 - 0.05 * u - 0.10 * v
    # grid
    if x % 28 < 1.6 or y % 28 < 1.6:
        r *= 0.82
        g *= 0.82
        b *= 0.84
    for cx, cy, radius, colour in (
        (WIDTH * 0.16, HEIGHT * 0.22, 95, (1.00, 0.48, 0.66)),
        (WIDTH * 0.85, HEIGHT * 0.30, 80, (0.42, 0.61, 1.00)),
        (WIDTH * 0.30, HEIGHT * 0.78, 90, (1.00, 0.78, 0.34)),
    ):
        d = math.hypot(x - cx, y - cy)
        if d < radius:
            t = (1 - d / radius) ** 0.7
            r, g, b = r * (1 - t) + colour[0] * t, g * (1 - t) + colour[1] * t, b * (1 - t) + colour[2] * t
    # glow patch behind the glass
    gx, gy, gw, gh = GLOW
    if gx <= x <= gx + gw and gy <= y <= gy + gh:
        t = (x - gx) / gw
        r, g, b = 0.85 * (1 - t) + 0.11 * t, 0.11 * (1 - t) + 0.66 * t, 0.37 * (1 - t) + 0.42 * t
    return r, g, b


def sd_round_rect(px: float, py: float, hw: float, hh: float, radius: float) -> float:
    qx, qy = abs(px) - hw + radius, abs(py) - hh + radius
    return (math.hypot(max(qx, 0.0), max(qy, 0.0))
            + min(max(qx, qy), 0.0) - radius)


def shade(x: float, y: float) -> tuple[int, int, int] | None:
    left, top, w, h = CARD
    hw, hh = w / 2, h / 2
    px, py = x - (left + hw), y - (top + hh)
    radius = min(28.0, min(hw, hh))
    d = sd_round_rect(px, py, hw, hh, radius)
    if d > 0.5:
        return None
    alpha = max(0.0, min(1.0, 0.5 - d))

    # Outward normal from the SDF gradient.
    e = 0.75
    gx = (sd_round_rect(px + e, py, hw, hh, radius) - sd_round_rect(px - e, py, hw, hh, radius))
    gy = (sd_round_rect(px, py + e, hw, hh, radius) - sd_round_rect(px, py - e, hw, hh, radius))
    length = math.hypot(gx, gy)
    nx, ny = (gx / length, gy / length) if length > 1e-4 else (0.0, 0.0)

    depth = max(-d, 0.0)
    s = min(1.0, depth / THICKNESS)
    inv = 1.0 - s
    height = math.sqrt(max(1.0 - inv * inv, 0.0))
    slope = min(inv / max(math.sqrt(max(1.0 - inv * inv, 1e-3)), 0.05), 4.0) if s < 1 else 0.0

    # Refraction: pull content from inside the shape along the normal.
    bend = (inv ** 2) * LENSING * THICKNESS
    shift_x, shift_y = -nx * bend, -ny * bend
    # Interior magnification toward the centre.
    shift_x += -px * MAGNIFY * height
    shift_y += -py * MAGNIFY * height
    # Simple dispersion: sample the red/blue slightly differently.
    r, g, b = backdrop(x + shift_x * (1 + DISPERSION), y + shift_y * (1 + DISPERSION))
    _r2, g, _b_far = backdrop(x + shift_x, y + shift_y)
    _r3, _g2, b = backdrop(x + shift_x * (1 - DISPERSION), y + shift_y * (1 - DISPERSION))

    # Body tint, thinner at the rim so refraction shows.
    mix = TINT[3] * (0.5 + 0.5 * height)
    r, g, b = r * (1 - mix) + TINT[0] * mix, g * (1 - mix) + TINT[1] * mix, b * (1 - mix) + TINT[2] * mix
    # Contrast aid on the refracting band.
    band = (1 - min(1.0, s)) * 0.25
    r, g, b = r * (1 - 0.22 * band), g * (1 - 0.22 * band), b * (1 - 0.22 * band)

    # Lighting, identical formulation to the shader.
    nz = 1.0
    ln = math.sqrt(LIGHT[0] ** 2 + LIGHT[1] ** 2 + 0.55 ** 2)
    lx, ly, lz = LIGHT[0] / ln, LIGHT[1] / ln, 0.55 / ln
    nx3, ny3 = nx * slope * 0.9, ny * slope * 0.9
    nn = math.sqrt(nx3 ** 2 + ny3 ** 2 + nz ** 2)
    nx3, ny3, nz3 = nx3 / nn, ny3 / nn, nz / nn
    hx, hy, hz = lx, ly, lz + 1.0
    hn = math.sqrt(hx ** 2 + hy ** 2 + hz ** 2)
    dot = max(0.0, (nx3 * hx + ny3 * hy + nz3 * hz) / hn)
    edge_mask = 1.0 - min(1.0, s)
    spec = (dot ** SHININESS) * SPECULAR * edge_mask
    l2 = (-lx, -ly, lz)
    h2 = (l2[0], l2[1], l2[2] + 1.0)
    h2n = math.sqrt(h2[0] ** 2 + h2[1] ** 2 + h2[2] ** 2)
    dot2 = max(0.0, (nx3 * h2[0] + ny3 * h2[1] + nz3 * h2[2]) / h2n)
    spec2 = (dot2 ** SHININESS) * SPECULAR * 0.55 * edge_mask
    r, g, b = r + spec + spec2, g + spec + spec2, b + spec + spec2

    fres = ((1 - nz3) ** 2.5) * RIM[3]
    r, g, b = r * (1 - fres) + RIM[0] * fres, g * (1 - fres) + RIM[1] * fres, b * (1 - fres) + RIM[2] * fres
    if depth < 1.6:
        rimline = (1 - depth / 1.6) * 0.22 * RIM[3]
        r, g, b = r + rimline, g + rimline, b + rimline

    r, g, b = (max(0.0, min(1.0, c)) for c in (r, g, b))
    # Composite over the backdrop with the shape's coverage.
    br, bg, bb = backdrop(x, y)
    return (
        int(255 * (r * alpha + br * (1 - alpha))),
        int(255 * (g * alpha + bg * (1 - alpha))),
        int(255 * (b * alpha + bb * (1 - alpha))),
    )


def main(argv):
    out = argv[1] if len(argv) > 1 else "glass_card_preview.ppm"
    pixels = bytearray()
    for y in range(HEIGHT):
        for x in range(WIDTH):
            shaded = shade(float(x), float(y))
            if shaded is None:
                r, g, b = backdrop(float(x), float(y))
                shaded = (int(255 * r), int(255 * g), int(255 * b))
            pixels += bytes(shaded)
    with open(out, "wb") as handle:
        handle.write(b"P6\n%d %d\n255\n" % (WIDTH, HEIGHT))
        handle.write(bytes(pixels))
    print(f"wrote {out} ({WIDTH}x{HEIGHT})")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

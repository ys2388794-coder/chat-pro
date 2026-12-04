#!/usr/bin/env python3
"""Locate the glass and measure whether it actually refracts.

Input: the render harness report (`report.json`) written by
`flutter_app/test/glass_render_test.dart`, plus the raw `<case>.ppm` frames it
writes next to it. Works on plain CPython with no third-party packages because
the CI runner cannot be assumed to have numpy/Pillow.

Why this exists: an automated `flutter test` frame can be a flat Material 3
surface (no shader runtime), a flat-tint fake or real refraction, and the PNGs
are not reachable from every review context. This script turns the geometry in
the report into numbers:

  * it finds the glass silhouette (rows/columns where the frame differs from the
    surrounding cells), which is independent of the widget tree, and
  * inside that silhouette it measures **row-shift consistency**: in real
    refraction, grid lines and blob edges seen through the lens are displaced
    coherently from one row to the next; a flat tint moves nothing, and an
    unrelated pattern has no such coherence.

Exit code is always 0 (this is a diagnostic), but every case gets a VERDICT
line that the workflow surfaces as a check notice.
"""

from __future__ import annotations

import json
import os
import sys

ROW_STEP = 2          # scan every 2nd row inside the glass silhouette
EDGE_RATIO = 0.10     # a pixel is an "edge" above this fraction of the max step
SHIFT_WINDOW = 6      # +/- pixels searched when matching consecutive rows


def read_ppm(path: str):
    """Minimal binary P6 reader -> (width, height, channels, bytes)."""
    with open(path, "rb") as handle:
        data = handle.read()
    if not data.startswith(b"P6"):
        raise ValueError("not a binary PPM")
    fields = []
    index = 2
    while len(fields) < 3:
        while index < len(data) and data[index:index + 1].isspace():
            index += 1
        if data[index:index + 1] == b"#":
            while index < len(data) and data[index:index + 1] not in (b"\n", b"\r"):
                index += 1
            continue
        start = index
        while index < len(data) and not data[index:index + 1].isspace():
            index += 1
        fields.append(int(data[start:index]))
    index += 1  # single whitespace after maxval
    width, height, _maxval = fields
    return width, height, data[index:]


def luma_rows(width: int, height: int, pixels: bytes) -> list[list[float]]:
    """Downsampled luma per row (every pixel, but computed in C-ish tight loops)."""
    rows = []
    for y in range(height):
        offset = y * width * 3
        row = pixels[offset:offset + width * 3]
        rows.append([0.2126 * row[i] + 0.7152 * row[i + 1] + 0.0722 * row[i + 2]
                     for i in range(0, len(row), 3)])
    return rows


DEFAULT_CAPTURE_RATIO = 2.0  # fallback if the report predates the field


def find_silhouette(rows, width, height, hint, capture_ratio=DEFAULT_CAPTURE_RATIO):
    """Vertical extent of the glass, from a widget-tree hint or from contrast."""
    if hint and len(hint) == 4 and hint[3] > 4:
        # report.json carries logical-pixel rects; the frame is larger by the
        # capture ratio the harness reported.
        scale = capture_ratio
        top = max(0, int(hint[1] * scale) - 4)
        bottom = min(height, int((hint[1] + hint[3]) * scale) + 4)
        return top, bottom, f"widget-geometry x{scale:.2f}"
    # Fallback: the last quarter of the frame is where the bottom chrome lives;
    # pick the band with the strongest row-to-row change.
    best, best_score = (int(height * 0.6), int(height * 0.95)), -1.0
    for top in range(int(height * 0.45), int(height * 0.9), 4):
        bottom = min(height, top + max(8, height // 12))
        score = 0.0
        for y in range(top + 1, bottom):
            score += sum(abs(rows[y][x] - rows[y - 1][x]) for x in range(0, width, 4))
        if score > best_score:
            best_score, best = score, (top, bottom)
    return best[0], best[1], "contrast-fallback"


def edge_columns(row, threshold):
    return [x for x in range(1, len(row) - 1)
            if abs(row[x + 1] - row[x - 1]) > threshold]


def gradient_density(rows, top, bottom, threshold):
    """Edge pixels per row: how much structure the band still shows."""
    top = max(0, top)
    bottom = min(len(rows), bottom)
    total = 0
    count = 0
    for y in range(top, bottom, ROW_STEP):
        total += len(edge_columns(rows[y], threshold))
        count += 1
    return total / max(1, count)


def row_shifts(rows, top, bottom, threshold):
    """Row-to-row displacement of the edge pattern (vertical lensing).

    A lens squeezes/stretches content along the radius as you move across the
    band, so consecutive rows of the same pattern are displaced by a coherent
    amount. A flat tint has no edges at all; unrelated noise has edges that jump
    around incoherently.
    """
    shifts = []
    for y in range(top + ROW_STEP, bottom, ROW_STEP):
        prev = edge_columns(rows[y - ROW_STEP], threshold)
        cur = edge_columns(rows[y], threshold)
        if len(prev) < 3 or len(cur) < 3:
            continue
        diffs = []
        for x in cur[::max(1, len(cur) // 40)]:
            best = min((abs(x - p), x - p) for p in prev)
            if best[0] <= SHIFT_WINDOW:
                diffs.append(best[1])
        if len(diffs) >= 3:
            # The lens profile is parabolic across the band, so row-to-row
            # displacement *grows* toward the rim: what is coherent is the sign
            # (and near-equality) of consecutive displacements, not one constant
            # value for the whole band.
            same_sign = sum(1 for d in diffs if d >= 0) / len(diffs)
            agreement = max(same_sign, 1 - same_sign)
            mean = sum(diffs) / len(diffs)
            shifts.append((abs(mean), agreement, len(diffs)))
    return shifts


def analyse(case):
    name = case.get("case", "?")
    ppm = os.path.join("/tmp/glass_shots", name + ".ppm")
    if not os.path.exists(ppm):
        return name, "NO-FRAME", "no PPM written for this case"
    width, height, pixels = read_ppm(ppm)
    rows = luma_rows(width, height, pixels)
    ratio = float(case.get("capturePixelRatio") or DEFAULT_CAPTURE_RATIO)
    top, bottom, source = find_silhouette(
        rows, width, height, case.get("barRect"), ratio)
    band = rows[top:bottom]
    peak = max((max(row) - min(row) for row in band), default=0.0)
    threshold = max(2.0, peak * EDGE_RATIO)

    bottom = min(bottom, height)
    inside = gradient_density(rows, top, bottom, threshold)
    # Reference: the wallpaper just above the glass, same width.
    ref_top = max(0, top - max(8, bottom - top))
    outside = gradient_density(rows, ref_top, max(ref_top + 1, top - 1), threshold)

    shifts = row_shifts(rows, top, bottom, threshold)
    moved = [s for s in shifts if s[0] >= 0.5 and s[1] >= 0.75]
    coherence = len(moved) / len(shifts) if shifts else 0.0
    mean_shift = sum(s[0] for s in moved) / len(moved) if moved else 0.0
    # "Structure retained" = the pattern survives through the glass. Only used
    # to catch a flat tint (which destroys it); the vertical band is dense with
    # UI text, so retention alone must not gate the verdict.
    retention = inside / outside if outside > 0.5 else 0.0

    detail = (f"band y={top}..{bottom} ({source}) {width}x{height}, "
              f"edge/row inside {inside:.1f} vs wallpaper {outside:.1f} "
              f"(retention {retention:.2f}), coherent bent rows "
              f"{len(moved)}/{len(shifts)} ({coherence:.0%}), "
              f"mean displacement {mean_shift:.2f}px, "
              f"distinctColours={case.get('distinctColors')}")
    if retention < 0.30:
        # The band has almost none of the wallpaper's structure: flat fill.
        return name, "NOT-REFRACTING", detail + " :: band shows no structure (flat tint)"
    if coherence >= 0.10 and mean_shift >= 0.5:
        return name, "REFRACTION", detail
    return name, "NOT-REFRACTING", detail + " :: structure present but not displaced like a lens"


def main(argv):
    if len(argv) < 2:
        print("usage: probe_glass_refraction.py <report.json>")
        return 2
    with open(argv[1], "r", encoding="utf-8") as handle:
        report = json.load(handle)
    verdicts = {}
    for case in report:
        name, verdict, detail = analyse(case)
        verdicts.setdefault(verdict, []).append(name)
        print(f"GLASS-PROBE {name}: {verdict} :: {detail} "
              f"(renderPath={case.get('renderPath')}, tier={case.get('tier')})")
    summary = ", ".join(f"{k}={len(v)}" for k, v in sorted(verdicts.items()))
    print(f"GLASS-PROBE SUMMARY {summary}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

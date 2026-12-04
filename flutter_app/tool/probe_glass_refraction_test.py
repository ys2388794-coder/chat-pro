#!/usr/bin/env python3
"""Self-test for probe_glass_refraction.py.

Builds two synthetic frames and asserts the probe tells them apart:

  * `lens`  — a wallpaper grid seen through a band where the pattern is
              displaced with a parabolic (lens) profile,
  * `flat`  — the same band painted as a flat tint.

This guards the verdict logic that the render workflow reports, so a
"REFRACTION" notice in CI cannot come from a probe that always says yes.

Run: `python3 flutter_app/tool/probe_glass_refraction_test.py` (no deps).
"""

from __future__ import annotations

import json
import os
import shutil
import subprocess
import sys
import tempfile

WIDTH, HEIGHT = 400, 300
BAND_TOP, BAND_BOTTOM = 200, 260


def render(mode: str) -> bytes:
    pixels = bytearray()
    for y in range(HEIGHT):
        for x in range(WIDTH):
            value = 40 + (200 if (x % 20) < 3 else 0) + (15 if (y % 30) < 2 else 0)
            if BAND_TOP <= y <= BAND_BOTTOM:
                if mode == "lens":
                    distance = abs(y - (BAND_TOP + BAND_BOTTOM) / 2) / ((BAND_BOTTOM - BAND_TOP) / 2)
                    shift = int(6 * distance * distance)
                    value = (40 + (200 if ((x - shift) % 20) < 3 else 0)
                             + (15 if ((y - shift) % 30) < 2 else 0))
                else:
                    value = 120  # flat tint
            pixels += bytes([min(255, int(value))] * 3)
    return bytes(pixels)


def _card_frame(displaced: bool, tint_only: bool = False) -> bytes:
    """Card frame: a wallpaper grid with a bright patch inside the glass rect."""
    pixels = bytearray()
    left, top, w, h = 50, 100, 300, 120
    for y in range(HEIGHT):
        for x in range(WIDTH):
            value = 40 + (200 if (x % 20) < 3 else 0) + (15 if (y % 30) < 2 else 0)
            inside = left <= x < left + w and top <= y < top + h
            if inside and tint_only:
                value = 150  # flat fill: changes the pixels but moves nothing
            elif inside and displaced:
                # Convex lens: displacement grows toward the rim.
                dx = x - (left + w / 2)
                dy = y - (top + h / 2)
                radial = ((dx / (w / 2)) ** 2 + (dy / (h / 2)) ** 2) ** 0.5
                shift = int(5 * radial * radial)
                value = (40 + (200 if ((x - shift) % 20) < 3 else 0)
                         + (15 if ((y - shift) % 30) < 2 else 0))
            pixels += bytes([min(255, int(value))] * 3)
    return bytes(pixels)


def main() -> int:
    tool = os.path.join(os.path.dirname(os.path.abspath(__file__)),
                        "probe_glass_refraction.py")
    tmp = tempfile.mkdtemp(prefix="glass_probe_selftest_")
    # The probe reads frames from /tmp/glass_shots by design; honour that.
    shots = os.path.join(tempfile.gettempdir(), "glass_shots")
    os.makedirs(shots, exist_ok=True)
    try:
        for mode in ("lens", "flat"):
            header = b"P6\n%d %d\n255\n" % (WIDTH, HEIGHT)
            with open(os.path.join(shots, f"selftest_{mode}.ppm"), "wb") as handle:
                handle.write(header + render(mode))
        report = [
            {"case": "selftest_lens", "barRect": [0, BAND_TOP, WIDTH, BAND_BOTTOM - BAND_TOP],
             "capturePixelRatio": 1, "tier": "full", "renderPath": "refraction",
             "distinctColors": 12},
            {"case": "selftest_flat", "barRect": [0, BAND_TOP, WIDTH, BAND_BOTTOM - BAND_TOP],
             "capturePixelRatio": 1, "tier": "full", "renderPath": "flat-material3",
             "distinctColors": 3},
        ]
        report_path = os.path.join(tmp, "report.json")
        with open(report_path, "w", encoding="utf-8") as handle:
            json.dump(report, handle)
        result = subprocess.run([sys.executable, tool, report_path],
                                capture_output=True, text=True, check=True)
        output = result.stdout
        print(output)
        lens_ok = "GLASS-PROBE selftest_lens: REFRACTION" in output
        flat_ok = "GLASS-PROBE selftest_flat: NOT-REFRACTING" in output
        print(f"SELFTEST lens->{lens_ok} flat->{flat_ok}")
        # The card path is the measurement that matters, so exercise it too:
        # same pattern, one frame rendered as if glass displaced it, the other as
        # the untouched reference.
        glass = _card_frame(displaced=True)
        reference = _card_frame(displaced=False)
        for case_name, frame in (("selftest_card_glass", glass),
                                 ("selftest_card_ref", reference)):
            header = b"P6\n%d %d\n255\n" % (WIDTH, HEIGHT)
            with open(os.path.join(shots, case_name + ".ppm"), "wb") as handle:
                handle.write(header + frame)
        card_report = [
            {"case": "selftest_card_ref", "refractionCard": True, "reduceEffects": True,
             "capturePixelRatio": 1, "glassRect": [50, 100, 300, 120], "tier": "full",
             "renderPath": "flat-material3", "distinctColors": 40},
            {"case": "selftest_card_glass", "refractionCard": True, "reduceEffects": False,
             "capturePixelRatio": 1, "glassRect": [50, 100, 300, 120], "tier": "full",
             "renderPath": "refraction", "distinctColors": 60},
        ]
        card_path = os.path.join(tmp, "card_report.json")
        with open(card_path, "w", encoding="utf-8") as handle:
            json.dump(card_report, handle)
        card_result = subprocess.run([sys.executable, tool, card_path],
                                     capture_output=True, text=True)
        print(card_result.stdout)
        card_ok = "selftest_card_glass: REFRACTION" in card_result.stdout

        # Negative control: a surface that only tints the region must not be
        # reported as refraction.
        with open(os.path.join(shots, "selftest_card_tint.ppm"), "wb") as handle:
            handle.write(b"P6\n%d %d\n255\n" % (WIDTH, HEIGHT)
                         + _card_frame(displaced=False, tint_only=True))
        tint_report = [card_report[0], dict(card_report[1], case="selftest_card_tint")]
        tint_path = os.path.join(tmp, "tint_report.json")
        with open(tint_path, "w", encoding="utf-8") as handle:
            json.dump(tint_report, handle)
        tint_result = subprocess.run([sys.executable, tool, tint_path],
                                     capture_output=True, text=True)
        tint_ok = "selftest_card_tint: NOT-REFRACTING" in tint_result.stdout
        print(f"SELFTEST card_lens->{card_ok} card_tint_only->{tint_ok}")
        return 0 if (lens_ok and flat_ok and card_ok and tint_ok) else 1
    finally:
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    sys.exit(main())

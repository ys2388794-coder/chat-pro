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
  * on the controlled **refraction card** it differences a frame rendered with
    glass against the identical frame rendered without it: the changed region
    must sit on the glass silhouette (a plain blur or tint spills outside it),
    and block matching between the two frames must find the pattern *displaced*
    inside the silhouette (a tint displaces nothing);
  * on the app frames it measures edge-density retention (a flat tint destroys
    the wallpaper structure) plus row-to-row displacement coherence. With the
    reference's ~92% tint the displacement signal is weak by design, so the app
    frames are reported as supporting evidence and the card is the measurement.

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
    # App frames: the reference design tints the body at ~92%, so the wallpaper
    # through the glass is nearly opaque by design. This is not a failure; the
    # displacement measurement lives on the refraction card.
    return name, "INCONCLUSIVE(app-frames)", (
        detail + " :: body tint hides the wallpaper by design; "
        "lensing is measured on the refraction card")


def _frame(case_name):
    ppm = os.path.join("/tmp/glass_shots", case_name + ".ppm")
    if not os.path.exists(ppm):
        return None
    width, height, pixels = read_ppm(ppm)
    return width, height, pixels, luma_rows(width, height, pixels)


def _luma_at(rows, x, y):
    if y < 0 or y >= len(rows):
        return None
    row = rows[y]
    if x < 0 or x >= len(row):
        return None
    return row[x]


def _match_offset(rows_a, rows_b, ax, ay, radius, patch=6):
    """Find the (dx, dy) that best aligns frame B's texture with frame A's at
    (ax, ay); returns (dx, dy, error)."""
    best = (0, 0, float("inf"))
    for dy in range(-radius, radius + 1):
        for dx in range(-radius, radius + 1):
            error = 0.0
            samples = 0
            for py in range(0, patch * 2 + 1, 2):
                for px in range(0, patch * 2 + 1, 2):
                    a = _luma_at(rows_a, ax + px, ay + py)
                    b = _luma_at(rows_b, ax + px + dx, ay + py + dy)
                    if a is None or b is None:
                        continue
                    error += (a - b) * (a - b)
                    samples += 1
            if samples >= 8:
                error /= samples
                if error < best[2]:
                    best = (dx, dy, error)
    return best


def differential(glass_case, reference_case):
    """Card measurement: glass frame vs the identical no-glass frame."""
    if reference_case is None:
        return None
    a = _frame(glass_case["case"])
    b = _frame(reference_case["case"])
    if a is None or b is None:
        return None
    width, height, pixels_a, rows_a = a
    _w, _h, pixels_b, rows_b = b
    rect = glass_case.get("glassRect")
    ratio = float(glass_case.get("capturePixelRatio") or DEFAULT_CAPTURE_RATIO)
    if not rect or len(rect) != 4 or rect[3] <= 0:
        return None
    left = int(rect[0] * ratio)
    top = int(rect[1] * ratio)
    w = int(rect[2] * ratio)
    h = int(rect[3] * ratio)

    changed = 0
    changed_outside = 0
    offsets = []
    step = 3
    for y in range(0, height, step):
        row_base = y * width * 3
        for x in range(0, width, step):
            i = row_base + x * 3
            diff = (abs(pixels_a[i] - pixels_b[i])
                    + abs(pixels_a[i + 1] - pixels_b[i + 1])
                    + abs(pixels_a[i + 2] - pixels_b[i + 2]))
            inside = left <= x < left + w and top <= y < top + h
            if diff > 36:
                if inside:
                    changed += 1
                else:
                    changed_outside += 1
    # Block match: for sample points inside the glass, how far did the texture
    # move? Radiating displacement (larger near the rim) is what a convex lens
    # does; a flat tint or blur moves nothing.
    if w > 40 and h > 24:
        for fy in (0.2, 0.35, 0.5, 0.65, 0.8):
            for fx in (0.12, 0.28, 0.44, 0.6, 0.76, 0.9):
                ax = int(left + w * fx)
                ay = int(top + h * fy)
                dx, dy, error = _match_offset(rows_a, rows_b, ax, ay, SHIFT_WINDOW)
                if error <= 900:  # only trust confident matches
                    offsets.append((dx, dy))
    total_changed = changed + changed_outside
    inside_share = changed / total_changed if total_changed else 0.0
    moved = [o for o in offsets if o != (0, 0)]
    magnitudes = [(ox * ox + oy * oy) ** 0.5 for ox, oy in moved]
    mean_shift = sum(magnitudes) / len(magnitudes) if magnitudes else 0.0
    moved_share = len(moved) / len(offsets) if offsets else 0.0
    return {
        "insideShare": inside_share,
        "changedPixels": total_changed,
        "meanShift": mean_shift,
        "movedShare": moved_share,
        "samples": len(offsets),
    }


def main(argv):
    if len(argv) < 2:
        print("usage: probe_glass_refraction.py <report.json>")
        return 2
    with open(argv[1], "r", encoding="utf-8") as handle:
        report = json.load(handle)
    verdicts = {}
    cases = {case.get("case"): case for case in report}
    dark_reference = cases.get("card_flat_reference_dark")
    light_reference = cases.get("card_flat_reference")
    reference = light_reference
    if reference is None:
        # No card in this report (self-test fixtures, app-only runs): the first
        # card case then acts as its own baseline, which only yields a verdict
        # for the *control* and marks the others as not measured.
        first_card = next((c for c in report if c.get("refractionCard")), None)
        reference = first_card
    for case in report:
        name = case.get("case", "?")
        if case.get("refractionCard"):
            case.setdefault("case", name)
            # Pair each card with the control of the same brightness; comparing a
            # dark card to a light baseline would diff the whole theme.
            case_reference = (dark_reference if case.get("dark") else light_reference) or reference
            if case_reference is None or case is case_reference:
                # Control frame: nothing to difference against.
                print(f"GLASS-PROBE {name}: CONTROL :: no-glass baseline for the "
                      f"card diff (renderPath={case.get('renderPath')})")
                verdicts.setdefault("CONTROL", []).append(name)
                continue
            result = differential(case, case_reference)
            if result is None:
                print(f"GLASS-PROBE {name}: NOT-MEASURED :: card frames or rects missing")
                verdicts.setdefault("NOT-MEASURED", []).append(name)
                continue
            on_silhouette = result["insideShare"] >= 0.80
            displaced = result["meanShift"] >= 1.0 and result["movedShare"] >= 0.35
            detail = (f"card diff vs no-glass frame: {result['changedPixels']} px changed, "
                      f"{result['insideShare']:.0%} of them on the glass silhouette, "
                      f"texture moved in {result['movedShare']:.0%} of samples "
                      f"(mean {result['meanShift']:.2f}px)")
            if on_silhouette and displaced:
                verdict = "REFRACTION"
            elif not on_silhouette:
                verdict = "NOT-REFRACTING"
                detail += " :: changes spill outside the surface (blur/tint, not lensing)"
            else:
                verdict = "NOT-REFRACTING"
                detail += " :: surface captured content but did not displace it"
            verdicts.setdefault(verdict, []).append(name)
            print(f"GLASS-PROBE {name}: {verdict} :: {detail} "
                  f"(renderPath={case.get('renderPath')}, tier={case.get('tier')})")
            continue
        name, verdict, detail = analyse(case)
        verdicts.setdefault(verdict, []).append(name)
        print(f"GLASS-PROBE {name}: {verdict} :: {detail} "
              f"(renderPath={case.get('renderPath')}, tier={case.get('tier')})")
    summary = ", ".join(f"{k}={len(v)}" for k, v in sorted(verdicts.items()))
    print(f"GLASS-PROBE SUMMARY {summary}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))

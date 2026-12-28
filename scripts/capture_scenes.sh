#!/usr/bin/env bash
# Capture the glass scenes off the emulator's own framebuffer.
#
# `toImage` on a RepaintBoundary cannot capture the liquid-glass layer: the
# layer is drawn on Flutter GPU outside the widget's own picture, so the capture
# either comes back without the glass or throws. The screen itself is the
# truth, so the test prints SCENE|<name> and holds the frame, and this script
# waits for that line and takes a screenshot with adb.
#
# Usage: capture_scenes.sh <log path> <output dir> <device> <scene> [scene...]
set -u

log="$1"
out="$2"
device="$3"
shift 3
mkdir -p "$out"

status=0
for scene in "$@"; do
  found=0
  for _ in $(seq 1 180); do
    if grep -q "SCENE|${scene}" "$log" 2>/dev/null; then
      found=1
      break
    fi
    sleep 1
  done
  if [ "$found" != "1" ]; then
    echo "scene $scene never appeared in the log"
    status=1
    continue
  fi
  # A beat for the frame to settle, then the real pixels.
  sleep 1
  if adb -s "$device" exec-out screencap -p > "$out/$scene.png" 2>/dev/null; then
    size=$(wc -c < "$out/$scene.png")
    echo "captured $scene ($size bytes)"
    if [ "$size" -lt 2000 ]; then
      echo "  $scene is too small to be a screenshot"
      status=1
    fi
  else
    echo "screencap failed for $scene"
    status=1
  fi
done

ls -la "$out" || true
exit "$status"

#!/usr/bin/env bash
# Photograph the visual test's scenes off the emulator's own framebuffer.
#
# Why the framebuffer: `toImage` on a RepaintBoundary cannot capture the
# liquid-glass layer, because Flutter GPU draws it outside the widget's own
# picture. The screen itself is the truth, so the test prints `SCENE|<name>`
# and holds the frame while this script shoots it with adb.
#
# Why logcat: `flutter test` writes its log into a pipe that is flushed in
# blocks, so a marker the test prints can sit in that buffer for minutes. The
# same `print` also reaches Android's log, which streams as it happens, so the
# marker is read from there instead of from the log file.
#
# Usage: capture_scenes.sh <device> <output dir> <scene> [scene...]
set -u

device="$1"
out="$2"
shift 2
mkdir -p "$out"

# A marker left over from an earlier run must not be mistaken for this one.
adb -s "$device" logcat -c >/dev/null 2>&1 || true

status=0
first=1
for scene in "$@"; do
  if [ "$first" = "1" ]; then
    # The first scene waits out the Gradle build and the install.
    window=1500
    first=0
  else
    window=240
  fi
  found=0
  for _ in $(seq 1 "$window"); do
    if adb -s "$device" logcat -d 2>/dev/null | grep -q "SCENE|${scene}"; then
      found=1
      break
    fi
    sleep 1
  done
  if [ "$found" != "1" ]; then
    echo "scene $scene never appeared on the device log"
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

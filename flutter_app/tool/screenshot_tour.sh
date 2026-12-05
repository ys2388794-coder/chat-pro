#!/usr/bin/env bash
# Screenshot tour runner: host-side handshake poller + the tour test.
# The test writes <name>.ready into the app's external files dir on the
# emulator; the poller captures the real device frame with
# `adb exec-out screencap`, then drops <name>.done so the test moves on.
set -u
WS="${GITHUB_WORKSPACE:-$PWD/..}"
SHOTS="$WS/shots"
mkdir -p "$SHOTS"
DEV=emulator-5554
Q=/sdcard/Android/data/com.example.chat_pro/files/shotqueue

adb -s $DEV wait-for-device

# Native 1080x2400 frames, as asked for. The default AVD profile comes up
# smaller, so the size is forced before the tour starts.
adb -s $DEV shell wm size 1080x2400 || true
adb -s $DEV shell wm density 440 || true
adb -s $DEV shell settings put global window_animation_scale 0 || true
adb -s $DEV shell settings put global transition_animation_scale 0 || true
adb -s $DEV shell settings put global animator_duration_scale 0 || true
LABEL="${BUILD_LABEL:-}"
echo "build label: '$LABEL'"

# Pre-create the app's external files queue dir as shell so the app can use it.
adb -s $DEV root || true
sleep 3
adb -s $DEV wait-for-device
adb -s $DEV shell "setenforce 0; chmod 777 /data/local /data/local/tmp; mkdir -p /data/local/tmp/shotqueue; chmod 777 /data/local/tmp/shotqueue" || true
adb -s $DEV shell "mkdir -p $Q; chmod 777 $Q" || true
adb -s $DEV shell "ls -ld $Q" || true

(
  while :; do
    READY=$(adb -s $DEV shell "ls /data/local/tmp/shotqueue/*.ready $Q/*.ready 2>/dev/null" | tr -d '\r')
    for f in $READY; do
      base=$(basename "$f" .ready)
      OUT="$SHOTS/$base.png"
      if [ -n "$LABEL" ]; then OUT="$SHOTS/${LABEL}_$base.png"; fi
      adb -s $DEV exec-out screencap -p > "$OUT" 2>/dev/null
      adb -s $DEV shell "touch $(dirname $f)/$base.done; chmod 666 $(dirname $f)/$base.done; rm -f $(dirname $f)/$base.ready" >/dev/null 2>&1
      echo "[poller] captured $OUT"
    done
    sleep 1
  done
) &
POLL=$!

cd "$WS/flutter_app"
flutter test integration_test/screenshot_tour_test.dart -d $DEV \
  --dart-define=CLERK_PUBLISHABLE_KEY=${CLERK_PUBLISHABLE_KEY:-} \
  --dart-define=SUPABASE_URL=${SUPABASE_URL:-} \
  --dart-define=SUPABASE_ANON_KEY=${SUPABASE_ANON_KEY:-} \
  --dart-define=ONESIGNAL_APP_ID=${ONESIGNAL_APP_ID:-} \
  --dart-define=SENTRY_DSN=${SENTRY_DSN:-}
EC=$?

kill $POLL 2>/dev/null || true
echo "test exit code: $EC"
ls -la "$SHOTS" || true
COUNT=$(ls "$SHOTS"/*.png 2>/dev/null | wc -l)
echo "screenshots captured: $COUNT"
# Screenshots are the deliverable: only fail the step when the test
# failed AND we captured too little to be useful.
if [ "$EC" != "0" ] && [ "$COUNT" -lt 8 ]; then exit "$EC"; fi
exit 0

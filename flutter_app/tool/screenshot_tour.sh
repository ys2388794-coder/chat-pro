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

# Optional proof shot: the released build-113 arm64 APK installing and
# launching on this x86_64 emulator (API 33+ images translate arm64).
APK="$WS/app-arm64-v8a-release.apk"
if [ -f "$APK" ]; then
  if adb -s $DEV install -r "$APK"; then
    adb -s $DEV shell monkey -p com.example.chat_pro -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1 || true
    sleep 20
    adb -s $DEV exec-out screencap -p > "$SHOTS/00_release_apk_launch.png" || true
    adb -s $DEV uninstall com.example.chat_pro >/dev/null 2>&1 || true
  else
    echo "release APK install failed on this emulator; harness tour continues"
  fi
fi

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
      adb -s $DEV exec-out screencap -p > "$SHOTS/$base.png" 2>/dev/null
      adb -s $DEV shell "touch $(dirname $f)/$base.done; chmod 666 $(dirname $f)/$base.done; rm -f $(dirname $f)/$base.ready" >/dev/null 2>&1
      echo "[poller] captured $base.png"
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

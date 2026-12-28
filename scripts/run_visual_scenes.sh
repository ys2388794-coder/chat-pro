#!/usr/bin/env bash
# Run the visual test and photograph its scenes, in one shell.
#
# android-emulator-runner runs every line of `script:` in its own `sh -c`, so a
# process started on one line cannot be waited on by a later line: `wait`
# answers 127 and the step reads as failed even when the test passed. The test
# and the capture therefore live together here.
#
# Usage: run_visual_scenes.sh <workspace> <device>
set -u

ws="$1"
device="$2"
out="$ws/shots"
mkdir -p "$out"
cd "$ws/flutter_app" || exit 1

scenes="dock dock_bright error profile_photo"

flutter test integration_test/visual_states_test.dart -d "$device" \
  --dart-define=CLERK_PUBLISHABLE_KEY="${CLERK_PUBLISHABLE_KEY:-}" \
  --dart-define=SUPABASE_URL="${SUPABASE_URL:-}" \
  --dart-define=SUPABASE_ANON_KEY="${SUPABASE_ANON_KEY:-}" \
  --dart-define=ONESIGNAL_APP_ID="${ONESIGNAL_APP_ID:-}" \
  --dart-define=SENTRY_DSN="${SENTRY_DSN:-}" > "$ws/.run2.log" 2>&1 &
test_pid=$!

# shellcheck disable=SC2086
bash "$ws/scripts/capture_scenes.sh" "$device" "$out" $scenes || echo "scene capture reported a problem"

wait "$test_pid"
ec=$?
echo "visual test exit code: $ec"
tail -n 12 "$ws/.run2.log"

missing=0
for scene in $scenes; do
  if [ ! -s "$out/$scene.png" ]; then
    echo "missing shot: $scene"
    missing=1
  fi
done
ls -la "$out" || true

if [ "$missing" != "0" ]; then
  echo "::error::the visual run did not produce every screenshot"
  exit 1
fi
if [ "$ec" != "0" ]; then
  echo "::error::visual states test failed (ec=$ec)"
  exit 1
fi
echo "visual run green: $scenes"

#!/usr/bin/env bash
set -euo pipefail
# Hosted Linux runner only; no user data or production credentials.
export ANDROID_AVD_HOME="$RUNNER_TEMP/devguard-avd"
mkdir -p "$ANDROID_AVD_HOME"
test -e /dev/kvm
sudo chmod 666 /dev/kvm
sdk_root="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}}"
test -d "$sdk_root"
manager=$(find "$sdk_root/cmdline-tools" -path '*/bin/sdkmanager' -type f | sort -V | tail -1)
test -n "$manager"
export PATH="$(dirname "$manager"):$sdk_root/emulator:$sdk_root/platform-tools:$PATH"
image='system-images;android-35;google_apis;x86_64'
sdkmanager --sdk_root="$sdk_root" --install "emulator" "platform-tools" "$image"
printf 'no\n' | avdmanager create avd -n devguard-ci -k "$image" --force
emulator -port 5554 -avd devguard-ci -no-window -no-audio -no-boot-anim -no-snapshot -gpu swiftshader_indirect > "$RUNNER_TEMP/devguard-emulator.log" 2>&1 &
emulator_pid=$!
trap 'adb -s emulator-5554 emu kill || true; kill "$emulator_pid" 2>/dev/null || true' EXIT
timeout 240 adb -s emulator-5554 wait-for-device
for i in $(seq 1 90); do
  if [[ "$(adb -s emulator-5554 shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" == "1" ]]; then break; fi
  sleep 3
done
test "$(adb -s emulator-5554 shell getprop sys.boot_completed | tr -d '\r')" = 1
# boot_completed may precede PackageManager/launcher readiness.
for i in $(seq 1 30); do
  if adb -s emulator-5554 shell pm path android | grep -q '^package:'; then break; fi
  sleep 2
done
adb -s emulator-5554 shell pm path android | grep -q '^package:'
adb -s emulator-5554 shell input keyevent 82
adb -s emulator-5554 shell settings put global window_animation_scale 0
adb -s emulator-5554 shell settings put global transition_animation_scale 0
adb -s emulator-5554 shell settings put global animator_duration_scale 0
cd mobile
run_test() {
  local attempt="$1"
  adb -s emulator-5554 logcat -c
  set +e
  flutter test --reporter expanded integration_test/native_smoke_test.dart -d emulator-5554 2>&1 | tee "$RUNNER_TEMP/devguard-android-test-$attempt.log"
  local result=${PIPESTATUS[0]}
  set -e
  adb -s emulator-5554 logcat -d -v threadtime > "$RUNNER_TEMP/devguard-android-logcat-$attempt.log" || true
  return "$result"
}
if run_test 1; then exit 0; fi
# A disposed VM service during loading, before any actual test invocation,
# is an infrastructure failure. Rerun the entire same test exactly once.
# An assertion failure, crash during tests, or second failure stays fatal.
first="$RUNNER_TEMP/devguard-android-test-1.log"
if grep -Fq 'Service connection disposed' "$first" &&
   grep -Fq 'Failed to load' "$first" &&
   ! grep -Fq 'Native executable renders and executes fixture-backed workflows' "$first"; then
  echo 'VM service disconnected before test execution; recovering runner once.'
  adb -s emulator-5554 shell am force-stop com.ubix.ubix_devguard_ai || true
  adb -s emulator-5554 wait-for-device
  sleep 5
  run_test 2
else
  exit 1
fi

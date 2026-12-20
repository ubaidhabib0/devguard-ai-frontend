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
adb -s emulator-5554 shell input keyevent 82
adb -s emulator-5554 shell settings put global window_animation_scale 0
adb -s emulator-5554 shell settings put global transition_animation_scale 0
adb -s emulator-5554 shell settings put global animator_duration_scale 0
cd mobile
flutter test --reporter expanded integration_test/native_smoke_test.dart -d emulator-5554

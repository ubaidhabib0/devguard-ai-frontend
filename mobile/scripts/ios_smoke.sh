#!/usr/bin/env bash
set -euo pipefail
diagnostics="$RUNNER_TEMP/devguard-ios-diagnostics"
mkdir -p "$diagnostics"
xcodebuild -version | tee "$diagnostics/xcode.txt"
xcrun simctl list devices available | tee "$diagnostics/devices.txt"
xcrun simctl list devices available -j > "$diagnostics/devices.json"
sdk_version=$(xcrun --sdk iphonesimulator --show-sdk-version)
echo "$sdk_version" | tee "$diagnostics/sdk-version.txt"
# Hosted images can include runtimes from newer Xcode releases. The
# latest installed runtime is not necessarily compatible with the
# selected Xcode SDK (e.g. SDK 18.5 with runtime 26.2).
# Choose a matching SDK major/minor, and fail explicitly if absent.
device=$(python3 - "$sdk_version" "$diagnostics/devices.json" <<'PY'
import json, pathlib, re, sys
sdk, inventory = sys.argv[1:]
if not re.fullmatch(r"\d+\.\d+(?:\.\d+)?", sdk):
    raise SystemExit(f"Unexpected iPhone simulator SDK version: {sdk}")
sdk_parts = tuple(map(int, sdk.split(".")))
devices = json.loads(pathlib.Path(inventory).read_text())["devices"]
candidates = []
for runtime, entries in devices.items():
    match = re.fullmatch(r"com\.apple\.CoreSimulator\.SimRuntime\.iOS-(\d+)-(\d+)(?:-(\d+))?", runtime)
    if not match:
        continue
    version = tuple(int(part or 0) for part in match.groups())
    if version[:2] != sdk_parts[:2]:
        continue
    for entry in entries:
        if entry.get("isAvailable") and entry.get("name", "").startswith("iPhone") and entry.get("udid"):
            candidates.append((version, entry["name"], entry["udid"]))
if not candidates:
    raise SystemExit(f"No available iPhone simulator matching selected SDK {sdk}")
# Prefer the latest patch of the matching runtime and stable name/UDID ordering.
latest = max(candidate[0] for candidate in candidates)
print(min(candidate for candidate in candidates if candidate[0] == latest)[2])
PY
)
test -n "$device"
echo "Testing simulator $device" | tee "$diagnostics/selected-device.txt"
trap 'xcrun simctl shutdown "$device" || true' EXIT
xcrun simctl boot "$device" || xcrun simctl list devices booted | grep -F "$device"
xcrun simctl bootstatus "$device" -b
# Open the UI on the selected simulator, and give its services time to
# settle before launching the Flutter test's Dart VM service.
open -a Simulator --args -CurrentDeviceUDID "$device"
xcrun simctl spawn "$device" launchctl print system > "$diagnostics/simulator-services.txt" 2>&1 || true
cd mobile
# A device release build was already archived above. Isolate its
# build products from the simulator debug build.
flutter clean
flutter pub get --enforce-lockfile
# Retry only a pre-test VM connection failure, never an assertion
# failure. A successful retry must execute the identical Dart test.
python3 - "$device" "$diagnostics" <<'PY'
import os, pathlib, signal, subprocess, sys
device, diagnostics = sys.argv[1:]
for attempt in (1, 2):
    log = pathlib.Path(diagnostics) / f"flutter-test-{attempt}.log"
    with log.open("w") as output:
        process = subprocess.Popen(
            ["flutter", "test", "--verbose", "--reporter=expanded",
             "integration_test/native_smoke_test.dart", "-d", device],
            stdout=output, stderr=subprocess.STDOUT, start_new_session=True,
        )
        try:
            code = process.wait(timeout=900)
        except subprocess.TimeoutExpired:
            os.killpg(process.pid, signal.SIGTERM)
            try:
                process.wait(timeout=15)
            except subprocess.TimeoutExpired:
                os.killpg(process.pid, signal.SIGKILL)
                process.wait()
            code = 124
    content = log.read_text(errors="replace")
    print(content[-16000:], flush=True)
    if code == 0:
        sys.exit(0)
    with (pathlib.Path(diagnostics) / f"simulator-runner-{attempt}.log").open("w") as output:
        try:
            subprocess.run(["xcrun", "simctl", "spawn", device, "log", "show", "--last", "15m", "--predicate", 'process == "Runner"'], stdout=output, stderr=subprocess.STDOUT, timeout=60)
        except subprocess.TimeoutExpired:
            print("Simulator diagnostic log collection timed out.", flush=True)
    # The VM service must be discovered before the test can execute.
    # If an assertion ran, respect the original failure.
    started = "Native executable sign-in, scan consent, report save and revocation with isolated fixtures" in content
    connection_failure = (
        "Error waiting for a debug connection" in content
        or (code == 124 and "Waiting for VM Service port to be available" in content)
    )
    if started or not connection_failure or attempt == 2:
        sys.exit(code if 0 < code < 256 else 1)
    print("Pre-test debug connection failed; rebooting simulator before one retry.", flush=True)
    subprocess.run(["xcrun", "simctl", "shutdown", device], check=True, timeout=60)
    subprocess.run(["xcrun", "simctl", "boot", device], check=True, timeout=60)
    subprocess.run(["xcrun", "simctl", "bootstatus", device, "-b"], check=True, timeout=300)
PY

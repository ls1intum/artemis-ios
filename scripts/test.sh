#!/bin/bash
# Runs the ArtemisKit tests on a new iOS simulator and fails on a test failure or a build warning.
# The results are in build/test-results: the logs and the xcresult bundle.
set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
results="$repository_root/build/test-results"
rm -rf "$results"
mkdir -p "$results/logs"

# plutil reads the JSON of simctl, so no other tool is needed.
runtimes=$(xcrun simctl list runtimes --json)
extract() {
    printf '%s' "$runtimes" | plutil -extract "$1" raw -o - - 2>/dev/null
}

# The newest available iOS runtime of version 26 or later, with the first iPhone it supports.
runtime=""
runtime_name=""
newest="0"
device_type=""
index=0
while identifier=$(extract "runtimes.$index.identifier"); do
    version=$(extract "runtimes.$index.version" || true)
    available=$(extract "runtimes.$index.isAvailable" || true)
    case "$identifier" in
        *.iOS-*)
            if [ "$available" = true ] && [ "${version%%.*}" -ge 26 ] 2>/dev/null &&
                [ "$(printf '%s\n%s\n' "$newest" "$version" | sort -V | tail -n 1)" = "$version" ]; then
                candidate=""
                type_index=0
                while family=$(extract "runtimes.$index.supportedDeviceTypes.$type_index.productFamily"); do
                    if [ "$family" = iPhone ]; then
                        candidate=$(extract "runtimes.$index.supportedDeviceTypes.$type_index.identifier")
                        break
                    fi
                    type_index=$((type_index + 1))
                done
                if [ -n "$candidate" ]; then
                    newest=$version
                    runtime=$identifier
                    runtime_name=$(extract "runtimes.$index.name" || true)
                    device_type=$candidate
                fi
            fi
            ;;
    esac
    index=$((index + 1))
done
if [ -z "$runtime" ]; then
    echo "error: Install an iOS 26 or newer simulator runtime with xcodebuild -downloadPlatform iOS" >&2
    exit 1
fi
echo "Testing on iOS $newest ($runtime_name)."

simulator=$(xcrun simctl create "ArtemisKitTests-$$" "$device_type" "$runtime")
cleanup() {
    xcrun simctl shutdown "$simulator" >/dev/null 2>&1 || true
    xcrun simctl delete "$simulator" >/dev/null 2>&1 || true
}
trap cleanup EXIT
xcrun simctl boot "$simulator"
xcrun simctl bootstatus "$simulator" -b >/dev/null

cd "$repository_root"
set +e
"$repository_root/scripts/xcodebuild-with-diagnostics.sh" clean test \
    -project Artemis.xcodeproj \
    -scheme ArtemisKitHostedTests \
    -derivedDataPath "$repository_root/build/test-derived-data" \
    -destination "platform=iOS Simulator,id=$simulator,arch=$(uname -m)" \
    -parallel-testing-enabled NO \
    -resultBundlePath "$results/ArtemisKitHostedTests.xcresult" \
    -skipMacroValidation -skipPackagePluginValidation CODE_SIGNING_ALLOWED=NO \
    2>&1 | tee "$results/logs/xcodebuild.log"
status=${PIPESTATUS[0]}
set -e
if [ "$status" -ne 0 ]; then
    echo "error: The tests failed (exit $status)." >&2
    exit "$status"
fi
"$repository_root/scripts/check-build-warnings.sh" "$results/logs/*.log"

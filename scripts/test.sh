#!/bin/bash
# Runs the ArtemisKit tests on a new iOS simulator and fails on a test failure or a build warning.
#
#   test.sh [--clean] [XCODEBUILD_ARGUMENT...]
#
# The build is incremental. ARTEMIS_DERIVED_DATA (default: build/test-derived-data) keeps what was built between runs, so
# a run after a small change takes seconds to compile. It is built from scratch with --clean and when it is older than
# a week, so that the warnings check sees every file now and then. Further arguments go to the test run, for example
# -only-testing:ArtemisKitHostedTests/SomeTests. The results are in build/test-results: the logs and the xcresult bundle.
set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
derived_data=${ARTEMIS_DERIVED_DATA:-$repository_root/build/test-derived-data}
results="$repository_root/build/test-results"
architecture=$(uname -m)

force_clean=false
if [ "${1:-}" = --clean ]; then
    force_clean=true
    shift
fi

rm -rf "$results"
mkdir -p "$results/logs"
# The marker records when the derived data was last built from scratch.
marker="$derived_data/.artemis-clean-build"
if [ "$force_clean" = true ] || [ ! -e "$marker" ] || [ -n "$(find "$marker" -mtime +7 2>/dev/null)" ]; then
    echo "Building from scratch."
    rm -rf "$derived_data"
    mkdir -p "$derived_data"
    touch "$marker"
fi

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
boot_pid=""
cleanup() {
    [ -z "$boot_pid" ] || kill "$boot_pid" 2>/dev/null || true
    xcrun simctl shutdown "$simulator" >/dev/null 2>&1 || true
    xcrun simctl delete "$simulator" >/dev/null 2>&1 || true
}
trap cleanup EXIT

# The simulator boots while the app builds, because booting takes minutes on a new machine.
boot_simulator() {
    xcrun simctl boot "$simulator" && xcrun simctl bootstatus "$simulator" -b >/dev/null
}
boot_simulator &
boot_pid=$!

# run_xcodebuild LOG ARGUMENT...: runs xcodebuild through the wrapper that merges its diagnostics and keeps the log.
run_xcodebuild() {
    local log=$1 status
    shift
    set +e
    "$repository_root/scripts/xcodebuild-with-diagnostics.sh" "$@" 2>&1 | tee "$results/logs/$log"
    status=${PIPESTATUS[0]}
    set -e
    if [ "$status" -ne 0 ]; then
        echo "error: xcodebuild failed (exit $status), see build/test-results/logs/$log." >&2
        exit "$status"
    fi
}

cd "$repository_root"
common=(
    -project Artemis.xcodeproj
    -scheme ArtemisKitHostedTests
    -derivedDataPath "$derived_data"
    -destination "platform=iOS Simulator,id=$simulator,arch=$architecture"
    -skipMacroValidation -skipPackagePluginValidation
)
# Only the architecture of the machine: the plugin tools (R.swift, the OpenAPI generator) would otherwise be built twice.
# No index store, because nothing reads it in a test run.
run_xcodebuild build.log build-for-testing "${common[@]}" \
    CODE_SIGNING_ALLOWED=NO ARCHS="$architecture" ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO

if ! wait "$boot_pid"; then
    boot_pid=""
    echo "error: The simulator did not boot." >&2
    exit 1
fi
boot_pid=""

run_xcodebuild test.log test-without-building "${common[@]}" \
    -parallel-testing-enabled NO -resultBundlePath "$results/ArtemisKitHostedTests.xcresult" "$@"
"$repository_root/scripts/check-build-warnings.sh" "$results/logs/*.log"

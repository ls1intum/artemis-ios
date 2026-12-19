#!/bin/bash
# Takes the App Store screenshots with the ArtemisUITests on the simulators that App Store Connect asks for.
#
#   screenshots.sh [OUTPUT_DIRECTORY]
#
# The app shows the demo data of the core modules instead of a server (the -ARTEMIS_SCREENSHOTS launch argument), so the
# run needs neither a login nor a network. Each device gets a new simulator with a clean status bar (9:41, full battery
# and signal). The UI test attaches a screenshot of each screen to its results, and this script exports them to
# OUTPUT_DIRECTORY/DISPLAY_TYPE/NAME.png (default build/screenshots), where DISPLAY_TYPE is the name that App Store
# Connect gives to the screenshot size, so that a folder can be uploaded as it is. Apple scales the screenshots of the
# largest iPhone and the largest iPad to all smaller devices, so these two sizes are all the listing needs.
#
# ARTEMIS_SCREENSHOT_DERIVED_DATA (default: build/screenshot-derived-data) keeps what was built between runs.
set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
output=${1:-$repository_root/build/screenshots}
derived_data=${ARTEMIS_SCREENSHOT_DERIVED_DATA:-$repository_root/build/screenshot-derived-data}
results="$repository_root/build/screenshot-results"
architecture=$(uname -m)

# Each line is DISPLAY_TYPE|PRODUCT_FAMILY|DEVICE_NAME_PATTERN, the pattern being an extended regular expression.
targets=(
    'APP_IPHONE_69|iPhone|Pro Max$'
    'APP_IPAD_PRO_3GEN_129|iPad|^iPad Pro 13-inch [(]M[0-9]+[)]$'
)

# shellcheck source=scripts/simulators.sh
source "$repository_root/scripts/simulators.sh"

rm -rf "$results" "$output"
mkdir -p "$results/logs" "$output" "$derived_data"

# One simulator for each target. The simulators boot while the app builds, because booting takes minutes on a new machine.
simulator_devices=$(list_simulator_devices)
display_types=()
simulators=()
boot_pids=()
cleanup() {
    local pid simulator
    for pid in ${boot_pids[@]+"${boot_pids[@]}"}; do
        kill "$pid" 2>/dev/null || true
    done
    for simulator in ${simulators[@]+"${simulators[@]}"}; do
        xcrun simctl shutdown "$simulator" >/dev/null 2>&1 || true
        xcrun simctl delete "$simulator" >/dev/null 2>&1 || true
    done
}
trap cleanup EXIT

boot_simulator() {
    xcrun simctl boot "$1" && xcrun simctl bootstatus "$1" -b >/dev/null
}

for target in "${targets[@]}"; do
    IFS='|' read -r display_type family pattern <<< "$target"
    if ! select_simulator_device "$family" "$pattern"; then
        echo "error: No $family simulator matches $pattern. Install an iOS 26 or newer runtime with" \
            "xcodebuild -downloadPlatform iOS" >&2
        exit 1
    fi
    echo "$display_type: $simulator_device_name on iOS $simulator_runtime_version ($simulator_runtime_name)."
    simulator=$(xcrun simctl create "ArtemisScreenshots-$$-$display_type" "$simulator_device_type" "$simulator_runtime")
    display_types+=("$display_type")
    simulators+=("$simulator")
    boot_simulator "$simulator" &
    boot_pids+=($!)
done

# run_xcodebuild LOG ARGUMENT...: runs xcodebuild through the wrapper that merges its diagnostics and keeps the log.
run_xcodebuild() {
    local log=$1 status
    shift
    set +e
    "$repository_root/scripts/xcodebuild-with-diagnostics.sh" "$@" 2>&1 | tee "$results/logs/$log"
    status=${PIPESTATUS[0]}
    set -e
    if [ "$status" -ne 0 ]; then
        echo "error: xcodebuild failed (exit $status), see build/screenshot-results/logs/$log." >&2
        exit "$status"
    fi
}

# destination SIMULATOR: the xcodebuild destination for one simulator.
destination() {
    echo "platform=iOS Simulator,id=$1,arch=$architecture"
}

cd "$repository_root"
common=(
    -project Artemis.xcodeproj
    -scheme ArtemisUITests
    -derivedDataPath "$derived_data"
    -skipMacroValidation -skipPackagePluginValidation
)
# The build does not depend on the device, so the first simulator stands for all of them.
run_xcodebuild build.log build-for-testing "${common[@]}" -destination "$(destination "${simulators[0]}")" \
    ARCHS="$architecture" ONLY_ACTIVE_ARCH=YES COMPILER_INDEX_STORE_ENABLE=NO

# export_screenshots RESULT_BUNDLE DIRECTORY: copies the screenshots that the tests attached to DIRECTORY under the names
# the tests gave them.
export_screenshots() {
    local bundle=$1 directory=$2 exported="$results/exported-$$" index=0 attachment_index file name
    rm -rf "$exported"
    xcrun xcresulttool export attachments --path "$bundle" --output-path "$exported" > /dev/null
    mkdir -p "$directory"
    while plutil -extract "$index" raw -o - "$exported/manifest.json" >/dev/null 2>&1; do
        attachment_index=0
        while file=$(plutil -extract "$index.attachments.$attachment_index.exportedFileName" raw -o - "$exported/manifest.json" 2>/dev/null); do
            name=$(plutil -extract "$index.attachments.$attachment_index.suggestedHumanReadableName" raw -o - "$exported/manifest.json")
            # Xcode adds more attachments of its own, such as screen recordings and the view hierarchy of a failure.
            case "$name" in
                *.png)
                    # Xcode appends the repetition and a unique identifier to the name of an attachment.
                    name=$(printf '%s' "$name" | sed -E 's/_[0-9]+_[0-9A-Fa-f-]{36}\.png$/.png/')
                    cp "$exported/$file" "$directory/$name"
                    ;;
            esac
            attachment_index=$((attachment_index + 1))
        done
        index=$((index + 1))
    done
    rm -rf "$exported"
}

for position in "${!simulators[@]}"; do
    simulator=${simulators[$position]}
    display_type=${display_types[$position]}
    if ! wait "${boot_pids[$position]}"; then
        boot_pids[position]=""
        echo "error: The simulator for $display_type did not boot." >&2
        exit 1
    fi
    boot_pids[position]=""
    # A status bar without a clock that shows the time of the run, as Apple's own screenshots have it.
    xcrun simctl status_bar "$simulator" override --time 9:41 --batteryState charged --batteryLevel 100 \
        --cellularMode active --cellularBars 4 --wifiMode active --wifiBars 3
    bundle="$results/$display_type.xcresult"
    run_xcodebuild "test-$display_type.log" test-without-building "${common[@]}" \
        -destination "$(destination "$simulator")" -parallel-testing-enabled NO -resultBundlePath "$bundle"
    export_screenshots "$bundle" "$output/$display_type"
    if ! ls "$output/$display_type"/*.png >/dev/null 2>&1; then
        echo "error: The tests attached no screenshot for $display_type." >&2
        exit 1
    fi
done
echo "The screenshots are in ${output#"$repository_root"/}:"
find "$output" -name '*.png' | sort

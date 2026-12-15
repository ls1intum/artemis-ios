#!/bin/bash
source "$(dirname "$0")/lib.sh"

# The inventory of one case, set by reset_case and the helpers below.
reset_case() {
    required=6.3
    sdk=iphonesimulator
    selected=Xcode-26.1.1.app
    override=
    expected=
    toolchains=()
    missing_sdks=()
    messages=()
}

# add_toolchain APP XCODE SWIFT [BUILD]: an installed Xcode; an empty SWIFT makes its compiler unusable.
add_toolchain() {
    toolchains+=("$1|$2|$3|${4:-17F6}")
}

# Skips one SDK of one Xcode: lacks APP SDK.
lacks() {
    missing_sdks+=("$1:$2")
}

has_missing_sdk() {
    local entry
    for entry in ${missing_sdks[@]+"${missing_sdks[@]}"}; do
        [ "$entry" = "$1:$2" ] && return 0
    done
    return 1
}

run_selection_case() {
    local name=$1 directory applications entry app xcode swift build developer platform sdk_name
    directory="$workspace/case-$((case_number += 1))"
    mkdir -p "$directory/scripts" "$directory/ArtemisKit" "$directory/tools"
    cp "$scripts_root/select-ci-xcode.sh" "$directory/scripts/select-ci-xcode.sh"
    echo "// swift-tools-version: $required" > "$directory/ArtemisKit/Package.swift"
    applications="$directory/Applications with spaces"
    mkdir -p "$applications"
    for entry in ${toolchains[@]+"${toolchains[@]}"}; do
        IFS='|' read -r app xcode swift build <<< "$entry"
        developer="$applications/$app/Contents/Developer"
        mkdir -p "$developer"
        printf 'Xcode %s\nBuild version %s\n' "$xcode" "$build" > "$developer/xcode-version"
        if [ -n "$swift" ]; then
            printf 'Apple Swift version %s (swiftlang-6.3.0.123 clang-1800.0.1)\nTarget: arm64-apple-macosx26.0\n' "$swift" > "$developer/swift-version"
        fi
        for sdk_name in iphonesimulator iphoneos; do
            has_missing_sdk "$app" "$sdk_name" && continue
            case "$sdk_name" in iphonesimulator) platform=iPhoneSimulator ;; *) platform=iPhoneOS ;; esac
            mkdir -p "$developer/Platforms/$platform.platform/Developer/SDKs/$platform.sdk"
        done
    done
    write_executable "$directory/tools/xcode-select" <<'SH'
#!/bin/sh
[ "$*" = '--print-path' ] || exit 91
[ -n "$ARTEMIS_TEST_SELECTED_XCODE" ] || exit 1
printf '%s\n' "$ARTEMIS_TEST_SELECTED_XCODE"
SH
    write_executable "$directory/tools/xcodebuild" <<'SH'
#!/bin/sh
[ "$*" = '-version' ] || exit 92
cat "$DEVELOPER_DIR/xcode-version"
SH
    write_executable "$directory/tools/xcrun" <<'SH'
#!/bin/sh
case "$*" in
    'swift --version') cat "$DEVELOPER_DIR/swift-version"; exit $? ;;
    '--sdk iphonesimulator --show-sdk-path') platform=iPhoneSimulator ;;
    '--sdk iphoneos --show-sdk-path') platform=iPhoneOS ;;
    *) exit 93 ;;
esac
sdk_path="$DEVELOPER_DIR/Platforms/$platform.platform/Developer/SDKs/$platform.sdk"
if [ ! -d "$sdk_path" ]; then
    printf 'xcrun: error: SDK "%s" cannot be located\n' "$2" >&2
    exit 1
fi
printf '%s\n' "$sdk_path"
SH
    printf 'EXISTING=value\n' > "$directory/github-env"
    local environment=(
        "PATH=$directory/tools:/usr/bin:/bin"
        "ARTEMIS_TEST_SELECTED_XCODE=${selected:+$applications/$selected/Contents/Developer}"
        "ARTEMIS_XCODE_APPLICATIONS_DIRECTORY=$applications"
        "GITHUB_ENV=$directory/github-env"
    )
    [ -z "$override" ] || environment+=("DEVELOPER_DIR=$applications/$override/Contents/Developer")
    local arguments=("$directory/scripts/select-ci-xcode.sh")
    [ -z "$sdk" ] || arguments+=("$sdk")
    run_captured_in /tmp env -i "${environment[@]}" /bin/bash "${arguments[@]}"
    if [ -n "$expected" ]; then
        [ "$status" -eq 0 ] || fail "$name: selection failed: $out$err"
        assert_equals "$(cat "$directory/github-env")" "$(printf 'EXISTING=value\nDEVELOPER_DIR=%s' "$applications/$expected/Contents/Developer")" "$name: wrong job toolchain"
        assert_equals "$err" '' "$name: unexpected stderr"
    else
        [ "$status" -ne 0 ] || fail "$name: accepted unavailable toolchain"
        assert_equals "$(cat "$directory/github-env")" 'EXISTING=value' "$name: changed job environment on failure"
    fi
    local message
    for message in ${messages[@]+"${messages[@]}"}; do
        assert_contains "$out$err" "$message" "$name: missing diagnostic"
    done
}

case_number=0

reset_case; selected=Xcode-26.6.app
add_toolchain Xcode-26.6.app 26.6 6.3; add_toolchain Xcode-26.8.app 26.8 6.4
expected=Xcode-26.6.app; messages=('Xcode 26.6' 'Apple Swift version 6.3')
run_selection_case 'keep compatible current Xcode'

reset_case
add_toolchain Xcode-26.1.1.app 26.1.1 6.2.1; add_toolchain Xcode-26.6.app 26.6 6.3
add_toolchain Xcode-26.10.app 26.10 6.4; add_toolchain Xcode-27-beta.app 27.0 6.5
expected=Xcode-26.10.app
run_selection_case 'replace old Xcode with newest compatible stable release'

reset_case; required=6.10
add_toolchain Xcode-26.1.1.app 26.1.1 6.3; add_toolchain Xcode-27.app 27.0 6.10
expected=Xcode-27.app
run_selection_case 'compare multi-digit Swift minor numerically'

reset_case; override=Xcode-26.6.app
add_toolchain Xcode-26.1.1.app 26.1.1 6.2.1; add_toolchain Xcode-26.6.app 26.6 6.3
expected=Xcode-26.6.app
run_selection_case 'honor compatible developer directory override'

reset_case
add_toolchain Xcode-26.1.1.app 26.1.1 6.2.1; add_toolchain Xcode-26.5.app 26.5 6.2.3
add_toolchain Xcode-27-beta.app 27.0 6.4; add_toolchain Xcode-27-RC.app 27.0 6.4
add_toolchain Xcode-27-Preview.app 27.0 6.4; add_toolchain Xcode.app 27.0 6.4 18A5211f
messages=('Swift 6.3' 'Xcode-26.1.1.app' '6.2.1' 'Xcode-26.5.app' '6.2.3' 'Xcode-27-beta.app' 'Xcode.app')
run_selection_case 'reject old and prerelease fallbacks with inventory'

reset_case; selected=
add_toolchain Xcode-26.6.app 26.6 6.3
expected=Xcode-26.6.app
run_selection_case 'find installed Xcode without a current selection'

reset_case
add_toolchain Xcode-26.1.1.app 26.1.1 ''; add_toolchain Xcode-26.6.app 26.6 6.3
expected=Xcode-26.6.app
run_selection_case 'skip unusable toolchain'

reset_case; selected=; messages=('Swift 6.3' 'No installed Xcode')
run_selection_case 'report missing installed Xcode'

reset_case; required=6.3.1
add_toolchain Xcode-26.1.1.app 26.1.1 6.3; add_toolchain Xcode-26.6.app 26.6 6.3.1
expected=Xcode-26.6.app
run_selection_case 'derive patch minimum from manifest'

reset_case; required=invalid; messages=('swift-tools-version')
run_selection_case 'reject invalid manifest tools version'

reset_case; selected=Xcode-26.6.app
add_toolchain Xcode-26.6.app 26.6 6.3; add_toolchain Xcode-26.5.app 26.5 6.3
lacks Xcode-26.6.app iphonesimulator; expected=Xcode-26.5.app
run_selection_case 'fall back when current Xcode lacks the simulator SDK'

reset_case; selected=Xcode-26.6.app
add_toolchain Xcode-26.6.app 26.6 6.3
lacks Xcode-26.6.app iphonesimulator; messages=('Swift 6.3' 'iphonesimulator' 'cannot be located')
run_selection_case 'reject installations lacking the simulator SDK'

reset_case; sdk=iphoneos; selected=Xcode-26.6.app
add_toolchain Xcode-26.6.app 26.6 6.3
lacks Xcode-26.6.app iphonesimulator; expected=Xcode-26.6.app
run_selection_case 'release build needs only the device SDK'

reset_case; sdk=iphoneos; selected=Xcode-26.6.app
add_toolchain Xcode-26.6.app 26.6 6.3; add_toolchain Xcode-26.5.app 26.5 6.3
lacks Xcode-26.6.app iphoneos; expected=Xcode-26.5.app
run_selection_case 'fall back when current Xcode lacks the device SDK'

reset_case; sdk=macosx; messages=('iphonesimulator' 'iphoneos')
run_selection_case 'reject unsupported SDK argument'

reset_case; sdk=; messages=('iphonesimulator' 'iphoneos')
run_selection_case 'require an explicit SDK argument'
passed '16 Xcode selection cases passed.'

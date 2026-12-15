#!/bin/bash
source "$(dirname "$0")/lib.sh"

script="$scripts_root/check-build-warnings.sh"
log="$workspace/build.log"

expect_pass() {
    printf '%b' "$2" > "$log"
    run_captured "$script" "$log"
    [ "$status" -eq 0 ] || fail "$1: unexpected exit status $status: $err"
}

expect_warning() {
    printf '%b' "$2" > "$log"
    run_captured "$script" "$log"
    [ "$status" -ne 0 ] || fail "$1: a warning was accepted"
    assert_contains "$err" "Build emitted" "$1: failed for an unrelated reason"
}

expect_pass 'clean build' '** BUILD SUCCEEDED **\nCompiling Deprecations.swift\n'
expect_pass 'deprecated filename' 'Compiling Deprecated.swift\n'
expect_warning 'SDK export deprecation' 'Command line name app-store is deprecated. Use app-store-connect instead.'
expect_warning 'compiler deprecation' '/src/App.swift:9:4: warning: oldAPI is deprecated'
expect_warning 'destination warning' '--- xcodebuild: WARNING: Using the first of multiple matching destinations:'
expect_warning 'colored warning' '\033[35m/src/App.swift:9:4: warning: unused value\033[0m'
expect_warning 'metadata warning' 'appintentsmetadataprocessor[123] warning: Metadata extraction skipped'

run_captured "$script" "$workspace/missing/*.log"
[ "$status" -ne 0 ] || fail 'Missing logs were accepted'
assert_contains "$err" 'No build logs found' 'Missing logs failed for an unrelated reason'

# A log named twice, once directly and once by a pattern, is read once.
mkdir -p "$workspace/logs"
printf 'warning: one\nwarning: two\n' > "$workspace/logs/first.log"
printf 'clean\n' > "$workspace/logs/second.log"
run_captured "$script" "$workspace/logs/first.log" "$workspace/logs/second.log" "$workspace/logs/*.log"
assert_contains "$err" 'Build emitted 2 warning diagnostics.' 'Warnings were counted twice or missed'
passed '9 build-warning gate cases passed.'

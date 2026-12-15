#!/bin/bash
source "$(dirname "$0")/lib.sh"

wrapper="$scripts_root/xcodebuild-with-diagnostics.sh"
gate="$scripts_root/check-build-warnings.sh"

write_executable "$workspace/tools/xcodebuild" <<'SH'
#!/bin/sh
printf '%s\n' "$@" > "$ARTEMIS_TEST_ARGUMENT_LOG"
printf '%s\n' '** BUILD SUCCEEDED **'
if [ "$ARTEMIS_TEST_EMIT_WARNING" = 1 ]; then
    printf '%s\n' '--- xcodebuild: WARNING: Using the first of multiple matching destinations:' >&2
fi
exit "$ARTEMIS_TEST_EXIT_STATUS"
SH

export PATH="$workspace/tools:$PATH"
export ARTEMIS_TEST_ARGUMENT_LOG="$workspace/arguments"
log="$workspace/build.log"

# The pipeline of the lanes: the wrapper's output is kept in a log and the status of xcodebuild is what counts.
pipeline() {
    set -o pipefail
    "$wrapper" -scheme 'Scheme with spaces' 'SETTING=a $literal; value' '' | tee "$log"
}

ARTEMIS_TEST_EMIT_WARNING=0 ARTEMIS_TEST_EXIT_STATUS=0 run_captured pipeline
[ "$status" -eq 0 ] || fail "Clean build failed: $err"
expected=$(printf '%s\n' '-scheme' 'Scheme with spaces' 'SETTING=a $literal; value' '')
assert_equals "$(cat "$ARTEMIS_TEST_ARGUMENT_LOG")" "$expected" 'xcodebuild arguments changed'
run_captured "$gate" "$log"
[ "$status" -eq 0 ] || fail "Clean build was rejected: $err"

ARTEMIS_TEST_EMIT_WARNING=0 ARTEMIS_TEST_EXIT_STATUS=42 run_captured pipeline
assert_equals "$status" 42 'xcodebuild exit status changed'

ARTEMIS_TEST_EMIT_WARNING=1 ARTEMIS_TEST_EXIT_STATUS=0 run_captured pipeline
[ "$status" -eq 0 ] || fail "Successful warning build failed unexpectedly: $err"
run_captured "$gate" "$log"
[ "$status" -ne 0 ] || fail 'Warning emitted on stderr was accepted by the build-log gate'
assert_contains "$err" 'Build emitted 1 warning diagnostics.' 'Warning failed for an unrelated reason'
passed '4 xcodebuild diagnostics pipeline cases passed.'

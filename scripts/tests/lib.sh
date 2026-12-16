#!/bin/bash
# Helpers for the tests of the scripts in scripts/. A test sources this file, runs its cases and prints a summary.
# The tests run with the bash that macOS ships, so they stay clear of features that version 3.2 lacks.
set -euo pipefail

tests_root=$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)
scripts_root=$(dirname "$tests_root")
# The physical path, because the scripts under test print the paths they resolve.
workspace=$(cd "$(mktemp -d "${TMPDIR:-/tmp}/artemis-test.XXXXXX")" && pwd -P)
trap 'rm -rf "$workspace"' EXIT

fail() {
    echo "FAIL: $*" >&2
    exit 1
}

assert_equals() {
    [ "$1" = "$2" ] || fail "$3: expected [$2] but got [$1]"
}

assert_contains() {
    case "$1" in
        *"$2"*) ;;
        *) fail "$3: expected to find [$2] in: $1" ;;
    esac
}

assert_not_contains() {
    case "$1" in
        *"$2"*) fail "$3: did not expect [$2] in: $1" ;;
    esac
}

# Runs a command and keeps its standard output, standard error and exit status in $out, $err and $status.
run_captured() {
    set +e
    out=$("$@" 2>"$workspace/stderr")
    status=$?
    set -e
    err=$(cat "$workspace/stderr")
}

# Like run_captured, in another directory.
run_captured_in() {
    local directory=$1
    shift
    run_captured bash -c 'cd "$0" && exec "$@"' "$directory" "$@"
}

# Writes an executable file from standard input.
write_executable() {
    mkdir -p "$(dirname "$1")"
    cat > "$1"
    chmod +x "$1"
}

passed() {
    echo "$1"
}

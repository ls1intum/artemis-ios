#!/bin/bash
source "$(dirname "$0")/lib.sh"

modern='swiftlintplugins/SwiftLintBinary/SwiftLintBinary.artifactbundle/macos/swiftlint'
legacy='swiftlint/SwiftLintBinary/SwiftLintBinary.artifactbundle/swiftlint-0.55.1-macos/bin/swiftlint'
active='active-derived-data/SourcePackages/artifacts'
cached='build/test-derived-data/SourcePackages/artifacts'
archive='.SwiftPackages/artifacts'

# A fake SwiftLint that reports its version and otherwise records how it was called.
write_binary() {
    write_executable "$1" <<SH
#!/bin/sh
if [ "\$1" = --version ]; then
    printf '%s\n' '$2'
    exit 0
fi
pwd > "\$ARTEMIS_TEST_WORKING_DIRECTORY"
printf '%s\n' '$3' "\$@" > "\$ARTEMIS_TEST_LINT_ARGUMENTS"
exit $4
SH
}

# new_case IDENTITY VERSION: a repository that pins that SwiftLint package.
new_case() {
    directory="$workspace/case-$((case_number += 1))"
    mkdir -p "$directory/scripts" "$directory/tools" "$directory/active-derived-data/Build/Products"
    cp "$scripts_root/lint.sh" "$directory/scripts/lint.sh"
    echo 'included: []' > "$directory/.swiftlint.yml"
    resolved="$directory/Artemis.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
    mkdir -p "$(dirname "$resolved")"
    printf '{"pins":[{"identity":"%s","state":{"version":"%s"}}]}' "$1" "$2" > "$resolved"
    exit_status=0
}

# run_case NAME EXPECTED: EXPECTED is the label of the binary that must run, or empty when the run must be rejected.
run_case() {
    export PATH="$directory/tools:/usr/bin:/bin"
    export BUILD_DIR="$directory/active-derived-data/Build/Products"
    export ARTEMIS_TEST_LINT_ARGUMENTS="$directory/arguments"
    export ARTEMIS_TEST_WORKING_DIRECTORY="$directory/working-directory"
    run_captured_in /tmp sh "$directory/scripts/lint.sh" 'Sources/With spaces.swift' --reporter json 'literal $value; text' ''
    if [ -n "$2" ]; then
        assert_equals "$status" "$exit_status" "$1: unexpected exit status ($err)"
        expected=$(printf '%s\n' "$2" lint --strict --config "$directory/.swiftlint.yml" 'Sources/With spaces.swift' --reporter json 'literal $value; text' '')
        assert_equals "$(cat "$directory/arguments")" "$expected" "$1: binary selection or arguments changed"
        assert_equals "$(cd "$(cat "$directory/working-directory")" && pwd -P)" "$(cd "$directory" && pwd -P)" "$1: wrong working directory"
    else
        [ "$status" -ne 0 ] || fail "$1: accepted unavailable or mismatched SwiftLint"
        [ ! -e "$directory/arguments" ] || fail "$1: ran a mismatched binary"
        assert_contains "$err" 'error:' "$1: failed for an unrelated reason"
        assert_contains "$err" 'SwiftLint' "$1: failed for an unrelated reason"
    fi
}

case_number=0

new_case swiftlintplugins 0.65.1
write_binary "$directory/$cached/$modern" 0.65.1 modern 0
run_case 'modern artifact' modern

new_case swiftlint 0.55.1
write_binary "$directory/$archive/$legacy" 0.55.1 legacy 0
run_case 'legacy artifact' legacy

new_case swiftlintplugins 0.65.1
write_binary "$directory/$active/$modern" 0.65.1 active 0
write_binary "$directory/$cached/$modern" 0.65.1 cached 0
write_binary "$directory/tools/swiftlint" 0.65.1 fallback 0
run_case 'active build precedence' active

new_case swiftlintplugins 0.65.1
write_binary "$directory/$active/$legacy" 0.55.1 stale 0
write_binary "$directory/$archive/$modern" 0.65.1 pinned 0
run_case 'stale identity ignored' pinned

new_case swiftlintplugins 0.65.1
write_binary "$directory/$active/$modern" 0.64.0 stale 0
write_binary "$directory/$cached/$modern" 0.65.1 pinned 0
run_case 'stale version ignored' pinned

new_case swiftlintplugins 0.65.1
write_binary "$directory/$cached/$modern" 0.64.0 stale 0
write_binary "$directory/tools/swiftlint" 0.65.1 fallback 0
run_case 'matching PATH fallback' fallback

new_case swiftlintplugins 0.65.1
write_binary "$directory/tools/swiftlint" 0.64.0 fallback 0
run_case 'mismatched PATH rejected' ''

new_case swiftlintplugins 0.65.1
write_binary "$directory/$cached/$modern" 0.64.0 stale 0
run_case 'mismatched artifact rejected' ''

new_case swiftlintplugins 0.65.1
write_binary "$directory/$cached/$legacy" 0.65.1 wrong-identity 0
run_case 'wrong identity rejected' ''

new_case swiftlintplugins 0.65.1
run_case 'missing binary rejected' ''

new_case swiftlintplugins 0.65.1
write_binary "$directory/$cached/$modern" 0.65.1 modern 42
exit_status=42
run_case 'lint exit status preserved' modern

# Package.resolved has to pin exactly one SwiftLint release.
new_case swiftlintplugins 0.65.1
printf '{"pins":[]}' > "$resolved"
write_binary "$directory/$cached/$modern" 0.65.1 modern 0
run_case 'missing pin rejected' ''
assert_contains "$err" 'exactly one SwiftLint package' 'missing pin: wrong message'

new_case swiftlintplugins 0.65.1
printf '{"pins":[{"identity":"swiftlintplugins","state":{"branch":"main"}}]}' > "$resolved"
write_binary "$directory/$cached/$modern" 0.65.1 modern 0
run_case 'branch pin rejected' ''
assert_contains "$err" 'release version' 'branch pin: wrong message'
passed '13 SwiftLint selection cases passed.'

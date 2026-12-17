#!/bin/bash
source "$(dirname "$0")/lib.sh"

key='-----BEGIN PRIVATE KEY-----
fixture key
-----END PRIVATE KEY-----'
build_number=202612151200

# The fake xcodebuild checks what the script asks of it and then behaves as ARTEMIS_MODE says.
write_fake_xcodebuild() {
    write_executable "$1" <<'SH'
#!/bin/bash
echo "xcodebuild $1" >> "$ARTEMIS_TEST_CALLS"
fail() { echo "fixture: $*" >&2; exit 99; }
# codesign cannot use a locked keychain in a runner session, so xcodebuild must run with an unlocked temporary one.
grep -q '^unlock-keychain ' "$ARTEMIS_TEST_SECURITY_LOG" || fail 'the signing keychain is not unlocked'
grep -q '^default-keychain -d user -s .*/artemis-signing.keychain-db$' "$ARTEMIS_TEST_SECURITY_LOG" || fail 'the signing keychain is not the default'
has() { local argument; for argument in "$@"; do [ "$argument" = "$WANTED" ] && return 0; done; return 1; }
value_of() { local flag=$1; shift; while [ $# -gt 1 ]; do [ "$1" = "$flag" ] && { printf '%s' "$2"; return; }; shift; done; }
# Only the export signs, and it needs the API key to get certificates and profiles from Apple.
check_api_key() {
    WANTED=-allowProvisioningUpdates has "$@" || fail 'signing updates are not allowed'
    [ "$(value_of -authenticationKeyID "$@")" = "$API_KEY_ID" ] || fail 'wrong key id'
    [ "$(value_of -authenticationKeyIssuerID "$@")" = "$API_KEY_ISSUER_ID" ] || fail 'wrong issuer'
    key_path=$(value_of -authenticationKeyPath "$@")
    [ "$(basename "$key_path")" = "AuthKey_$API_KEY_ID.p8" ] || fail "key is not named for its id: $key_path"
    [ "$(cat "$key_path")" = "$ARTEMIS_TEST_KEY" ] || fail 'key content changed'
    [ "$(stat -f %Lp "$key_path")" = 600 ] || fail 'key is readable by others'
}
if [ "$1" = clean ]; then
    [ "$2" = archive ] || fail 'expected a clean archive'
    # Xcode would make a development certificate on every run and fail on the second one, so it does not sign the archive;
    # embed-entitlements.sh gives the bundles their entitlements.
    WANTED=CODE_SIGNING_ALLOWED=NO has "$@" || fail 'the archive is signed by Xcode'
    WANTED=-allowProvisioningUpdates has "$@" && fail 'the archive asks for provisioning'
    [ "$(value_of -scheme "$@")" = Artemis ] || fail 'wrong scheme'
    [ "$(value_of -configuration "$@")" = Release ] || fail 'wrong configuration'
    [ "$(value_of -destination "$@")" = generic/platform=iOS ] || fail 'wrong destination'
    WANTED="CURRENT_PROJECT_VERSION=$BUILD_NUMBER" has "$@" || fail 'the build number is not set'
    WANTED=-skipMacroValidation has "$@" || fail 'macro validation is not skipped'
    WANTED=-skipPackagePluginValidation has "$@" || fail 'plugin validation is not skipped'
    root=$(cd "$(dirname "$0")/.." && pwd -P)
    for flag in -project -archivePath -derivedDataPath -clonedSourcePackagesDirPath; do
        path=$(value_of "$flag" "$@")
        case "$path" in /*) ;; *) fail "$flag is not absolute: $path" ;; esac
        [ "$(cd "$(dirname "$path")" && pwd -P)" = "$root" ] || [ "$(cd "$(dirname "$path")" && pwd -P)" = "$root/build" ] || fail "$flag is outside of the repository: $path"
    done
    echo 'archive stdout diagnostic'
    echo 'archive stderr diagnostic' >&2
    if [ "$ARTEMIS_MODE" = archive_failure ]; then
        echo 'error: fixture archive failure' >&2
        exit 65
    fi
    archived_app="$(value_of -archivePath "$@")/Products/Applications/Artemis.app"
    mkdir -p "$archived_app/PlugIns/ArtemisNotificationExtension.appex"
    for bundle in "$archived_app" "$archived_app/PlugIns/ArtemisNotificationExtension.appex"; do
        plutil -create xml1 "$bundle/Info.plist"
        plutil -insert CFBundleIdentifier -string "fixture.$(basename "$bundle")" "$bundle/Info.plist"
    done
    echo '** ARCHIVE SUCCEEDED **'
    exit 0
fi
[ "$1" = -exportArchive ] || fail "unexpected action $1"
check_api_key "$@"
[ -d "$(value_of -archivePath "$@")" ] || fail 'the archive is missing'
# The bundles of the archive carry their entitlements when the export signs them.
grep -q 'ArtemisNotificationExtension.appex$' "$ARTEMIS_TEST_SIGNED" || fail 'the extension was not signed with its entitlements'
[ "$(tail -n 1 "$ARTEMIS_TEST_SIGNED")" = "$(value_of -archivePath "$@")/Products/Applications/Artemis.app" ] || fail 'the app was not signed last'
options=$(value_of -exportOptionsPlist "$@")
for expectation in method=app-store-connect destination=export signingStyle=automatic teamID=T7PP2KY2B6 manageAppVersionAndBuildNumber=false; do
    [ "$(plutil -extract "${expectation%%=*}" raw -o - "$options")" = "${expectation#*=}" ] || fail "export option ${expectation%%=*} is wrong"
done
export_path=$(value_of -exportPath "$@")
echo 'export stdout diagnostic'
echo 'export stderr diagnostic' >&2
[ "$ARTEMIS_MODE" != warning ] || echo 'warning: fixture export warning'
if [ "$ARTEMIS_MODE" = export_failure ]; then
    echo 'error: fixture export failure' >&2
    exit 42
fi
[ "$ARTEMIS_MODE" = missing_ipa ] || echo 'fresh IPA' > "$export_path/Artemis.ipa"
[ "$ARTEMIS_MODE" != multiple_ipas ] || echo 'unexpected IPA' > "$export_path/Unexpected.ipa"
echo '** EXPORT SUCCEEDED **'
SH
}

# A security that remembers its calls and reports a login and a system keychain.
write_fake_security() {
    write_executable "$1" <<'SH'
#!/bin/bash
case "$1 $2 $3" in
    'default-keychain -d user') [ $# -eq 3 ] && { echo '    "/fake/login.keychain-db"'; exit 0; } ;;
    'list-keychains -d user') [ $# -eq 3 ] && { printf '    "%s"\n' /fake/login.keychain-db '/fake/Key chains/System.keychain'; exit 0; } ;;
esac
[ "$1" != "${ARTEMIS_TEST_SECURITY_FAILS:-}" ] || exit 44
echo "$*" >> "$ARTEMIS_TEST_SECURITY_LOG"
SH
}

# run_case NAME MODE [env -u VARIABLE | KEY=VALUE ...]: runs the script in a repository whose path has spaces.
run_case() {
    name=$1
    mode=$2
    shift 2
    repository="$workspace/$name/workspace with spaces"
    mkdir -p "$repository/scripts" "$repository/tools" "$repository/build" "$workspace/$name/tmp"
    for script in archive.sh api-key.sh temporary-keychain.sh xcodebuild-with-diagnostics.sh check-build-warnings.sh; do
        cp "$scripts_root/$script" "$repository/scripts/$script"
    done
    write_fake_xcodebuild "$repository/tools/xcodebuild"
    write_executable "$repository/tools/codesign" <<'SH'
#!/bin/bash
# codesign --force --sign - --entitlements FILE --generate-entitlement-der BUNDLE
[ "$*" = "--force --sign - --entitlements $5 --generate-entitlement-der $7" ] || exit 98
echo "$7" >> "$ARTEMIS_TEST_SIGNED"
SH
    cp "$scripts_root/embed-entitlements.sh" "$scripts_root/entitlements.sh" "$repository/scripts/"
    for entitlements in Artemis ArtemisNotificationExtension; do
        plutil -create xml1 "$repository/$entitlements.entitlements"
        plutil -insert keychain-access-groups -array "$repository/$entitlements.entitlements"
        plutil -insert keychain-access-groups.0 -string '$(AppIdentifierPrefix)fixture' "$repository/$entitlements.entitlements"
    done
    write_fake_security "$repository/tools/security"
    security_log="$workspace/$name/security"
    : > "$security_log"
    echo 'stale IPA' > "$repository/build/App.ipa"
    calls="$workspace/$name/calls"
    run_captured_in "$repository" env \
        "PATH=$repository/tools:/usr/bin:/bin" "TMPDIR=$workspace/$name/tmp" \
        "ARTEMIS_MODE=$mode" "ARTEMIS_TEST_CALLS=$calls" "ARTEMIS_TEST_SIGNED=$workspace/$name/signed" "ARTEMIS_TEST_KEY=$key" "ARTEMIS_TEST_SECURITY_LOG=$security_log" \
        "BUILD_NUMBER=$build_number" API_KEY_ID=ABC123 API_KEY_ISSUER_ID=issuer-uuid "API_KEY_PASSWORD=$key" \
        env "$@" /bin/bash "$repository/scripts/archive.sh"
    # The API key must never stay behind, whatever happened.
    assert_equals "$(ls "$workspace/$name/tmp")" '' "$name: the temporary API key and keychain were not removed"
    # Whatever happened, the keychains must be back as they were, and the temporary one deleted.
    if [ -s "$security_log" ]; then
        assert_equals "$(grep '^default-keychain' "$security_log" | tail -n 1)" 'default-keychain -d user -s /fake/login.keychain-db' "$name: the default keychain was not restored"
        assert_equals "$(grep '^list-keychains' "$security_log" | tail -n 1)" 'list-keychains -d user -s /fake/login.keychain-db /fake/Key chains/System.keychain' "$name: the keychain list was not restored"
        # Xcode must find the signing identity only in the new keychain: an old keychain with a valid identity that is
        # locked makes the export fail.
        # (A case in which making the new keychain the default failed never changed the list.)
        first_list=$(grep '^list-keychains' "$security_log" | head -n 1)
        case "$first_list" in
            *artemis-signing.keychain-db*)
                assert_contains "$first_list" 'artemis-signing.keychain-db /fake/Key chains/System.keychain' "$name: the keychain list while signing is not the new keychain and the system one"
                assert_not_contains "$first_list" 'login.keychain-db' "$name: Xcode could see the login keychain while signing"
                ;;
        esac
        assert_contains "$(cat "$security_log")" 'delete-keychain ' "$name: the temporary keychain was not deleted"
        assert_contains "$(cat "$security_log")" 'create-keychain ' "$name: no temporary keychain was made"
    fi
}

# expect_failure MESSAGE [early]: a failure after the cleanup must not leave an IPA behind; an early one (invalid
# environment) happens before anything is touched.
expect_failure() {
    [ "$status" -ne 0 ] || fail "$name: failure was accepted"
    assert_contains "$out$err" "$1" "$name: failed for an unrelated reason"
    [ "${2:-}" = early ] || [ ! -e "$repository/build/App.ipa" ] || fail "$name: stale or failed IPA artifact retained"
}

run_case success success
[ "$status" -eq 0 ] || fail "success: $out$err"
assert_equals "$(cat "$repository/build/App.ipa")" 'fresh IPA' 'Missing or stale final IPA'
assert_contains "$out" "Exported build/App.ipa with build number $build_number." 'success: no summary'
for diagnostic in 'archive stdout' 'archive stderr'; do
    assert_contains "$(cat "$repository/build/app-logs/archive.log")" "$diagnostic diagnostic" "success: $diagnostic missing from the archive log"
done
for diagnostic in 'export stdout' 'export stderr'; do
    assert_contains "$(cat "$repository/build/app-logs/export.log")" "$diagnostic diagnostic" "success: $diagnostic missing from the export log"
done
assert_equals "$(grep -c . "$calls")" 2 'success: expected one archive and one export'
assert_equals "$(grep -c . "$workspace/success/signed")" 2 'success: expected the extension and the app to be signed'

# A base64 key, as long as the secret holds one, is decoded to the same file.
encoded=$(printf '%s' "$key" | base64)
run_case base64_key success "API_KEY_PASSWORD=$encoded"
[ "$status" -eq 0 ] || fail "base64_key: $out$err"

run_case archive_failure archive_failure
expect_failure 'The archive failed (exit 65).'
assert_equals "$status" 65 'archive_failure: the exit status changed'
assert_equals "$(grep -c . "$calls")" 1 'archive_failure: the export ran anyway'

run_case export_failure export_failure
expect_failure 'The export failed (exit 42).'
assert_equals "$status" 42 'export_failure: the exit status changed'

# A failure while the keychain is set up must still delete the API key and what exists of the keychain.
run_case keychain_failure success ARTEMIS_TEST_SECURITY_FAILS=create-keychain
expect_failure '' early
[ ! -e "$calls" ] || fail 'keychain_failure: xcodebuild ran without a signing keychain'

run_case keychain_default_failure success ARTEMIS_TEST_SECURITY_FAILS=unlock-keychain
expect_failure '' early
[ ! -e "$calls" ] || fail 'keychain_default_failure: xcodebuild ran with a locked keychain'

run_case warning warning
expect_failure 'Build emitted 1 warning diagnostics.'

run_case missing_ipa missing_ipa
expect_failure 'Expected one exported IPA, found 0.'

run_case multiple_ipas multiple_ipas
expect_failure 'Expected one exported IPA, found 2.'

for variable in BUILD_NUMBER API_KEY_ID API_KEY_ISSUER_ID API_KEY_PASSWORD; do
    run_case "missing_$variable" success -u "$variable"
    expect_failure "$variable must be" early
    [ ! -e "$calls" ] || fail "missing_$variable: xcodebuild ran without $variable"
    [ ! -s "$security_log" ] || fail "missing_$variable: the keychain was touched before the input was valid"
done
passed '15 archive cases passed.'

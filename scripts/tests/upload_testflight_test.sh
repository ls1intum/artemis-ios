#!/bin/bash
source "$(dirname "$0")/lib.sh"

key='-----BEGIN PRIVATE KEY-----
fixture key
-----END PRIVATE KEY-----'

write_executable "$workspace/tools/xcrun" <<'SH'
#!/bin/bash
echo "$*" >> "$ARTEMIS_TEST_CALLS"
[ "$1" = altool ] || { echo "fixture: unexpected tool $1" >&2; exit 99; }
[ "$(cat "$API_PRIVATE_KEYS_DIR/AuthKey_$API_KEY_ID.p8")" = "$ARTEMIS_TEST_KEY" ] || { echo 'fixture: altool cannot find the key' >&2; exit 99; }
echo 'altool diagnostic'
exit "${ARTEMIS_TEST_EXIT_STATUS:-0}"
SH
mkdir -p "$workspace/scripts" "$workspace/tmp"
cp "$scripts_root/upload-testflight.sh" "$scripts_root/api-key.sh" "$workspace/scripts/"
echo 'fixture IPA' > "$workspace/App.ipa"
calls="$workspace/calls"

# run_script ARGUMENTS...: runs the script with the fake altool and a complete environment.
run_script() {
    rm -f "$calls"
    run_captured_in "$workspace" env "PATH=$workspace/tools:/usr/bin:/bin" "TMPDIR=$workspace/tmp" \
        "ARTEMIS_TEST_CALLS=$calls" "ARTEMIS_TEST_KEY=$key" API_KEY_ID=ABC123 API_KEY_ISSUER_ID=issuer-uuid \
        "API_KEY_PASSWORD=$key" env ${environment[@]+"${environment[@]}"} /bin/bash "$workspace/scripts/upload-testflight.sh" "$@"
    assert_equals "$(ls "$workspace/tmp")" '' 'The temporary API key was not removed'
}

environment=()
run_script "$workspace/App.ipa"
[ "$status" -eq 0 ] || fail "upload: $out$err"
assert_equals "$(cat "$calls")" "altool --upload-app --file $workspace/App.ipa --type ios --apiKey ABC123 --apiIssuer issuer-uuid" 'upload: altool arguments changed'

run_script --validate "$workspace/App.ipa"
[ "$status" -eq 0 ] || fail "validate: $out$err"
assert_equals "$(cat "$calls")" "altool --validate-app --file $workspace/App.ipa --type ios --apiKey ABC123 --apiIssuer issuer-uuid" 'validate: altool arguments changed'

environment=(ARTEMIS_TEST_EXIT_STATUS=7)
run_script "$workspace/App.ipa"
assert_equals "$status" 7 'The exit status of altool changed'
environment=()

run_script "$workspace/missing.ipa"
[ "$status" -ne 0 ] || fail 'A missing IPA was accepted'
assert_contains "$err" 'There is no IPA' 'missing IPA: wrong message'
[ ! -e "$calls" ] || fail 'altool ran without an IPA'

run_script
assert_equals "$status" 2 'Missing arguments were accepted'
assert_contains "$err" 'Usage:' 'missing arguments: no usage'

for variable in API_KEY_ID API_KEY_ISSUER_ID API_KEY_PASSWORD; do
    rm -f "$calls"
    run_captured_in "$workspace" env "PATH=$workspace/tools:/usr/bin:/bin" "TMPDIR=$workspace/tmp" \
        API_KEY_ID=ABC123 API_KEY_ISSUER_ID=issuer API_KEY_PASSWORD=key env -u "$variable" /bin/bash "$workspace/scripts/upload-testflight.sh" "$workspace/App.ipa"
    [ "$status" -ne 0 ] || fail "missing $variable was accepted"
    assert_contains "$err" "$variable must be" "missing $variable: wrong message"
    [ ! -e "$calls" ] || fail "altool ran without $variable"
done
passed '9 TestFlight upload cases passed.'

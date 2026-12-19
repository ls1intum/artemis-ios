#!/bin/bash
source "$(dirname "$0")/lib.sh"

repository="$workspace/repository"
archive="$workspace/Artemis.xcarchive"
app="$archive/Products/Applications/Artemis.app"
mkdir -p "$repository/scripts" "$repository/ArtemisNotificationExtension" "$workspace/bin" \
    "$app/PlugIns/ArtemisNotificationExtension.appex" "$app/PlugIns/ArtemisWidgetExtension.appex"
cp "$scripts_root/embed-entitlements.sh" "$scripts_root/entitlements.sh" "$repository/scripts/"

bundle() {
    plutil -create xml1 "$1/Info.plist"
    plutil -insert CFBundleIdentifier -string "$2" "$1/Info.plist"
}
bundle "$app" de.example.app
bundle "$app/PlugIns/ArtemisNotificationExtension.appex" de.example.app.ArtemisNotificationExtension
bundle "$app/PlugIns/ArtemisWidgetExtension.appex" de.example.app.ArtemisWidgetExtension

entitlements() {
    plutil -create xml1 "$1"
    plutil -insert keychain-access-groups -array "$1"
    plutil -insert keychain-access-groups.0 -string '$(AppIdentifierPrefix)de.example.app' "$1"
}
entitlements "$repository/Artemis.entitlements"
plutil -insert aps-environment -string development "$repository/Artemis.entitlements"
entitlements "$repository/ArtemisNotificationExtension/ArtemisNotificationExtension.entitlements"
entitlements "$repository/ArtemisWidgetExtension.entitlements"

# A codesign that keeps what it is asked to sign with, so that the test can read it.
write_executable "$workspace/bin/codesign" <<'SH'
#!/bin/bash
# codesign --force --sign - --entitlements FILE --generate-entitlement-der BUNDLE
[ "$1 $2 $3 $4 $6" = '--force --sign - --entitlements --generate-entitlement-der' ] || exit 98
name=$(basename "$7")
cp "$5" "$ARTEMIS_TEST_SIGNED/${name%.*}.plist"
echo "$name" >> "$ARTEMIS_TEST_SIGNED/order"
SH
run_embed() {
    rm -rf "$workspace/signed"
    mkdir -p "$workspace/signed"
    run_captured env "PATH=$workspace/bin:$PATH" "ARTEMIS_TEST_SIGNED=$workspace/signed" "TMPDIR=$workspace" \
        bash "$repository/scripts/embed-entitlements.sh" "$@"
}

run_embed "$archive" T7TEAM
[ "$status" -eq 0 ] || fail "embed: $out$err"
assert_equals "$(tr '\n' ' ' < "$workspace/signed/order")" 'ArtemisNotificationExtension.appex ArtemisWidgetExtension.appex Artemis.app ' 'the extensions are not signed before the app'

# The prefix of the team is filled in, and the identifiers that Xcode adds are there.
signed="$workspace/signed/Artemis.plist"
assert_equals "$(/usr/libexec/PlistBuddy -c 'Print :keychain-access-groups:0' "$signed")" 'T7TEAM.de.example.app' 'the keychain group has no team prefix'
assert_equals "$(/usr/libexec/PlistBuddy -c 'Print :application-identifier' "$signed")" 'T7TEAM.de.example.app' 'wrong application identifier'
assert_equals "$(/usr/libexec/PlistBuddy -c 'Print :com.apple.developer.team-identifier' "$signed")" T7TEAM 'wrong team identifier'
assert_equals "$(/usr/libexec/PlistBuddy -c 'Print :aps-environment' "$signed")" development 'the push environment of the project was lost'
assert_equals "$(/usr/libexec/PlistBuddy -c 'Print :application-identifier' "$workspace/signed/ArtemisNotificationExtension.plist")" \
    'T7TEAM.de.example.app.ArtemisNotificationExtension' 'wrong identifier of the extension'
assert_equals "$(ls "$workspace" | grep -c 'embed-entitlements\.')" 0 'the work directory stayed behind'

# A target without an entitlements file would be signed without its entitlements, so it fails.
rm "$repository/ArtemisWidgetExtension.entitlements"
run_embed "$archive" T7TEAM
[ "$status" -ne 0 ] || fail 'a missing entitlements file was accepted'
assert_contains "$err" 'ArtemisWidgetExtension has no ArtemisWidgetExtension.entitlements' 'missing file: not reported'

rm -rf "$app"
run_embed "$archive" T7TEAM
[ "$status" -ne 0 ] || fail 'an archive without an app was accepted'
assert_contains "$err" 'Expected one app' 'no app: not reported'

run_embed "$archive"
[ "$status" -eq 2 ] || fail 'a missing team was accepted'
passed '5 embed cases passed.'

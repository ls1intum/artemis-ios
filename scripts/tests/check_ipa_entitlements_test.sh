#!/bin/bash
source "$(dirname "$0")/lib.sh"

entitlements() {
    local file=$1 body=''
    shift
    for entry in "$@"; do
        body+="<key>${entry%%=*}</key><string>${entry#*=}</string>"
    done
    cat > "$file" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>$body</dict></plist>
PLIST
}

source "$scripts_root/check-ipa-entitlements.sh"

entitlements "$workspace/source.plist" aps-environment=development keychain-access-groups=group associated-domains=applinks:example.org
entitlements "$workspace/signed.plist" aps-environment=production keychain-access-groups=T7.group associated-domains=applinks:example.org \
    application-identifier=T7.app

# What the export makes of the entitlements of the project: the values change, the keys stay.
assert_equals "$(missing_entitlements "$workspace/source.plist" "$workspace/signed.plist")" '' 'a complete signature was reported'

# An archive without a signature: only what the export adds itself.
entitlements "$workspace/unsigned.plist" application-identifier=T7.app get-task-allow=false
findings=$(missing_entitlements "$workspace/source.plist" "$workspace/unsigned.plist")
for key in aps-environment keychain-access-groups associated-domains; do
    assert_contains "$findings" "missing $key" "the unsigned IPA lacks $key"
done

entitlements "$workspace/development.plist" aps-environment=development keychain-access-groups=T7.group associated-domains=applinks:example.org
assert_equals "$(missing_entitlements "$workspace/source.plist" "$workspace/development.plist")" 'aps-environment is development, not production' \
    'a development push environment was accepted for the App Store'

# A target without push does not need an environment, and an extra signed key is fine.
entitlements "$workspace/keychain.plist" keychain-access-groups=group
entitlements "$workspace/keychain-signed.plist" keychain-access-groups=T7.group application-identifier=T7.ext
assert_equals "$(missing_entitlements "$workspace/keychain.plist" "$workspace/keychain-signed.plist")" '' 'extra signed keys were reported'

# The whole script on an IPA: a repository with the entitlements files, a fake codesign that reads what the test "signed".
repository="$workspace/repository"
mkdir -p "$repository/scripts" "$repository/ArtemisNotificationExtension" "$workspace/bin"
cp "$scripts_root/check-ipa-entitlements.sh" "$scripts_root/entitlements.sh" "$repository/scripts/"
cp "$workspace/source.plist" "$repository/Artemis.entitlements"
cp "$workspace/keychain.plist" "$repository/ArtemisNotificationExtension/ArtemisNotificationExtension.entitlements"
write_executable "$workspace/bin/codesign" <<'SH'
#!/bin/bash
# codesign -d --entitlements :- BUNDLE
bundle=$4
name=$(basename "$bundle")
file="$ARTEMIS_TEST_SIGNED/${name%.*}.plist"
[ -f "$file" ] || exit 1
cat "$file"
SH
make_ipa() {
    local signed=$1
    rm -rf "$workspace/ipa" "$workspace/App.ipa"
    mkdir -p "$workspace/ipa/Payload/Artemis.app/PlugIns/ArtemisNotificationExtension.appex" "$workspace/signed"
    cp "$signed/Artemis.plist" "$workspace/signed/Artemis.plist"
    cp "$signed/ArtemisNotificationExtension.plist" "$workspace/signed/ArtemisNotificationExtension.plist"
    (cd "$workspace/ipa" && zip -qr "$workspace/App.ipa" Payload)
}
run_check() {
    run_captured env "PATH=$workspace/bin:$PATH" "ARTEMIS_TEST_SIGNED=$workspace/signed" bash "$repository/scripts/check-ipa-entitlements.sh" "$workspace/App.ipa"
}

mkdir -p "$workspace/good" "$workspace/bad"
cp "$workspace/signed.plist" "$workspace/good/Artemis.plist"
cp "$workspace/keychain-signed.plist" "$workspace/good/ArtemisNotificationExtension.plist"
make_ipa "$workspace/good"
run_check
[ "$status" -eq 0 ] || fail "good IPA: $out$err"
assert_contains "$out" 'Artemis: all entitlements of Artemis.entitlements are signed.' 'good IPA: no app summary'
assert_contains "$out" 'ArtemisNotificationExtension: all entitlements' 'good IPA: no extension summary'

# The pipeline before the fix: both bundles carry only what the export adds.
cp "$workspace/unsigned.plist" "$workspace/bad/Artemis.plist"
cp "$workspace/unsigned.plist" "$workspace/bad/ArtemisNotificationExtension.plist"
make_ipa "$workspace/bad"
run_check
[ "$status" -ne 0 ] || fail "unsigned IPA was accepted: $out$err"
assert_contains "$err" 'Artemis: the signed entitlements differ from Artemis.entitlements' 'unsigned IPA: the app was not reported'
assert_contains "$err" 'missing aps-environment' 'unsigned IPA: the push entitlement was not reported'
assert_contains "$err" 'ArtemisNotificationExtension: the signed entitlements differ' 'unsigned IPA: the extension was not reported'

# A bundle that codesign cannot read counts as unsigned.
rm -f "$workspace/signed/ArtemisNotificationExtension.plist"
run_check
[ "$status" -ne 0 ] || fail "unreadable entitlements were accepted"
assert_contains "$err" 'ArtemisNotificationExtension has no readable entitlements' 'unreadable: not reported'

passed '7 entitlement checks passed.'

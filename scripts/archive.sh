#!/bin/bash
# Archives the app in Release and exports the IPA for App Store Connect to build/App.ipa.
#
# The archive is not signed by Xcode. The export signs it: Xcode uses the API key to get the distribution certificate and
# the provisioning profiles of the team from Apple, so no certificate or profile has to be installed on the machine.
# An unsigned archive has no entitlements, so embed-entitlements.sh signs its bundles ad hoc with the entitlements of the
# project first, and the export keeps them; without them iOS refuses the app a push token. Signing the archive through
# Xcode instead makes a development certificate on every run and fails on the second one (see embed-entitlements.sh).
# check-ipa-entitlements.sh checks the exported IPA.
#
# Environment: BUILD_NUMBER, and API_KEY_ID, API_KEY_ISSUER_ID and API_KEY_PASSWORD as described in api-key.sh.
set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# The team of the university, which owns the app.
team_id=T7PP2KY2B6

: "${BUILD_NUMBER:?BUILD_NUMBER must be set to the build number of this archive.}"
# shellcheck source=scripts/api-key.sh
source "$repository_root/scripts/api-key.sh"
# shellcheck source=scripts/temporary-keychain.sh
source "$repository_root/scripts/temporary-keychain.sh"
write_api_key
# The API key goes first, so that nothing in the keychain cleanup can leave it behind.
cleanup() {
    rm -rf "${api_key_directory:-}"
    restore_keychains
}
trap cleanup EXIT
use_temporary_keychain

archive="$repository_root/build/Artemis.xcarchive"
export_directory="$repository_root/build/app-export"
logs="$repository_root/build/app-logs"
rm -rf "$archive" "$export_directory" "$logs" "$repository_root/build/App.ipa"
mkdir -p "$export_directory" "$logs"

signing=(
    -allowProvisioningUpdates
    -authenticationKeyPath "$api_key_path"
    -authenticationKeyID "$API_KEY_ID"
    -authenticationKeyIssuerID "$API_KEY_ISSUER_ID"
)

# Runs xcodebuild through the wrapper that merges its diagnostics, keeps the log and reports a failure.
run_xcodebuild() {
    local name=$1
    shift
    local status
    set +e
    "$repository_root/scripts/xcodebuild-with-diagnostics.sh" "$@" 2>&1 | tee "$logs/$name.log"
    status=${PIPESTATUS[0]}
    set -e
    if [ "$status" -ne 0 ]; then
        echo "error: The $name failed (exit $status)." >&2
        exit "$status"
    fi
}

cd "$repository_root"
run_xcodebuild archive clean archive \
    -project "$repository_root/Artemis.xcodeproj" \
    -scheme Artemis \
    -configuration Release \
    -destination generic/platform=iOS \
    -archivePath "$archive" \
    -derivedDataPath "$repository_root/.DerivedData" \
    -clonedSourcePackagesDirPath "$repository_root/.SwiftPackages" \
    -skipMacroValidation -skipPackagePluginValidation \
    CODE_SIGNING_ALLOWED=NO \
    CURRENT_PROJECT_VERSION="$BUILD_NUMBER"

"$repository_root/scripts/embed-entitlements.sh" "$archive" "$team_id"

# The build number stays the one of CI, so Xcode must not renumber the build on export.
cat > "$export_directory/ExportOptions.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>method</key>
    <string>app-store-connect</string>
    <key>destination</key>
    <string>export</string>
    <key>signingStyle</key>
    <string>automatic</string>
    <key>teamID</key>
    <string>$team_id</string>
    <key>manageAppVersionAndBuildNumber</key>
    <false/>
</dict>
</plist>
PLIST
plutil -lint "$export_directory/ExportOptions.plist" >/dev/null

run_xcodebuild export -exportArchive \
    -archivePath "$archive" \
    -exportPath "$export_directory" \
    -exportOptionsPlist "$export_directory/ExportOptions.plist" \
    "${signing[@]}"

"$repository_root/scripts/check-build-warnings.sh" "$logs/*.log"

ipas=("$export_directory"/*.ipa)
if [ ! -e "${ipas[0]}" ]; then
    ipas=()
fi
if [ ${#ipas[@]} -ne 1 ]; then
    echo "error: Expected one exported IPA, found ${#ipas[@]}." >&2
    exit 1
fi
cp "${ipas[0]}" "$repository_root/build/App.ipa"
echo "Exported build/App.ipa with build number $BUILD_NUMBER."

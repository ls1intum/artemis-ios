#!/bin/bash
# Signs the bundles of an unsigned archive ad hoc with the entitlements of their targets.
#
# An archive that Xcode did not sign records no entitlements, and the export signs with what it finds in the archive, so
# the IPA would have none of aps-environment, the keychain group, the associated domains and the communication
# notifications entitlement; iOS then refuses the app a push token. Xcode can not sign the archive without a signing
# certificate for development: it makes one in the account of the team on every run, loses its key with the temporary
# keychain, and refuses the next run ("Revoke certificate"). Xcode 27 does not sign ad hoc either, but codesign does, and
# the export keeps the entitlements of an existing signature, changes aps-environment to production and signs with the
# distribution certificate and the provisioning profiles.
#
# Usage: embed-entitlements.sh ARCHIVE TEAM_ID
set -euo pipefail

root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
# shellcheck source=scripts/entitlements.sh
source "$root/scripts/entitlements.sh"

[ $# -eq 2 ] || { echo "usage: $0 ARCHIVE TEAM_ID" >&2; exit 2; }
archive=$1
team_id=$2

work=$(mktemp -d "${TMPDIR:-/tmp}/embed-entitlements.XXXXXX")
trap 'rm -rf "$work"' EXIT

# sign_bundle BUNDLE: the entitlements file of the project with the team prefix filled in, as Xcode writes it.
sign_bundle() {
    local bundle=$1 name bundle_id source expanded
    name=$(basename "$bundle")
    name=${name%.*}
    if ! source=$(source_entitlements "$root" "$name"); then
        echo "error: $name has no $name.entitlements in the project." >&2
        exit 1
    fi
    bundle_id=$(plutil -extract CFBundleIdentifier raw -o - "$bundle/Info.plist")
    expanded="$work/$name.entitlements"
    plutil -convert xml1 -o - "$source" | sed "s|\$(AppIdentifierPrefix)|$team_id.|g" > "$expanded"
    # PlistBuddy, because plutil reads the dots of a key as a path.
    /usr/libexec/PlistBuddy -c "Add :application-identifier string $team_id.$bundle_id" \
        -c "Add :com.apple.developer.team-identifier string $team_id" "$expanded"
    codesign --force --sign - --entitlements "$expanded" --generate-entitlement-der "$bundle"
    echo "Signed $name with the entitlements of ${source#"$root"/}."
}

apps=("$archive"/Products/Applications/*.app)
if [ ${#apps[@]} -ne 1 ] || [ ! -d "${apps[0]}" ]; then
    echo "error: Expected one app in $archive." >&2
    exit 1
fi
# The extensions first, because the signature of the app covers them.
for bundle in "${apps[0]}"/PlugIns/*.appex "${apps[0]}"; do
    [ -d "$bundle" ] || continue
    sign_bundle "$bundle"
done

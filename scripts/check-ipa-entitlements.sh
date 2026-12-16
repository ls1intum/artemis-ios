#!/bin/bash
# Checks that an exported IPA carries the entitlements that the project asks for.
#
# An archive that is made without a signature has none, and the export does not add them. The app then has no
# `aps-environment` and iOS refuses it a push token, and the notification extension cannot read the keychain item that
# holds the key of the notifications. Nothing in the build or in Apple's validation of the IPA reports that, so the
# check compares each bundle in the IPA with the .entitlements file of its target.
#
# Usage: check-ipa-entitlements.sh IPA
set -euo pipefail

# The top level keys of an entitlements file, one per line.
entitlement_keys() {
    plutil -convert xml1 -o - "$1" | grep -E '^	<key>' | sed -E 's|^	<key>(.*)</key>$|\1|' | sort
}

# missing_entitlements SOURCE SIGNED: prints what is wrong with the signed entitlements of a bundle, one finding per line.
# Every key that the target asks for must be signed. Values differ from the source on purpose (the export turns
# `aps-environment` from development into production and fills in the team prefix), so only that one is compared.
missing_entitlements() {
    local source=$1 signed=$2 key
    local signed_keys
    signed_keys=$(entitlement_keys "$signed")
    while IFS= read -r key; do
        [ -n "$key" ] || continue
        if ! printf '%s\n' "$signed_keys" | grep -Fxq -- "$key"; then
            echo "missing $key"
        fi
    done < <(entitlement_keys "$source")
    if printf '%s\n' "$signed_keys" | grep -Fxq 'aps-environment'; then
        local environment
        environment=$(plutil -extract aps-environment raw -o - "$signed")
        [ "$environment" = production ] || echo "aps-environment is $environment, not production"
    fi
}

# The .entitlements file of a bundle: next to the project as NAME.entitlements, or in the folder of the target.
source_entitlements() {
    local root=$1 name=$2
    for candidate in "$root/$name.entitlements" "$root/$name/$name.entitlements"; do
        if [ -f "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

check_ipa() {
    local ipa=$1 root unpacked bundle name source signed problems=0 findings finding
    root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
    unpacked=$(mktemp -d "${TMPDIR:-/tmp}/ipa-entitlements.XXXXXX")
    trap 'rm -rf "$unpacked"' RETURN
    unzip -q "$ipa" -d "$unpacked"
    for bundle in "$unpacked"/Payload/*.app "$unpacked"/Payload/*.app/PlugIns/*.appex; do
        [ -d "$bundle" ] || continue
        name=$(basename "$bundle")
        name=${name%.*}
        if ! source=$(source_entitlements "$root" "$name"); then
            echo "$name: no .entitlements file in the project, nothing to compare"
            continue
        fi
        signed="$unpacked/$name.signed.plist"
        if ! codesign -d --entitlements :- "$bundle" > "$signed" 2>/dev/null || ! plutil -lint "$signed" >/dev/null 2>&1; then
            echo "error: $name has no readable entitlements, so the IPA is not signed with the ones of the project." >&2
            problems=1
            continue
        fi
        findings=$(missing_entitlements "$source" "$signed")
        if [ -n "$findings" ]; then
            echo "error: $name: the signed entitlements differ from ${source#"$root"/}:" >&2
            while IFS= read -r finding; do
                echo "  $finding" >&2
            done <<< "$findings"
            problems=1
        else
            echo "$name: all entitlements of ${source#"$root"/} are signed."
        fi
    done
    return $problems
}

if [ "${BASH_SOURCE[0]}" = "$0" ]; then
    [ $# -eq 1 ] || { echo "usage: $0 IPA" >&2; exit 2; }
    [ -f "$1" ] || { echo "error: $1 does not exist." >&2; exit 2; }
    check_ipa "$1"
fi

#!/bin/bash
# Sourced by the scripts that read the entitlements files of the project (embed-entitlements.sh and
# check-ipa-entitlements.sh).

# The top level keys of an entitlements file, one per line.
entitlement_keys() {
    plutil -convert xml1 -o - "$1" | grep -E '^	<key>' | sed -E 's|^	<key>(.*)</key>$|\1|' | sort
}

# source_entitlements ROOT NAME: the .entitlements file of a bundle, next to the project as NAME.entitlements or in the
# folder of the target. Fails when the project has none.
source_entitlements() {
    local root=$1 name=$2 candidate
    for candidate in "$root/$name.entitlements" "$root/$name/$name.entitlements"; do
        if [ -f "$candidate" ]; then
            echo "$candidate"
            return 0
        fi
    done
    return 1
}

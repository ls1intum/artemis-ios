#!/bin/bash
# Sourced by the scripts that sign.
#
# Xcode keeps the signing identity in the default keychain, and in the session of a CI runner that keychain is locked,
# so codesign fails with errSecInternalComponent. use_temporary_keychain makes a new keychain, unlocks it and puts it
# first for the rest of the script; restore_keychains puts the keychains back as they were and deletes the new one.

use_temporary_keychain() {
    keychain_directory=$(mktemp -d "${TMPDIR:-/tmp}/artemis-keychain.XXXXXX")
    keychain="$keychain_directory/artemis-signing.keychain-db"
    local password
    password=$(uuidgen)

    original_default_keychain=$(security default-keychain -d user | tr -d ' "')
    original_keychains=()
    local path
    while IFS= read -r path; do
        path=${path#"${path%%[![:space:]]*}"}
        path=${path%\"}
        original_keychains+=("${path#\"}")
    done < <(security list-keychains -d user)

    security create-keychain -p "$password" "$keychain"
    # The keychain stays unlocked for six hours, longer than any build.
    security set-keychain-settings -lut 21600 "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    security default-keychain -d user -s "$keychain"
    security list-keychains -d user -s "$keychain" "${original_keychains[@]}"
}

restore_keychains() {
    [ -n "${keychain:-}" ] || return 0
    if [ -n "$original_default_keychain" ]; then
        security default-keychain -d user -s "$original_default_keychain" || true
    fi
    if [ ${#original_keychains[@]} -gt 0 ]; then
        security list-keychains -d user -s "${original_keychains[@]}" || true
    fi
    security delete-keychain "$keychain" || true
    rm -rf "$keychain_directory"
}

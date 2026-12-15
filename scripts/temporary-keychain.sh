#!/bin/bash
# Sourced by the scripts that sign.
#
# Xcode keeps the signing identity in the default keychain, and in the session of a CI runner that keychain is locked,
# so codesign fails with errSecInternalComponent. use_temporary_keychain makes a new keychain, unlocks it and puts it
# first for the rest of the script; restore_keychains puts the keychains back as they were and deletes the new one.

# The state that restore_keychains needs is set up first, so it can run after a failure at any point.
keychain=''
keychain_directory=''
original_default_keychain=''
original_keychains=()

use_temporary_keychain() {
    keychain_directory=$(mktemp -d "${TMPDIR:-/tmp}/artemis-keychain.XXXXXX")
    local password path
    password=$(uuidgen)

    original_default_keychain=$(security default-keychain -d user | tr -d ' "')
    original_keychains=()
    while IFS= read -r path; do
        path=${path#"${path%%[![:space:]]*}"}
        path=${path%\"}
        original_keychains+=("${path#\"}")
    done < <(security list-keychains -d user)

    security create-keychain -p "$password" "$keychain_directory/artemis-signing.keychain-db"
    keychain="$keychain_directory/artemis-signing.keychain-db"
    # The keychain stays unlocked for six hours, longer than any build.
    security set-keychain-settings -lut 21600 "$keychain"
    security unlock-keychain -p "$password" "$keychain"
    security default-keychain -d user -s "$keychain"
    security list-keychains -d user -s "$keychain" "${original_keychains[@]}"
}

# Never fails, so that the cleanup that follows it always runs.
restore_keychains() {
    if [ -n "$keychain" ]; then
        if [ -n "$original_default_keychain" ]; then
            security default-keychain -d user -s "$original_default_keychain" || true
        fi
        if [ ${#original_keychains[@]} -gt 0 ]; then
            security list-keychains -d user -s "${original_keychains[@]}" || true
        fi
        security delete-keychain "$keychain" || true
    fi
    if [ -n "$keychain_directory" ]; then
        rm -rf "$keychain_directory"
    fi
    return 0
}

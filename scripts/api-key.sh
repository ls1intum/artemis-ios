#!/bin/bash
# Sourced by the scripts that talk to App Store Connect.
#
# write_api_key writes the API key from the environment to a temporary directory as AuthKey_<id>.p8, which Xcode and
# altool read by that name. The caller removes $api_key_directory when it is done.
#
# Environment: API_KEY_ID, API_KEY_ISSUER_ID, and API_KEY_PASSWORD, which holds the contents of the .p8 file, either as
# the text of the key or as base64.

write_api_key() {
    : "${API_KEY_ID:?API_KEY_ID must be the id of the App Store Connect API key.}"
    : "${API_KEY_ISSUER_ID:?API_KEY_ISSUER_ID must be the issuer id of the App Store Connect API key.}"
    : "${API_KEY_PASSWORD:?API_KEY_PASSWORD must be the contents of the App Store Connect API key.}"
    api_key_directory=$(mktemp -d "${TMPDIR:-/tmp}/artemis-api-key.XXXXXX")
    api_key_path="$api_key_directory/AuthKey_$API_KEY_ID.p8"
    case "$API_KEY_PASSWORD" in
        *"PRIVATE KEY"*) printf '%s\n' "$API_KEY_PASSWORD" > "$api_key_path" ;;
        *) printf '%s' "$API_KEY_PASSWORD" | base64 --decode > "$api_key_path" ;;
    esac
    chmod 600 "$api_key_path"
}

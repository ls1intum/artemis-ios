#!/bin/bash
# Uploads an IPA to TestFlight, or only validates it with App Store Connect.
#
#   upload-testflight.sh [--validate] IPA
#
# Environment: API_KEY_ID, API_KEY_ISSUER_ID and API_KEY_PASSWORD as described in api-key.sh.
set -euo pipefail

repository_root=$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)
action=--upload-app
if [ "${1:-}" = --validate ]; then
    action=--validate-app
    shift
fi
if [ $# -ne 1 ]; then
    echo "Usage: upload-testflight.sh [--validate] IPA" >&2
    exit 2
fi
ipa=$1
if [ ! -f "$ipa" ]; then
    echo "error: There is no IPA at $ipa." >&2
    exit 1
fi

# shellcheck source=scripts/api-key.sh
source "$repository_root/scripts/api-key.sh"
write_api_key
trap 'rm -rf "$api_key_directory"' EXIT

# altool finds the key by its file name in this directory.
API_PRIVATE_KEYS_DIR="$api_key_directory" xcrun altool "$action" \
    --file "$ipa" --type ios --apiKey "$API_KEY_ID" --apiIssuer "$API_KEY_ISSUER_ID"

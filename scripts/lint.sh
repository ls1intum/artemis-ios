#!/bin/sh
set -eu

repository_root=$(CDPATH='' cd -- "$(dirname -- "$0")/.." && pwd)
resolved="$repository_root/Artemis.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved"
# Package.resolved is JSON, which plutil reads without any other tool.
pin_count=0
lint_identity=
lint_version=
index=0
while identity=$(plutil -extract "pins.$index.identity" raw -o - "$resolved" 2>/dev/null); do
    case "$identity" in
        swiftlint|swiftlintplugins)
            pin_count=$((pin_count + 1))
            lint_identity=$identity
            lint_version=$(plutil -extract "pins.$index.state.version" raw -o - "$resolved" 2>/dev/null || true)
            ;;
    esac
    index=$((index + 1))
done
if [ "$pin_count" -ne 1 ]; then
    echo "error: Package.resolved must pin exactly one SwiftLint package." >&2
    exit 1
fi
if [ -z "$lint_version" ]; then
    echo "error: Package.resolved must pin a SwiftLint release version." >&2
    exit 1
fi
lint_binary=

matches_pinned_version() {
    [ -x "$1" ] || return 1
    candidate_version=$("$1" --version 2>/dev/null) || return 1
    [ "$candidate_version" = "$lint_version" ]
}

# Ignore artifacts from older resolutions, including a different SwiftLint package.
for artifacts in \
    "${BUILD_DIR:-$repository_root/build/Products}/../../SourcePackages/artifacts" \
    "$repository_root/build/test-derived-data/SourcePackages/artifacts" \
    "$repository_root/.SwiftPackages/artifacts"; do
    for candidate in \
        "$artifacts/$lint_identity/SwiftLintBinary/"*.artifactbundle/macos/swiftlint \
        "$artifacts/$lint_identity/SwiftLintBinary/"*.artifactbundle/swiftlint-*-macos/bin/swiftlint; do
        if matches_pinned_version "$candidate"; then
            lint_binary=$candidate
            break 2
        fi
    done
done

if [ -z "$lint_binary" ]; then
    lint_binary=$(command -v swiftlint || true)
fi
if [ -z "$lint_binary" ] || ! matches_pinned_version "$lint_binary"; then
    echo "error: SwiftLint $lint_version from pinned package $lint_identity is unavailable. Resolve Swift package dependencies or install the matching SwiftLint version." >&2
    exit 1
fi

cd "$repository_root"
exec "$lint_binary" lint --strict --config "$repository_root/.swiftlint.yml" "$@"

#!/bin/bash
# Fails when a build log contains a warning or a deprecation notice.
#
#   check-build-warnings.sh LOG_OR_GLOB...
#
# A pattern is expanded here, so it can be quoted to match logs that do not exist yet when the command is written.
set -euo pipefail

escape=$(printf '\033')
pattern='(^|[[:space:]])warning:|(^|[^[:alnum:]_])(is|was|has been)[[:space:]]+deprecated([^[:alnum:]_]|$)'

logs=()
for argument in "$@"; do
    while IFS= read -r path; do
        [ -f "$path" ] || continue
        known=false
        for log in ${logs[@]+"${logs[@]}"}; do
            [ "$log" = "$path" ] && known=true
        done
        [ "$known" = true ] || logs+=("$path")
    done < <(compgen -G "$argument" || true)
done

if [ ${#logs[@]} -eq 0 ]; then
    echo "error: No build logs found for warning verification." >&2
    exit 1
fi

warnings=""
for log in "${logs[@]}"; do
    found=$(sed "s/${escape}\[[0-9;]*m//g" "$log" | grep -nEi "$pattern" | sed "s|^|$log:|" || true)
    if [ -n "$found" ]; then
        warnings="${warnings}${found}"$'\n'
    fi
done

if [ -n "$warnings" ]; then
    count=$(printf '%s' "$warnings" | grep -c '')
    printf '%s' "$warnings" | head -n 30 >&2
    echo "error: Build emitted $count warning diagnostics." >&2
    exit 1
fi
echo "Verified ${#logs[@]} build logs: no warning diagnostics."

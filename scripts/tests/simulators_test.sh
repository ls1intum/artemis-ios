#!/bin/bash
source "$(dirname "$0")/lib.sh"

# A simctl that lists the given runtimes. Each runtime is VERSION:AVAILABLE:DEVICE,DEVICE... and each device FAMILY=NAME,
# the newest first as simctl lists them.
write_simctl() {
    local json='{"runtimes":[' separator='' runtime version available devices device types type_separator family name
    for runtime in "$@"; do
        IFS=: read -r version available devices <<< "$runtime"
        types='' type_separator=''
        IFS=, read -ra device <<< "$devices"
        for entry in "${device[@]}"; do
            family=${entry%%=*}
            name=${entry#*=}
            types+="$type_separator{\"productFamily\":\"$family\",\"name\":\"$name\",\"identifier\":\"type.${name// /-}\"}"
            type_separator=,
        done
        json+="$separator{\"version\":\"$version\",\"isAvailable\":$available,\"name\":\"iOS $version\","
        json+="\"identifier\":\"runtime.iOS-${version//./-}\",\"supportedDeviceTypes\":[$types]}"
        separator=,
    done
    json+=']}'
    write_executable "$workspace/bin/xcrun" <<SCRIPT
#!/bin/bash
[ "\$*" = 'simctl list runtimes --json' ] || { echo "unexpected: \$*" >&2; exit 1; }
cat <<'JSON'
$json
JSON
SCRIPT
}

# pick_device FAMILY [PATTERN]: runs select_simulator_device in a new shell and prints the outcome as RUNTIME|DEVICE or none.
pick_device() {
    PATH="$workspace/bin:$PATH" bash -c 'source "$1/simulators.sh"; shift
        if select_simulator_device "$@"; then echo "$simulator_runtime_version|$simulator_device_name|$simulator_device_type"; else echo none; fi' \
        _ "$scripts_root" "$@"
}

write_simctl \
    '27.1:true:iPhone=iPhone Duo' \
    '26.2:true:iPhone=iPhone 17 Pro,iPhone=iPhone 17 Pro Max,iPad=iPad Pro 13-inch (M5) (16GB),iPad=iPad Pro 13-inch (M5),iPad=iPad Pro 13-inch (M4)' \
    '26.0:true:iPhone=iPhone 16 Pro Max' \
    '18.5:true:iPhone=iPhone 16 Pro Max,iPad=iPad Pro 13-inch (M4)' \
    '28.0:false:iPhone=iPhone 99'

# The newest runtime that has a device of the family wins, and its first device, which is the newest model.
assert_equals "$(pick_device iPhone)" '27.1|iPhone Duo|type.iPhone-Duo' 'any iPhone: wrong device'
assert_equals "$(pick_device iPad)" '26.2|iPad Pro 13-inch (M5) (16GB)|type.iPad-Pro-13-inch-(M5)-(16GB)' 'any iPad: wrong device'

# A name pattern skips the runtimes and devices that do not match.
assert_equals "$(pick_device iPhone 'Pro Max$')" '26.2|iPhone 17 Pro Max|type.iPhone-17-Pro-Max' 'iPhone Pro Max: wrong device'
assert_equals "$(pick_device iPad '^iPad Pro 13-inch [(]M[0-9]+[)]$')" '26.2|iPad Pro 13-inch (M5)|type.iPad-Pro-13-inch-(M5)' \
    'iPad 13-inch: wrong device'

# Runtimes older than iOS 26 and runtimes that are not available are never used.
assert_equals "$(pick_device iPhone 'iPhone 99')" none 'unavailable runtime was used'
assert_equals "$(pick_device iPad 'iPad Pro 13-inch [(]M4[)]$')" '26.2|iPad Pro 13-inch (M4)|type.iPad-Pro-13-inch-(M4)' \
    'older runtime was preferred over a newer one'
assert_equals "$(pick_device iPhone 'nothing')" none 'a pattern without a device did not fail'
passed '7 simulator selection cases passed.'

#!/bin/bash
# Finds the iOS simulators that can be created on this machine. Sourced by test.sh and screenshots.sh.

# list_simulator_devices: prints one line for each device type of each installed iOS runtime of version 26 or later:
#
#   RUNTIME_VERSION|RUNTIME_IDENTIFIER|RUNTIME_NAME|PRODUCT_FAMILY|DEVICE_TYPE_IDENTIFIER|DEVICE_NAME
#
# The runtimes come in the order of simctl and the device types in the order of their runtime. plutil reads the JSON of
# simctl, so no other tool is needed.
list_simulator_devices() {
    local runtimes index=0 type_index identifier version available name family
    runtimes=$(xcrun simctl list runtimes --json)
    while identifier=$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.identifier" raw -o - - 2>/dev/null); do
        version=$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.version" raw -o - - 2>/dev/null || true)
        available=$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.isAvailable" raw -o - - 2>/dev/null || true)
        case "$identifier" in
            *.iOS-*)
                if [ "$available" = true ] && [ "${version%%.*}" -ge 26 ] 2>/dev/null; then
                    name=$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.name" raw -o - - 2>/dev/null || true)
                    type_index=0
                    while family=$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.supportedDeviceTypes.$type_index.productFamily" raw -o - - 2>/dev/null); do
                        printf '%s|%s|%s|%s|%s|%s\n' "$version" "$identifier" "$name" "$family" \
                            "$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.supportedDeviceTypes.$type_index.identifier" raw -o - - 2>/dev/null)" \
                            "$(printf '%s' "$runtimes" | plutil -extract "runtimes.$index.supportedDeviceTypes.$type_index.name" raw -o - - 2>/dev/null)"
                        type_index=$((type_index + 1))
                    done
                fi
                ;;
        esac
        index=$((index + 1))
    done
}

# select_simulator_device FAMILY [NAME_PATTERN]: sets simulator_runtime, simulator_runtime_name, simulator_runtime_version,
# simulator_device_type and simulator_device_name to the newest iOS runtime that has a device of the product family
# FAMILY (iPhone or iPad), optionally with a name that matches the extended regular expression NAME_PATTERN. Of the
# matching devices of that runtime it takes the first, which is the newest model, because simctl lists the newest first.
# The output of list_simulator_devices can be passed in the variable simulator_devices to avoid listing again.
# Returns 1 for no device.
select_simulator_device() {
    local family=$1 pattern=${2:-.} devices selected
    devices=${simulator_devices:-$(list_simulator_devices)}
    selected=$(printf '%s\n' "$devices" |
        PATTERN=$pattern awk -F'|' -v family="$family" '$4 == family && $6 ~ ENVIRON["PATTERN"]' |
        sort -s -t'|' -k1,1Vr | sed -n 1p)
    [ -n "$selected" ] || return 1
    IFS='|' read -r simulator_runtime_version simulator_runtime simulator_runtime_name _ simulator_device_type \
        simulator_device_name <<< "$selected"
}

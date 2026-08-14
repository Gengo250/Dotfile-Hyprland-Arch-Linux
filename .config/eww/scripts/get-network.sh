#!/usr/bin/env bash

set -u

run_nmcli() {
    timeout 2s nmcli "$@" 2>/dev/null
}

unescape_nmcli_field() {
    local value=$1
    value=${value//\\:/:}
    value=${value//\\\\/\\}
    printf '%s' "$value"
}

first_non_empty() {
    local value
    for value in "$@"; do
        if [[ -n "$value" && "$value" != "--" ]]; then
            printf '%s\n' "$value"
            return 0
        fi
    done
    return 1
}

connection_type=$(
    run_nmcli -t -f DEVICE,TYPE,STATE device |
        awk -F: '$3 == "connected" && ($2 == "wifi" || $2 == "ethernet") { print $2; exit }'
)

case "$connection_type" in
    wifi)
        wifi_device=$(
            run_nmcli -t -f DEVICE,TYPE,STATE device |
                awk -F: '$2 == "wifi" && $3 == "connected" { print $1; exit }'
        )
        ssid=$(
            run_nmcli -t -f ACTIVE,SSID dev wifi |
                awk -F: '$1 == "yes" { sub(/^[^:]*:/, ""); print; exit }'
        )
        ssid=$(unescape_nmcli_field "$ssid")
        device_connection=$(
            [[ -n "$wifi_device" ]] && run_nmcli -g GENERAL.CONNECTION device show "$wifi_device" |
                awk 'NF { print; exit }'
        )
        active_connection=$(
            run_nmcli -t -f NAME,TYPE connection show --active |
                awk -F: '$2 == "802-11-wireless" { sub(/:[^:]*$/, ""); print; exit }'
        )
        active_connection=$(unescape_nmcli_field "$active_connection")
        ssid=$(first_non_empty "$ssid" "$device_connection" "$active_connection" || true)
        printf '%s\n' "${ssid:-Wi-Fi}"
        ;;
    ethernet)
        ethernet_name=$(
            run_nmcli -t -f NAME,TYPE connection show --active |
                awk -F: '$2 == "802-3-ethernet" { print $1; exit }'
        )
        printf '%s\n' "${ethernet_name:-Ethernet}"
        ;;
    *)
        printf 'Offline\n'
        ;;
esac

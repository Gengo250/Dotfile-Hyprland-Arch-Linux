#!/usr/bin/env bash

set -u

run_nmcli() {
    timeout 2s nmcli "$@" 2>/dev/null
}

connection_type=$(
    run_nmcli -t -f TYPE,STATE device |
        awk -F: '$2 == "connected" && ($1 == "wifi" || $1 == "ethernet") { print $1; exit }'
)

if [[ "$connection_type" == "ethernet" ]]; then
    printf '󰈀\n'
elif [[ "$connection_type" == "wifi" ]]; then
    strength=$(
        run_nmcli -t -f IN-USE,SIGNAL dev wifi |
            awk -F: '$1 == "*" { print $2; exit }'
    )
    strength=${strength:-0}

    if (( strength > 80 )); then
        printf '󰤨\n'
    elif (( strength > 60 )); then
        printf '󰤥\n'
    elif (( strength > 40 )); then
        printf '󰤢\n'
    elif (( strength > 20 )); then
        printf '󰤟\n'
    elif (( strength >= 0 )); then
        printf '󰤯\n'
    else
        printf '󰤭\n'
    fi
else
    printf '󰤭\n'
fi

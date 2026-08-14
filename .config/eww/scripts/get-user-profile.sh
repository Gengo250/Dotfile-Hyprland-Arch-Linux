#!/usr/bin/env bash

set -u

username=$(id -un 2>/dev/null || printf 'user')
hostname=$(</proc/sys/kernel/hostname)
shell_name=$(basename "${SHELL:-unknown}")
os_name=$(awk -F= '$1 == "PRETTY_NAME" { value=$2; gsub(/^"|"$/, "", value); print value; exit }' /etc/os-release)

uptime_raw=$(</proc/uptime)
uptime_seconds=${uptime_raw%%.*}
uptime_days=$((uptime_seconds / 86400))
uptime_hours=$(((uptime_seconds % 86400) / 3600))
uptime_minutes=$(((uptime_seconds % 3600) / 60))

if ((uptime_days > 0)); then
  uptime_label=$(printf '%dd %02dh' "$uptime_days" "$uptime_hours")
else
  uptime_label=$(printf '%02dh %02dm' "$uptime_hours" "$uptime_minutes")
fi

jq -cn \
  --arg username "$username" \
  --arg hostname "$hostname" \
  --arg os "${os_name:-Linux}" \
  --arg shell "$shell_name" \
  --arg uptime "$uptime_label" \
  '{username: $username, hostname: $hostname, os: $os, shell: $shell, uptime: $uptime}'

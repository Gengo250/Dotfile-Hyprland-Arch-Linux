#!/usr/bin/env bash
set -euo pipefail

wifi_script="${WIFI_SCRIPT:-$HOME/scripts/wifi_settings.sh}"

if [[ ! -x "$wifi_script" ]]; then
    notify-send "Network" "Script de Wi-Fi nao executavel: $wifi_script" 2>/dev/null || true
    exit 1
fi

case "${1:-}" in
    --validate|--nmtui)
        exec "$wifi_script" "$@"
        ;;
esac

if [[ "${WIFI_MENU_VALIDATE:-0}" == "1" ]]; then
    exec "$wifi_script" "$@"
fi

setsid -f "$wifi_script" "$@" >/dev/null 2>&1

#!/usr/bin/env bash
set -euo pipefail

ICON_WIFI="$HOME/.config/eww/icons/wifi-solid.svg"
ROFI_CONFIG="$HOME/.config/rofi/config.rasi"
ROFI_PASSWORD_CONFIG="$HOME/.config/rofi/config-password.rasi"
NMTUI_CMD="${NMTUI_CMD:-nmtui}"

notify_network() {
    local message="$1"
    notify-send "Network" "$message" --icon "$ICON_WIFI" 2>/dev/null || true
}

require_command() {
    local command_name="$1"
    if ! command -v "$command_name" >/dev/null 2>&1; then
        notify_network "Comando obrigatorio ausente: $command_name"
        exit 1
    fi
}

run_rofi() {
    local prompt="$1"
    shift

    if [[ -f "$ROFI_CONFIG" ]]; then
        rofi -dmenu -i -p "$prompt" -config "$ROFI_CONFIG" "$@"
    else
        rofi -dmenu -i -p "$prompt" "$@"
    fi
}

ask_password() {
    if [[ -f "$ROFI_PASSWORD_CONFIG" ]]; then
        rofi -dmenu -password -p "Senha Wi-Fi" -config "$ROFI_PASSWORD_CONFIG"
    else
        rofi -dmenu -password -p "Senha Wi-Fi"
    fi
}

open_nmtui() {
    if ! command -v "$NMTUI_CMD" >/dev/null 2>&1; then
        notify_network "nmtui nao encontrado no PATH"
        exit 1
    fi

    if command -v kitty >/dev/null 2>&1; then
        setsid -f kitty --title "nmtui Wi-Fi" "$NMTUI_CMD" >/dev/null 2>&1
    elif command -v alacritty >/dev/null 2>&1; then
        setsid -f alacritty --title "nmtui Wi-Fi" -e "$NMTUI_CMD" >/dev/null 2>&1
    elif command -v foot >/dev/null 2>&1; then
        setsid -f foot -T "nmtui Wi-Fi" "$NMTUI_CMD" >/dev/null 2>&1
    else
        notify_network "Abra um terminal e rode nmtui"
        exit 1
    fi
}

build_network_records() {
    nmcli -t -f IN-USE,SSID,SECURITY,SIGNAL device wifi list 2>/dev/null |
        awk -F: '
            function unescape(value) {
                gsub(/\\:/, ":", value)
                gsub(/\\\\/, "\\", value)
                return value
            }

            {
                field_count = split($0, fields, ":")
                if (field_count < 4) {
                    next
                }

                in_use = fields[1]
                signal = fields[field_count]
                security = fields[field_count - 1]
                ssid = fields[2]
                for (i = 3; i <= field_count - 2; i++) {
                    ssid = ssid ":" fields[i]
                }

                ssid = unescape(ssid)
                security = unescape(security)

                if (ssid == "" || seen[ssid]++) {
                    next
                }

                active = (in_use == "*" ? "●" : " ")
                lock = (security == "" || security == "--" ? "" : "")
                idx++

                printf "%d\t%s\t%s\t%s %s %3s%%  %s\n", idx, ssid, security, active, lock, signal, ssid
            }
        '
}

find_saved_profile_for_ssid() {
    local ssid="$1"
    local profile profile_ssid

    while IFS= read -r profile; do
        [[ -z "$profile" ]] && continue
        profile_ssid=$(nmcli -g 802-11-wireless.ssid connection show "$profile" 2>/dev/null | head -n 1 || true)
        if [[ "$profile_ssid" == "$ssid" ]]; then
            printf '%s\n' "$profile"
            return 0
        fi
    done < <(nmcli -t -f NAME,TYPE connection show 2>/dev/null | awk -F: '$2 == "802-11-wireless" {print $1}')

    return 1
}

connect_with_password() {
    local ssid="$1"
    local password

    password=$(ask_password || true)
    [[ -z "$password" ]] && exit 0

    if nmcli device wifi connect "$ssid" password "$password" >/dev/null 2>&1; then
        notify_network "Conectado em \"$ssid\""
    else
        notify_network "Falha ao conectar em \"$ssid\""
        exit 1
    fi
}

connect_open_network() {
    local ssid="$1"

    if nmcli device wifi connect "$ssid" >/dev/null 2>&1; then
        notify_network "Conectado em \"$ssid\""
    else
        notify_network "Falha ao conectar em \"$ssid\""
        exit 1
    fi
}

connect_network() {
    local ssid="$1"
    local security="$2"
    local saved_profile

    if saved_profile=$(find_saved_profile_for_ssid "$ssid"); then
        if nmcli connection up id "$saved_profile" >/dev/null 2>&1; then
            notify_network "Conectado em \"$ssid\""
            exit 0
        fi
    fi

    if [[ -n "$security" && "$security" != "--" ]]; then
        connect_with_password "$ssid"
    else
        connect_open_network "$ssid"
    fi
}

case "${1:-}" in
    --nmtui)
        open_nmtui
        exit 0
        ;;
    --validate)
        WIFI_MENU_VALIDATE=1
        ;;
esac

require_command nmcli
require_command rofi

# Estado atual do Wi-Fi
wifi_state=$(nmcli -t -f WIFI general 2>/dev/null || true)
if [[ -z "$wifi_state" ]]; then
    notify_network "NetworkManager indisponivel. Use nmtui."
    open_nmtui
    exit 1
fi

if [[ "$wifi_state" == "enabled" ]]; then
    toggle="󰖪  Desativar Wi-Fi"
else
    toggle="󰖩  Ativar Wi-Fi"
fi

open_nmtui_entry="󰙲  Abrir nmtui"
refresh_entry="  Atualizar lista"

nmcli dev wifi rescan >/dev/null 2>&1 || true
sleep 0.4

network_records=$(build_network_records)

if [[ "${WIFI_MENU_VALIDATE:-0}" == "1" ]]; then
    awk 'BEGIN {count = 0} NF {count++} END {printf "networks=%d\n", count}' <<< "$network_records"
    exit 0
fi

network_menu=$(awk -F '\t' '{print $1 "\t" $4}' <<< "$network_records")
chosen_network=$(printf "%s\n%s\n%s\n%s\n" "$toggle" "$open_nmtui_entry" "$refresh_entry" "$network_menu" |
    run_rofi "Wi-Fi" || true)

# Usuário cancelou
[[ -z "$chosen_network" ]] && exit 0

# Toggle Wi-Fi
if [[ "$chosen_network" == "$toggle" ]]; then
    if [[ "$wifi_state" == "enabled" ]]; then
        nmcli radio wifi off && notify_network "Wi-Fi desativado"
    else
        nmcli radio wifi on && notify_network "Wi-Fi ativado"
    fi
    exit 0
fi

if [[ "$chosen_network" == "$open_nmtui_entry" ]]; then
    open_nmtui
    exit 0
fi

if [[ "$chosen_network" == "$refresh_entry" ]]; then
    exec "$0"
fi

chosen_index="${chosen_network%%$'\t'*}"
record=$(awk -F '\t' -v idx="$chosen_index" '$1 == idx {print; exit}' <<< "$network_records")

if [[ -z "$record" ]]; then
    notify_network "Selecao de Wi-Fi invalida"
    exit 1
fi

ssid=$(awk -F '\t' '{print $2}' <<< "$record")
security=$(awk -F '\t' '{print $3}' <<< "$record")

connect_network "$ssid" "$security"

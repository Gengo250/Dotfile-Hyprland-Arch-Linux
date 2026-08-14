#!/usr/bin/env bash
set -euo pipefail

SELECTED_WALLPAPER="${1:-}"
WALLPAPER_DIR="$HOME/wallpapers"

if [[ -z "$SELECTED_WALLPAPER" ]]; then
    echo "Uso: update-color.sh <id-ou-caminho-do-wallpaper>" >&2
    exit 1
fi

WALLPAPER=""
if [[ -f "$SELECTED_WALLPAPER" ]]; then
    WALLPAPER="$(readlink -f -- "$SELECTED_WALLPAPER")"
else
    for extension in jpg jpeg png; do
        candidate="$WALLPAPER_DIR/$SELECTED_WALLPAPER.$extension"
        if [[ -f "$candidate" ]]; then
            WALLPAPER="$candidate"
            break
        fi
    done
fi

if [[ -z "$WALLPAPER" ]]; then
    echo "Error: wallpaper not found: $SELECTED_WALLPAPER (.jpg/.jpeg/.png)" >&2
    exit 1
fi

# Pywal atualiza as cores e gera o tema Rofi com o wallpaper selecionado.
wal -i "$WALLPAPER" || { echo "Error: pywal failed" >&2; exit 1; }

# Reload CAVA colors when Cava is running. Its absence must not abort the
# wallpaper pipeline before Eww and Hyprpaper are refreshed.
pkill -USR2 -x cava 2>/dev/null || true

# O Pywal altera o SCSS, portanto um reload basta quando o daemon esta
# saudavel. Reiniciar o Eww inteiro a cada wallpaper criava uma corrida com o
# autostart/keybind e podia deixar duas barras e paineis orfaos. O restart
# completo fica somente como recuperacao quando o IPC nao responde.
if ! timeout 5 eww reload </dev/null >/dev/null 2>&1; then
    "$HOME/scripts/launch.sh"
fi

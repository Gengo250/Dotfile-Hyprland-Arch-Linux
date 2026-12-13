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

# O Pywal 3.3.0 identifica o cache pelo caminho da imagem, nao pelo conteudo.
# Se uma imagem for substituida ou renumerada para um caminho ja conhecido, o
# esquema antigo seria reutilizado indefinidamente. Mantemos um fingerprint
# fora do repo e invalidamos somente o cache da imagem cujo conteudo mudou.
WAL_CACHE_DIR="${PYWAL_CACHE_DIR:-$HOME/.cache/wal}"
FINGERPRINT_DIR="${XDG_STATE_HOME:-$HOME/.local/state}/pywal-source-fingerprints"
mkdir -p "$FINGERPRINT_DIR"

WALLPAPER_FINGERPRINT="$(sha256sum -- "$WALLPAPER" | awk '{print $1}')"
WALLPAPER_KEY="$(printf '%s' "$WALLPAPER" | sha256sum | awk '{print $1}')"
FINGERPRINT_FILE="$FINGERPRINT_DIR/$WALLPAPER_KEY.sha256"
CACHED_FINGERPRINT=""
if [[ -r "$FINGERPRINT_FILE" ]]; then
    read -r CACHED_FINGERPRINT < "$FINGERPRINT_FILE" || true
fi

if [[ "$CACHED_FINGERPRINT" != "$WALLPAPER_FINGERPRINT" ]]; then
    SCHEME_FILE="$(python3 -c 'import os, sys; from pywal.colors import cache_fname; print(os.path.join(*cache_fname(sys.argv[1], None, False, sys.argv[2], None)))' "$WALLPAPER" "$WAL_CACHE_DIR")"
    rm -f -- "$SCHEME_FILE"
fi

# Pywal atualiza as cores e gera o tema Rofi com o wallpaper selecionado.
wal -i "$WALLPAPER" || { echo "Error: pywal failed" >&2; exit 1; }

FINGERPRINT_TEMP="$FINGERPRINT_FILE.tmp.$$"
printf '%s\n' "$WALLPAPER_FINGERPRINT" > "$FINGERPRINT_TEMP"
mv -f -- "$FINGERPRINT_TEMP" "$FINGERPRINT_FILE"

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

#!/usr/bin/env bash
set -euo pipefail

umask 077

WALLPAPER_DIR="$HOME/wallpapers"
ROFI_CFG="$HOME/.config/rofi/config-wallpaper.rasi"
CHANGE_WALLPAPER="$HOME/zenities/.config/eww/scripts/change-wallpaper.sh"
PAPER_CONF="$HOME/.config/hypr/hyprpaper.conf"
CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/rofi-wallpaper-picker"
PORTRAIT_DIR="$CACHE_ROOT/portraits"
RUNTIME_ROOT="${XDG_RUNTIME_DIR:-$CACHE_ROOT/runtime}/rofi-wallpaper-picker"
LOCK_FILE="$CACHE_ROOT/assets.lock"
BACKGROUND_STYLE_VERSION="cinematic-v2-soft-blur"

MODE="interactive"
case "${1:-}" in
    --validate)
        MODE="validate"
        ;;
    --prepare-assets)
        MODE="prepare"
        ;;
    --preview-only)
        MODE="preview"
        ;;
    "")
        ;;
    *)
        printf 'Uso: %s [--validate|--prepare-assets|--preview-only]\n' "$0" >&2
        exit 2
        ;;
esac

require_command() {
    command -v "$1" >/dev/null 2>&1 || {
        printf 'Seletor de wallpapers: dependencia ausente: %s\n' "$1" >&2
        exit 1
    }
}

require_file() {
    [[ -f "$1" ]] || {
        printf 'Seletor de wallpapers: arquivo ausente: %s\n' "$1" >&2
        exit 1
    }
}

for command_name in find flock hyprctl jq magick mktemp readlink rofi sort stat; do
    require_command "$command_name"
done
require_file "$ROFI_CFG"
require_file "$CHANGE_WALLPAPER"

WALLPAPER_DIR="$(readlink -f "$WALLPAPER_DIR")"

mapfile -d '' -t WALLPAPERS < <(
    find "$WALLPAPER_DIR" \
        -regextype posix-extended \
        -maxdepth 1 \
        -type f \
        -regex '.*/[0-9]+\.(jpg|jpeg|png)' \
        -print0 \
        | sort -zV
)

if (( ${#WALLPAPERS[@]} == 0 )); then
    printf 'Seletor de wallpapers: nenhuma imagem valida em %s\n' "$WALLPAPER_DIR" >&2
    exit 1
fi

CURRENT_ID=""
CURRENT_PATH=""
if [[ -r "$PAPER_CONF" ]]; then
    CURRENT_PATH="$(awk -F '=' '/^[[:space:]]*path[[:space:]]*=/{sub(/^[[:space:]]+/, "", $2); print $2; exit}' "$PAPER_CONF")"
    current_file="${CURRENT_PATH##*/}"
    CURRENT_ID="${current_file%.*}"
fi

SELECTED_ROW=0
MISSING_PREVIEWS=0
for index in "${!WALLPAPERS[@]}"; do
    wallpaper="${WALLPAPERS[$index]}"
    wallpaper_file="${wallpaper##*/}"
    wallpaper_id="${wallpaper_file%.*}"
    preview="$WALLPAPER_DIR/preview-$wallpaper_id.jpg"

    [[ "$wallpaper_id" == "$CURRENT_ID" ]] && SELECTED_ROW="$index"
    [[ -f "$preview" ]] || (( MISSING_PREVIEWS += 1 ))
done

mkdir -p "$CACHE_ROOT" "$PORTRAIT_DIR"
chmod 700 "$CACHE_ROOT" "$PORTRAIT_DIR"

count_cached_portraits() {
    find "$PORTRAIT_DIR" -maxdepth 1 -type f -name 'portrait-*.jpg' -printf '.' | wc -c
}

if [[ "$MODE" == "validate" ]]; then
    printf 'wallpapers=%d\n' "${#WALLPAPERS[@]}"
    printf 'previews_ausentes=%d\n' "$MISSING_PREVIEWS"
    printf 'wallpaper_atual=%s\n' "${CURRENT_ID:-desconhecido}"
    printf 'linha_inicial=%d\n' "$SELECTED_ROW"
    printf 'retratos_em_cache=%d\n' "$(count_cached_portraits)"
    printf 'cache=%s\n' "$CACHE_ROOT"
    exit "$(( MISSING_PREVIEWS > 0 ))"
fi

mkdir -p "$RUNTIME_ROOT"
chmod 700 "$RUNTIME_ROOT"

prepare_portrait() {
    local wallpaper="$1"
    local wallpaper_file wallpaper_id portrait temporary

    wallpaper_file="${wallpaper##*/}"
    wallpaper_id="${wallpaper_file%.*}"
    portrait="$PORTRAIT_DIR/portrait-$wallpaper_id.jpg"

    if [[ -f "$portrait" && ! "$wallpaper" -nt "$portrait" ]]; then
        return 0
    fi

    temporary="$(mktemp --tmpdir="$PORTRAIT_DIR" ".portrait-$wallpaper_id.XXXXXX.jpg")"
    if magick -define jpeg:size=800x800 "$wallpaper" \
        -auto-orient \
        -thumbnail '360x720^' \
        -gravity center \
        -extent 360x720 \
        -strip \
        -quality 88 \
        "$temporary"; then
        chmod 600 "$temporary"
        mv -f -- "$temporary" "$portrait"
        return 0
    fi

    rm -f -- "$temporary"
    return 1
}

detect_focused_monitor() {
    local monitor_json monitor_line

    monitor_json="$(timeout 2s hyprctl monitors -j 2>/dev/null || true)"
    monitor_line="$(jq -r 'if type == "array" and length > 0 then (([.[] | select(.focused == true)][0] // .[0]) | "\(.name) \(.width) \(.height)") else empty end' <<<"$monitor_json" 2>/dev/null || true)"

    if [[ "$monitor_line" =~ ^([^[:space:]]+)[[:space:]]+([0-9]+)[[:space:]]+([0-9]+)$ ]]; then
        MONITOR_NAME="${BASH_REMATCH[1]}"
        MONITOR_WIDTH="${BASH_REMATCH[2]}"
        MONITOR_HEIGHT="${BASH_REMATCH[3]}"
    else
        MONITOR_NAME="focused"
        MONITOR_WIDTH=1920
        MONITOR_HEIGHT=1080
    fi
}

prepare_background() {
    local source="$CURRENT_PATH"
    local render_width render_height background metadata source_signature cache_signature
    local temporary temporary_metadata

    [[ -f "$source" ]] || source="${WALLPAPERS[0]}"

    render_width="$MONITOR_WIDTH"
    render_height="$MONITOR_HEIGHT"
    if (( render_width > 1920 )); then
        render_height=$(( render_height * 1920 / render_width ))
        render_width=1920
    fi

    background="$RUNTIME_ROOT/background-${MONITOR_WIDTH}x${MONITOR_HEIGHT}.jpg"
    metadata="$background.meta"
    source_signature="$(readlink -f "$source")|$(stat -c '%Y:%s' "$source")|${MONITOR_WIDTH}x${MONITOR_HEIGHT}|$BACKGROUND_STYLE_VERSION"
    cache_signature=""
    [[ -r "$metadata" ]] && cache_signature="$(<"$metadata")"

    if [[ -f "$background" && "$source_signature" == "$cache_signature" ]]; then
        printf '%s\n' "$background"
        return 0
    fi

    temporary="$(mktemp --tmpdir="$RUNTIME_ROOT" ".background.XXXXXX.jpg")"
    temporary_metadata="$(mktemp --tmpdir="$RUNTIME_ROOT" ".background-meta.XXXXXX")"

    if magick -define jpeg:size=1920x1920 "$source" \
        -auto-orient \
        -resize "${render_width}x${render_height}^" \
        -gravity center \
        -extent "${render_width}x${render_height}" \
        -virtual-pixel edge \
        -blur 0x16 \
        -modulate 68,105,100 \
        -strip \
        -quality 86 \
        "$temporary"; then
        printf '%s' "$source_signature" > "$temporary_metadata"
        chmod 600 "$temporary" "$temporary_metadata"
        mv -f -- "$temporary" "$background"
        mv -f -- "$temporary_metadata" "$metadata"
        printf '%s\n' "$background"
        return 0
    fi

    rm -f -- "$temporary" "$temporary_metadata"
    printf '%s\n' "$source"
}

detect_focused_monitor

exec 9>"$LOCK_FILE"
if ! flock -w 30 9; then
    printf 'Seletor de wallpapers: cache ocupado por outra abertura.\n' >&2
    exit 1
fi

PORTRAIT_FAILURES=0
for wallpaper in "${WALLPAPERS[@]}"; do
    prepare_portrait "$wallpaper" || (( PORTRAIT_FAILURES += 1 ))
done
BACKGROUND_PATH="$(prepare_background)"

flock -u 9
exec 9>&-

if [[ "$MODE" == "prepare" ]]; then
    printf 'retratos=%d\n' "$(count_cached_portraits)"
    printf 'falhas_retratos=%d\n' "$PORTRAIT_FAILURES"
    printf 'fundo=%s\n' "$BACKGROUND_PATH"
    printf 'monitor=%s\n' "$MONITOR_NAME"
    printf 'resolucao=%sx%s\n' "$MONITOR_WIDTH" "$MONITOR_HEIGHT"
    exit "$(( PORTRAIT_FAILURES > 0 ))"
fi

VISIBLE_COLUMNS=5
WALLPAPER_SELECTOR_WIDE=false
if (( MONITOR_WIDTH > 2200 )); then
    VISIBLE_COLUMNS=7
    WALLPAPER_SELECTOR_WIDE=true
fi
export WALLPAPER_SELECTOR_WIDE
CENTER_ROW=$(( VISIBLE_COLUMNS / 2 ))
TOTAL_WALLPAPERS="${#WALLPAPERS[@]}"
START_ROW=$(( (SELECTED_ROW - CENTER_ROW + TOTAL_WALLPAPERS) % TOTAL_WALLPAPERS ))

ORDERED_WALLPAPERS=()
for (( offset = 0; offset < TOTAL_WALLPAPERS; offset += 1 )); do
    ordered_index=$(( (START_ROW + offset) % TOTAL_WALLPAPERS ))
    ORDERED_WALLPAPERS+=("${WALLPAPERS[$ordered_index]}")
done

emit_entries() {
    local wallpaper wallpaper_file wallpaper_id portrait preview

    for wallpaper in "${ORDERED_WALLPAPERS[@]}"; do
        wallpaper_file="${wallpaper##*/}"
        wallpaper_id="${wallpaper_file%.*}"
        portrait="$PORTRAIT_DIR/portrait-$wallpaper_id.jpg"
        preview="$WALLPAPER_DIR/preview-$wallpaper_id.jpg"

        [[ -f "$portrait" ]] || portrait="$preview"
        [[ -f "$portrait" ]] || portrait="$wallpaper"
        printf '%s\0icon\x1f%s\x1fmeta\x1f%s\n' "$wallpaper_id" "$portrait" "$wallpaper_id"
    done
}

THEME_OVERRIDE="window { background-image: url(\"$BACKGROUND_PATH\", both); }"

SELECTED_ID="$(
    emit_entries | rofi \
        -dmenu \
        -replace \
        -no-custom \
        -show-icons \
        -monitor -1 \
        -selected-row "$CENTER_ROW" \
        -config "$ROFI_CFG" \
        -theme-str "$THEME_OVERRIDE" \
        || true
)"

[[ -z "$SELECTED_ID" ]] && exit 0
[[ "$MODE" == "preview" ]] && exit 0

"$CHANGE_WALLPAPER" "$SELECTED_ID"

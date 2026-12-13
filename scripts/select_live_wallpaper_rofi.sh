#!/usr/bin/env bash
set -euo pipefail

umask 077

LIVE_DIR="$HOME/wallpapers/live"
WALLPAPERCTL="${WALLPAPERCTL_BIN:-$HOME/.local/bin/wallpaperctl}"
ROFI_CFG="$HOME/.config/rofi/config-wallpaper.rasi"
PAPER_CONF="$HOME/.config/hypr/hyprpaper.conf"
CACHE_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/live-wallpaper-picker"
PORTRAIT_DIR="$CACHE_ROOT/portraits"
SOURCE_CACHE_DIR="$CACHE_ROOT/sources"
RUNTIME_ROOT="${XDG_RUNTIME_DIR:-$CACHE_ROOT/runtime}/live-wallpaper-picker"
INVENTORY_FILE="$CACHE_ROOT/inventory.tsv"
LOCK_FILE="$CACHE_ROOT/assets.lock"
BACKGROUND_STYLE_VERSION="cinematic-live-v1-soft-blur"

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
        printf 'Seletor de live wallpapers: dependencia ausente: %s\n' "$1" >&2
        exit 1
    }
}

require_file() {
    [[ -f "$1" ]] || {
        printf 'Seletor de live wallpapers: arquivo ausente: %s\n' "$1" >&2
        exit 1
    }
}

for command_name in find flock hyprctl jq magick mktemp readlink rofi sha256sum sort stat timeout; do
    require_command "$command_name"
done
require_file "$WALLPAPERCTL"
require_file "$ROFI_CFG"

mkdir -p "$LIVE_DIR" "$CACHE_ROOT" "$PORTRAIT_DIR" "$SOURCE_CACHE_DIR" "$RUNTIME_ROOT"
chmod 700 "$CACHE_ROOT" "$PORTRAIT_DIR" "$SOURCE_CACHE_DIR" "$RUNTIME_ROOT"

LIVE_ROOT="$(readlink -f "$LIVE_DIR")"
mapfile -d '' -t CANDIDATES < <(
    find "$LIVE_ROOT" \
        -regextype posix-extended \
        -maxdepth 1 \
        -type f \
        -iregex '.*/[^/]+\.(mp4|webm|mkv|mov|m4v)' \
        -print0 \
        | sort -zV
)

if (( ${#CANDIDATES[@]} == 0 )); then
    printf 'Seletor de live wallpapers: nenhum video encontrado em %s\n' "$LIVE_ROOT" >&2
    exit 1
fi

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

prepare_media_assets() {
    local video="$1"
    local source_key metadata source_signature cached_signature cached_poster
    local prepare_json poster temporary_metadata portrait temporary_portrait

    source_key="$(printf '%s' "$video" | sha256sum | awk '{print $1}')"
    metadata="$SOURCE_CACHE_DIR/$source_key.meta"
    source_signature="$(stat -c '%Y:%Z:%s' "$video")|$(stat -Lc '%Y:%Z:%s' "$WALLPAPERCTL")"
    cached_signature=""
    cached_poster=""

    if [[ -r "$metadata" ]]; then
        cached_signature="$(sed -n '1p' "$metadata")"
        cached_poster="$(sed -n '2p' "$metadata")"
    fi

    if [[ "$source_signature" == "$cached_signature" && -f "$cached_poster" ]]; then
        poster="$cached_poster"
    else
        if ! prepare_json="$("$WALLPAPERCTL" prepare --original -- "$video")"; then
            return 1
        fi
        poster="$(jq -r '.poster // empty' <<<"$prepare_json")"
        [[ -f "$poster" ]] || return 1

        temporary_metadata="$(mktemp --tmpdir="$SOURCE_CACHE_DIR" ".${source_key}.XXXXXX.meta")"
        printf '%s\n%s\n' "$source_signature" "$poster" > "$temporary_metadata"
        chmod 600 "$temporary_metadata"
        mv -f -- "$temporary_metadata" "$metadata"
    fi

    portrait="$PORTRAIT_DIR/portrait-${source_key}.jpg"
    if [[ ! -f "$portrait" || "$poster" -nt "$portrait" ]]; then
        temporary_portrait="$(mktemp --tmpdir="$PORTRAIT_DIR" ".portrait-${source_key}.XXXXXX.jpg")"
        if magick -define jpeg:size=800x800 "$poster" \
            -auto-orient \
            -thumbnail '360x720^' \
            -gravity center \
            -extent 360x720 \
            -strip \
            -quality 88 \
            "$temporary_portrait"; then
            chmod 600 "$temporary_portrait"
            mv -f -- "$temporary_portrait" "$portrait"
        else
            rm -f -- "$temporary_portrait"
            return 1
        fi
    fi

    PREPARED_POSTER="$poster"
    PREPARED_PORTRAIT="$portrait"
}

detect_focused_monitor

exec 9>"$LOCK_FILE"
if ! flock -w 30 9; then
    printf 'Seletor de live wallpapers: cache ocupado por outra abertura.\n' >&2
    exit 1
fi

VIDEOS=()
POSTERS=()
PORTRAITS=()
INVALID_VIDEOS=0
inventory_temporary="$(mktemp --tmpdir="$CACHE_ROOT" '.inventory.XXXXXX.tsv')"

for candidate in "${CANDIDATES[@]}"; do
    if [[ "$candidate" == *$'\t'* || "$candidate" == *$'\n'* ]]; then
        printf 'Seletor de live wallpapers: nome ignorado por conter TAB/quebra de linha: %q\n' "$candidate" >&2
        (( INVALID_VIDEOS += 1 ))
        continue
    fi

    candidate="$(readlink -f -- "$candidate")"
    case "$candidate" in
        "$LIVE_ROOT"/*) ;;
        *)
            printf 'Seletor de live wallpapers: caminho fora do acervo ignorado: %s\n' "$candidate" >&2
            (( INVALID_VIDEOS += 1 ))
            continue
            ;;
    esac

    if ! prepare_media_assets "$candidate"; then
        printf 'Seletor de live wallpapers: video invalido ou poster indisponivel: %s\n' "${candidate##*/}" >&2
        (( INVALID_VIDEOS += 1 ))
        continue
    fi

    ui_id=$(( ${#VIDEOS[@]} + 1 ))
    VIDEOS+=("$candidate")
    POSTERS+=("$PREPARED_POSTER")
    PORTRAITS+=("$PREPARED_PORTRAIT")
    printf '%d\t%s\t%s\t%s\t%s\n' \
        "$ui_id" "$PREPARED_PORTRAIT" "$PREPARED_POSTER" "$candidate" "${candidate##*/}" \
        >> "$inventory_temporary"
done

if (( ${#VIDEOS[@]} == 0 )); then
    rm -f -- "$inventory_temporary"
    printf 'Seletor de live wallpapers: nenhum video valido em %s\n' "$LIVE_ROOT" >&2
    exit 1
fi

chmod 600 "$inventory_temporary"
mv -f -- "$inventory_temporary" "$INVENTORY_FILE"

CURRENT_ID=""
CURRENT_POSTER=""
status_json="$("$WALLPAPERCTL" status 2>/dev/null || true)"
current_source="$(jq -r 'if .mode == "live" and .runtime_health.healthy == true then (.source // "") else "" end' <<<"$status_json" 2>/dev/null || true)"
if [[ -n "$current_source" && -f "$current_source" ]]; then
    current_source="$(readlink -f -- "$current_source")"
    for index in "${!VIDEOS[@]}"; do
        if [[ "${VIDEOS[$index]}" == "$current_source" ]]; then
            CURRENT_ID=$(( index + 1 ))
            CURRENT_POSTER="${POSTERS[$index]}"
            break
        fi
    done
fi

prepare_background() {
    local source="$CURRENT_POSTER"
    local render_width render_height background metadata source_signature cache_signature
    local temporary temporary_metadata static_source

    if [[ ! -f "$source" && -r "$PAPER_CONF" ]]; then
        static_source="$(awk -F= '/^[[:space:]]*path[[:space:]]*=/{sub(/^[[:space:]]+/, "", $2); print $2; exit}' "$PAPER_CONF")"
        [[ -f "$static_source" ]] && source="$static_source"
    fi
    [[ -f "$source" ]] || source="${POSTERS[0]}"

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

    temporary="$(mktemp --tmpdir="$RUNTIME_ROOT" '.background.XXXXXX.jpg')"
    temporary_metadata="$(mktemp --tmpdir="$RUNTIME_ROOT" '.background-meta.XXXXXX')"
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

BACKGROUND_PATH="$(prepare_background)"
flock -u 9
exec 9>&-

if [[ "$MODE" == "validate" ]]; then
    printf 'videos=%d\n' "${#VIDEOS[@]}"
    printf 'videos_invalidos=%d\n' "$INVALID_VIDEOS"
    printf 'live_atual=%s\n' "${CURRENT_ID:-nenhum-saudavel}"
    printf 'inventario=%s\n' "$INVENTORY_FILE"
    printf 'cache=%s\n' "$CACHE_ROOT"
    exit "$(( INVALID_VIDEOS > 0 ))"
fi

if [[ "$MODE" == "prepare" ]]; then
    printf 'videos=%d\n' "${#VIDEOS[@]}"
    printf 'videos_invalidos=%d\n' "$INVALID_VIDEOS"
    printf 'fundo=%s\n' "$BACKGROUND_PATH"
    printf 'monitor=%s\n' "$MONITOR_NAME"
    printf 'resolucao=%sx%s\n' "$MONITOR_WIDTH" "$MONITOR_HEIGHT"
    printf 'atual=%s\n' "$CURRENT_ID"
    printf 'inventario=%s\n' "$INVENTORY_FILE"
    exit 0
fi

VISIBLE_COLUMNS=5
WALLPAPER_SELECTOR_WIDE=false
if (( MONITOR_WIDTH > 2200 )); then
    VISIBLE_COLUMNS=7
    WALLPAPER_SELECTOR_WIDE=true
fi
export WALLPAPER_SELECTOR_WIDE

selected_index=0
[[ -n "$CURRENT_ID" ]] && selected_index=$(( CURRENT_ID - 1 ))
CENTER_ROW=$(( VISIBLE_COLUMNS / 2 ))
TOTAL_VIDEOS="${#VIDEOS[@]}"
START_ROW=$(( (selected_index - CENTER_ROW + TOTAL_VIDEOS) % TOTAL_VIDEOS ))

ORDERED_INDICES=()
for (( offset = 0; offset < TOTAL_VIDEOS; offset += 1 )); do
    ORDERED_INDICES+=("$(( (START_ROW + offset) % TOTAL_VIDEOS ))")
done

emit_entries() {
    local index ui_id
    for index in "${ORDERED_INDICES[@]}"; do
        ui_id=$(( index + 1 ))
        printf '%s\0icon\x1f%s\x1fmeta\x1f%s\n' "$ui_id" "${PORTRAITS[$index]}" "${VIDEOS[$index]##*/}"
    done
}

LIVE_COLUMNS="$TOTAL_VIDEOS"
(( LIVE_COLUMNS > VISIBLE_COLUMNS )) && LIVE_COLUMNS="$VISIBLE_COLUMNS"
LIVE_SPACING=18
[[ "$WALLPAPER_SELECTOR_WIDE" == "true" ]] && LIVE_SPACING=24
THEME_OVERRIDE="window { background-image: url(\"$BACKGROUND_PATH\", both); } listview { columns: $LIVE_COLUMNS; spacing: ${LIVE_SPACING}px; }"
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
[[ "$SELECTED_ID" =~ ^[0-9]+$ ]] || exit 1
(( SELECTED_ID >= 1 && SELECTED_ID <= TOTAL_VIDEOS )) || exit 1

SELECTED_VIDEO="${VIDEOS[$(( SELECTED_ID - 1 ))]}"
case "$SELECTED_VIDEO" in
    "$LIVE_ROOT"/*) ;;
    *) exit 1 ;;
esac

"$WALLPAPERCTL" live -- "$SELECTED_VIDEO"

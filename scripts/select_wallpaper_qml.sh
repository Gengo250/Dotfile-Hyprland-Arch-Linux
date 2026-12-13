#!/usr/bin/env bash
set -euo pipefail

umask 077

QML_SOURCE="$HOME/zenities/.config/wallpaper-selector/WallpaperSelector.qml"
QMLSCENE="${WALLPAPER_SELECTOR_QMLSCENE:-/usr/lib/qt6/bin/qmlscene}"
QMLLINT="/usr/lib/qt6/bin/qmllint"
ROFI_BACKEND="$HOME/scripts/select_wallpaper_rofi.sh"
CHANGE_WALLPAPER="$HOME/zenities/.config/eww/scripts/change-wallpaper.sh"
WALLPAPER_DIR="$HOME/wallpapers"
PAPER_CONF="$HOME/.config/hypr/hyprpaper.conf"
PORTRAIT_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/rofi-wallpaper-picker/portraits"
RUNTIME_ROOT="${XDG_RUNTIME_DIR:-${XDG_CACHE_HOME:-$HOME/.cache}/runtime}/wallpaper-selector"
LOCK_FILE="$RUNTIME_ROOT/frontend-v2.lock"
FRONTEND_DIR="$RUNTIME_ROOT/frontend-v3"

MODE="interactive"
case "${1:-}" in
    --validate)
        MODE="validate"
        ;;
    --prepare-assets)
        exec "$ROFI_BACKEND" --prepare-assets
        ;;
    --preview-only)
        MODE="preview"
        ;;
    --demo)
        MODE="demo"
        ;;
    --demo-transition)
        MODE="demo-transition"
        ;;
    "")
        ;;
    *)
        printf 'Uso: %s [--validate|--prepare-assets|--preview-only|--demo|--demo-transition]\n' "$0" >&2
        exit 2
        ;;
esac

require_executable() {
    [[ -x "$1" ]] || {
        printf 'Seletor QML: executavel ausente: %s\n' "$1" >&2
        return 1
    }
}

require_file() {
    [[ -f "$1" ]] || {
        printf 'Seletor QML: arquivo ausente: %s\n' "$1" >&2
        return 1
    }
}

if ! require_executable "$QMLSCENE" || ! require_executable "$ROFI_BACKEND" || ! require_file "$QML_SOURCE" || ! require_file "$CHANGE_WALLPAPER"; then
    exit 75
fi

for command_name in awk cmp find flock hyprctl jq mktemp readlink sort stat timeout; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
        printf 'Seletor QML: dependencia ausente: %s\n' "$command_name" >&2
        exit 75
    fi
done

if [[ "$MODE" == "validate" ]]; then
    require_executable "$QMLLINT"
    validation_dir="$(mktemp -d "${TMPDIR:-/tmp}/wallpaper-selector-validate.XXXXXX")"
    validation_qml="$validation_dir/WallpaperSelector.qml"
    validation_js="$validation_dir/Session.js"
    cp -- "$QML_SOURCE" "$validation_qml"
    {
        printf '.pragma library\n'
        printf 'var items = [{"wallpaperId":"1","portraitUrl":"file:///tmp/portrait.jpg","wallpaperUrl":"file:///tmp/wallpaper.jpg"}];\n'
        printf 'var currentIndex = 0;\n'
        printf 'var backgroundUrl = "file:///tmp/background.jpg";\n'
        printf 'var screenName = "eDP-1";\n'
        printf 'var screenWidth = 1920;\n'
        printf 'var screenHeight = 1080;\n'
        printf 'var visibleCount = 11;\n'
        printf 'var compactSpacing = false;\n'
        printf 'var resultUrl = "file:///tmp/wallpaper-selector-result.ini";\n'
        printf 'var applyUrl = "file:///tmp/wallpaper-selector-apply.ini";\n'
        printf 'var applyTimeoutMs = 30000;\n'
        printf 'var demoMode = false;\n'
        printf 'var demoTransition = false;\n'
    } > "$validation_js"
    chmod 700 "$validation_dir"
    chmod 600 "$validation_qml" "$validation_js"
    set +e
    "$QMLLINT" -I /usr/lib/qt6/qml "$validation_qml"
    lint_status=$?
    set -e
    rm -f -- "$validation_qml" "$validation_js"
    rmdir -- "$validation_dir"
    (( lint_status == 0 )) || exit "$lint_status"
    "$ROFI_BACKEND" --validate
    printf 'frontend=qmlscene6\n'
    printf 'qml=%s\n' "$QML_SOURCE"
    printf 'fallback=%s\n' "$ROFI_BACKEND"
    exit 0
fi

mkdir -p "$RUNTIME_ROOT"
chmod 700 "$RUNTIME_ROOT"

exec 8>"$LOCK_FILE"
if ! flock -n 8; then
    exit 0
fi

mkdir -p "$FRONTEND_DIR"
chmod 700 "$FRONTEND_DIR"

SESSION_DIR="$(mktemp -d --tmpdir="$RUNTIME_ROOT" 'session.XXXXXX')"
chmod 700 "$SESSION_DIR"
SESSION_QML="$FRONTEND_DIR/WallpaperSelector.qml"
SESSION_JS="$FRONTEND_DIR/Session.js"
SESSION_JS_TEMP="$FRONTEND_DIR/Session.js.tmp"
RESULT_FILE="$SESSION_DIR/result.ini"
APPLY_FILE="$SESSION_DIR/apply.ini"
APPLY_LOG="$SESSION_DIR/apply.log"
LOG_FILE="$SESSION_DIR/qmlscene.log"
INVENTORY_FILE="$SESSION_DIR/inventory.tsv"
QML_PID=""
APPLY_PID=""
APPLY_STARTED=0
APPLY_EXIT_STATUS=0
VISUAL_READY=0
VISUAL_WALLPAPER_PATH=""
EXPECTED_MONITORS=1

read_ini_value() {
    local file="$1"
    local key="$2"
    [[ -r "$file" ]] || return 0
    awk -F= -v wanted="$key" '$1 == wanted {gsub(/[[:space:]\r]/, "", $2); print $2; exit}' "$file"
}

write_apply_state() {
    local state="$1"
    local wallpaper_id="${2:-}"
    local exit_code="${3:-0}"
    local apply_temp="$APPLY_FILE.tmp"

    {
        printf '[General]\n'
        printf 'exitCode=%s\n' "$exit_code"
        printf 'id=%s\n' "$wallpaper_id"
        printf 'protocolVersion=1\n'
        printf 'status=%s\n' "$state"
    } > "$apply_temp"
    chmod 600 "$apply_temp"
    mv -f -- "$apply_temp" "$APPLY_FILE"
}

valid_selected_id() {
    local selected_id="$1"
    [[ "$selected_id" =~ ^[0-9]+$ ]] &&
        awk -F '\t' -v wanted="$selected_id" '$1 == wanted {found=1} END {exit !found}' "$INVENTORY_FILE"
}

wallpaper_path_for_id() {
    local wallpaper_id="$1"
    awk -F '\t' -v wanted="$wallpaper_id" '
        $1 == wanted {
            path=$3
            sub(/^file:\/\//, "", path)
            print path
            exit
        }
    ' "$INVENTORY_FILE"
}

wait_for_active_wallpaper() {
    local active_output active_matches

    for _attempt in {1..80}; do
        active_output="$(timeout 0.2s hyprctl hyprpaper listactive 2>/dev/null || true)"
        active_matches="$(awk -F ': ' -v wanted="$VISUAL_WALLPAPER_PATH" '$2 == wanted {count++} END {print count + 0}' <<<"$active_output")"
        if (( active_matches >= EXPECTED_MONITORS )); then
            return 0
        fi
        sleep 0.05
    done

    printf 'Seletor QML: Hyprpaper nao confirmou %s no runtime.\n' "$VISUAL_WALLPAPER_PATH"
    return 1
}

active_wallpaper_is_ready() {
    local active_output active_matches
    [[ -n "$VISUAL_WALLPAPER_PATH" ]] || return 1
    active_output="$(timeout 0.2s hyprctl hyprpaper listactive 2>/dev/null || true)"
    active_matches="$(awk -F ': ' -v wanted="$VISUAL_WALLPAPER_PATH" '$2 == wanted {count++} END {print count + 0}' <<<"$active_output")"
    (( active_matches >= EXPECTED_MONITORS ))
}

prepare_visual_target() {
    local wallpaper_id="$1"
    VISUAL_WALLPAPER_PATH="$(wallpaper_path_for_id "$wallpaper_id")"
    [[ -n "$VISUAL_WALLPAPER_PATH" ]] || return 1
    EXPECTED_MONITORS="$(timeout 1s hyprctl monitors -j 2>/dev/null | jq -r 'length' 2>/dev/null || true)"
    [[ "$EXPECTED_MONITORS" =~ ^[1-9][0-9]*$ ]] || EXPECTED_MONITORS=1
}

complete_apply_process() {
    local apply_status

    set +e
    wait "$APPLY_PID"
    apply_status=$?
    set -e

    APPLY_PID=""
    if (( apply_status == 0 && VISUAL_READY == 0 )) && ! wait_for_active_wallpaper >>"$APPLY_LOG" 2>&1; then
        apply_status=70
    fi
    APPLY_EXIT_STATUS="$apply_status"
    if (( apply_status == 0 )); then
        VISUAL_READY=1
        write_apply_state "applied" "$selected_id" 0
    else
        write_apply_state "failed" "$selected_id" "$apply_status"
    fi
}

cleanup() {
    if [[ -n "$QML_PID" ]] && kill -0 "$QML_PID" 2>/dev/null; then
        kill -TERM "$QML_PID" 2>/dev/null || true
        wait "$QML_PID" 2>/dev/null || true
    fi
    if [[ -n "$APPLY_PID" ]] && kill -0 "$APPLY_PID" 2>/dev/null; then
        wait "$APPLY_PID" 2>/dev/null || true
    fi
    if [[ "${WALLPAPER_SELECTOR_DEBUG:-0}" == "1" ]]; then
        printf 'Seletor QML: sessao preservada em %s\n' "$SESSION_DIR" >&2
        return
    fi
    rm -f -- "$SESSION_JS_TEMP" "$RESULT_FILE" "$APPLY_FILE" "$APPLY_FILE.tmp" "$APPLY_LOG" "$LOG_FILE" "$INVENTORY_FILE"
    rmdir -- "$SESSION_DIR" 2>/dev/null || true
}
trap cleanup EXIT INT TERM

if ! cmp -s -- "$QML_SOURCE" "$SESSION_QML"; then
    qml_temp="$FRONTEND_DIR/WallpaperSelector.qml.tmp"
    cp -- "$QML_SOURCE" "$qml_temp"
    chmod 600 "$qml_temp"
    mv -f -- "$qml_temp" "$SESSION_QML"
fi
chmod 600 "$SESSION_QML"

prepare_output="$("$ROFI_BACKEND" --prepare-assets 8>&-)" || exit 75
background_path="$(awk -F= '$1 == "fundo" {print substr($0, index($0, "=") + 1); exit}' <<<"$prepare_output")"
monitor_name="$(awk -F= '$1 == "monitor" {print substr($0, index($0, "=") + 1); exit}' <<<"$prepare_output")"
resolution="$(awk -F= '$1 == "resolucao" {print $2; exit}' <<<"$prepare_output")"

if [[ ! "$resolution" =~ ^([0-9]+)x([0-9]+)$ ]] || [[ ! -f "$background_path" ]]; then
    printf 'Seletor QML: assets incompletos.\n' >&2
    exit 75
fi
monitor_width="${BASH_REMATCH[1]}"
monitor_height="${BASH_REMATCH[2]}"
visible_count=11
(( monitor_width > 2200 )) && visible_count=13

wallpaper_root="$(readlink -f "$WALLPAPER_DIR")"
mapfile -d '' -t wallpapers < <(
    find "$wallpaper_root" \
        -regextype posix-extended \
        -maxdepth 1 \
        -type f \
        -regex '.*/[0-9]+\.(jpg|jpeg|png)' \
        -print0 \
        | sort -zV
)

if (( ${#wallpapers[@]} == 0 )); then
    printf 'Seletor QML: nenhum wallpaper numerico encontrado.\n' >&2
    exit 75
fi

current_id=""
if [[ -r "$PAPER_CONF" ]]; then
    current_path="$(awk -F= '/^[[:space:]]*path[[:space:]]*=/{sub(/^[[:space:]]+/, "", $2); print $2; exit}' "$PAPER_CONF")"
    current_file="${current_path##*/}"
    current_id="${current_file%.*}"
fi

current_index=0
: > "$INVENTORY_FILE"
for index in "${!wallpapers[@]}"; do
    wallpaper="${wallpapers[$index]}"
    filename="${wallpaper##*/}"
    wallpaper_id="${filename%.*}"
    portrait="$PORTRAIT_DIR/portrait-$wallpaper_id.jpg"
    [[ -f "$portrait" ]] || portrait="$wallpaper"
    printf '%s\tfile://%s\tfile://%s\n' "$wallpaper_id" "$portrait" "$wallpaper" >> "$INVENTORY_FILE"
    [[ "$wallpaper_id" == "$current_id" ]] && current_index="$index"
done
chmod 600 "$INVENTORY_FILE"

items_json="$(jq -Rsc 'split("\n") | map(select(length > 0) | split("\t") | {wallpaperId: .[0], portraitUrl: .[1], wallpaperUrl: .[2]})' "$INVENTORY_FILE")"
background_json="$(jq -Rn --arg value "file://$background_path" '$value')"
monitor_json="$(jq -Rn --arg value "$monitor_name" '$value')"
result_json="$(jq -Rn --arg value "file://$RESULT_FILE" '$value')"
apply_json="$(jq -Rn --arg value "file://$APPLY_FILE" '$value')"
demo_value=false
demo_transition_value=false
[[ "$MODE" == "demo" || "$MODE" == "demo-transition" ]] && demo_value=true
[[ "$MODE" == "demo-transition" ]] && demo_transition_value=true

write_apply_state "idle" "" 0

{
    printf '.pragma library\n'
    printf 'var items = %s;\n' "$items_json"
    printf 'var currentIndex = %d;\n' "$current_index"
    printf 'var backgroundUrl = %s;\n' "$background_json"
    printf 'var screenName = %s;\n' "$monitor_json"
    printf 'var screenWidth = %d;\n' "$monitor_width"
    printf 'var screenHeight = %d;\n' "$monitor_height"
    printf 'var visibleCount = %d;\n' "$visible_count"
    printf 'var compactSpacing = false;\n'
    printf 'var resultUrl = %s;\n' "$result_json"
    printf 'var applyUrl = %s;\n' "$apply_json"
    printf 'var applyTimeoutMs = 30000;\n'
    printf 'var demoMode = %s;\n' "$demo_value"
    printf 'var demoTransition = %s;\n' "$demo_transition_value"
} > "$SESSION_JS_TEMP"
chmod 600 "$SESSION_JS_TEMP"
mv -f -- "$SESSION_JS_TEMP" "$SESSION_JS"

set +e
"$QMLSCENE" "$SESSION_QML" 8>&- >"$LOG_FILE" 2>&1 &
QML_PID=$!
MONITOR_RECONCILED=0

if [[ "$monitor_name" =~ ^[A-Za-z0-9_.-]+$ ]]; then
    for _attempt in {1..40}; do
        kill -0 "$QML_PID" 2>/dev/null || break
        clients_json="$(timeout 1s hyprctl clients -j 2>/dev/null || true)"
        window_address="$(jq -r --argjson pid "$QML_PID" '.[]? | select(.pid == $pid) | .address' <<<"$clients_json" 2>/dev/null | head -n 1)"
        if [[ "$window_address" =~ ^0x[0-9a-fA-F]+$ ]]; then
            monitors_json="$(timeout 1s hyprctl monitors -j 2>/dev/null || true)"
            target_monitor_id="$(jq -r --arg name "$monitor_name" '.[]? | select(.name == $name) | .id' <<<"$monitors_json" 2>/dev/null | head -n 1)"
            current_monitor_id="$(jq -r --arg address "$window_address" '.[]? | select(.address == $address) | .monitor' <<<"$clients_json" 2>/dev/null | head -n 1)"

            if [[ -n "$target_monitor_id" && "$current_monitor_id" == "$target_monitor_id" ]]; then
                MONITOR_RECONCILED=1
            elif [[ -n "$target_monitor_id" ]]; then
                timeout 1s hyprctl eval "hl.dispatch(hl.dsp.window.move({ monitor = \"$monitor_name\", window = \"address:$window_address\", follow = true }))" >>"$LOG_FILE" 2>&1 || true
                for _move_attempt in {1..20}; do
                    clients_json="$(timeout 1s hyprctl clients -j 2>/dev/null || true)"
                    current_monitor_id="$(jq -r --arg address "$window_address" '.[]? | select(.address == $address) | .monitor' <<<"$clients_json" 2>/dev/null | head -n 1)"
                    if [[ "$current_monitor_id" == "$target_monitor_id" ]]; then
                        MONITOR_RECONCILED=1
                        break
                    fi
                    sleep 0.05
                done
            fi
            break
        fi
        sleep 0.05
    done
fi

if (( MONITOR_RECONCILED == 0 )); then
    kill -TERM "$QML_PID" 2>/dev/null || true
    wait "$QML_PID" 2>/dev/null || true
    QML_PID=""
    set -e
    printf 'Seletor QML: nao foi possivel reconciliar o monitor %s.\n' "$monitor_name" >&2
    exit 75
fi

selected_id=""
while kill -0 "$QML_PID" 2>/dev/null; do
    if (( APPLY_STARTED == 0 )) && [[ -r "$RESULT_FILE" ]]; then
        live_protocol="$(read_ini_value "$RESULT_FILE" protocolVersion)"
        live_status="$(read_ini_value "$RESULT_FILE" status)"
        live_selected_id="$(read_ini_value "$RESULT_FILE" id)"

        if [[ "$live_protocol" == "1" && "$live_status" == "selected" ]]; then
            selected_id="$live_selected_id"
            APPLY_STARTED=1

            if ! valid_selected_id "$selected_id"; then
                APPLY_EXIT_STATUS=1
                write_apply_state "failed" "$selected_id" 1
            elif [[ "$MODE" == "preview" || "$MODE" == "demo" || "$MODE" == "demo-transition" ]]; then
                APPLY_EXIT_STATUS=0
                write_apply_state "applied" "$selected_id" 0
            else
                if ! prepare_visual_target "$selected_id"; then
                    APPLY_EXIT_STATUS=1
                    write_apply_state "failed" "$selected_id" 1
                else
                    write_apply_state "applying" "$selected_id" 0
                    "$CHANGE_WALLPAPER" "$selected_id" 8>&- >"$APPLY_LOG" 2>&1 &
                    APPLY_PID=$!
                fi
            fi
        fi
    fi

    if [[ -n "$APPLY_PID" ]] && (( VISUAL_READY == 0 )) && active_wallpaper_is_ready; then
        VISUAL_READY=1
        write_apply_state "visible" "$selected_id" 0
    fi

    if [[ -n "$APPLY_PID" ]] && ! kill -0 "$APPLY_PID" 2>/dev/null; then
        complete_apply_process
    fi

    sleep 0.04
done

set +e
wait "$QML_PID"
qml_status=$?
set -e
QML_PID=""

if [[ -n "$APPLY_PID" ]]; then
    complete_apply_process
fi

result_status=""
protocol_version=""
if [[ -r "$RESULT_FILE" ]]; then
    protocol_version="$(awk -F= '$1 == "protocolVersion" {gsub(/[[:space:]\r]/, "", $2); print $2; exit}' "$RESULT_FILE")"
    result_status="$(awk -F= '$1 == "status" {gsub(/[[:space:]\r]/, "", $2); print $2; exit}' "$RESULT_FILE")"
    selected_id="$(awk -F= '$1 == "id" {gsub(/[[:space:]\r]/, "", $2); print $2; exit}' "$RESULT_FILE")"
fi

if [[ "$protocol_version" != "1" ]]; then
    printf 'Seletor QML: frontend falhou antes de iniciar (codigo %d).\n' "$qml_status" >&2
    sed -n '1,12p' "$LOG_FILE" >&2
    exit 75
fi

case "$result_status" in
    cancelled|ready)
        exit 0
        ;;
    selected)
        if ! valid_selected_id "$selected_id"; then
            printf 'Seletor QML: ID de retorno invalido.\n' >&2
            exit 1
        fi
        [[ "$MODE" == "preview" || "$MODE" == "demo" || "$MODE" == "demo-transition" ]] && exit 0

        if (( APPLY_STARTED == 0 )); then
            printf 'Seletor QML: aplicacao antecipada indisponivel; usando fallback seguro.\n' >&2
            flock -u 8
            exec 8>&-
            "$CHANGE_WALLPAPER" "$selected_id"
            exit $?
        fi

        if (( APPLY_EXIT_STATUS != 0 )); then
            printf 'Seletor QML: falha ao aplicar wallpaper %s (codigo %d).\n' "$selected_id" "$APPLY_EXIT_STATUS" >&2
            sed -n '1,12p' "$APPLY_LOG" >&2
            exit "$APPLY_EXIT_STATUS"
        fi
        exit 0
        ;;
    *)
        printf 'Seletor QML: estado final desconhecido: %s\n' "$result_status" >&2
        exit 75
        ;;
esac

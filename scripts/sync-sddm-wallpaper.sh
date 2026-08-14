#!/usr/bin/env bash
set -euo pipefail

readonly HYPRPAPER_CONF="/home/gengo/zenities/.config/hypr/hyprpaper.conf"
readonly TARGET_DIR="/var/lib/pixie-sddm"
readonly TARGET_FILE="$TARGET_DIR/current-background.jpg"

log() {
  printf 'sync-sddm-wallpaper: %s\n' "$*"
}

source_file="${1:-}"

if [[ -z "$source_file" ]]; then
  source_file="$(
    awk '
      /^[[:space:]]*path[[:space:]]*=/ {
        sub(/^[[:space:]]*path[[:space:]]*=[[:space:]]*/, "")
        sub(/[[:space:]]*$/, "")
        print
        exit
      }
    ' "$HYPRPAPER_CONF"
  )"
fi

if [[ -z "$source_file" ]]; then
  log "nenhum wallpaper foi encontrado em $HYPRPAPER_CONF"
  exit 1
fi

source_file="$(readlink -f -- "$source_file" 2>/dev/null || true)"
if [[ -z "$source_file" || ! -f "$source_file" ]]; then
  log "arquivo de origem inexistente: ${source_file:-desconhecido}"
  exit 1
fi

if [[ ! -d "$TARGET_DIR" ]]; then
  log "$TARGET_DIR ainda nao foi instalado; sincronizacao ignorada"
  exit 0
fi

mime_type="$(file --brief --mime-type -- "$source_file")"
temp_file="$(mktemp "$TARGET_DIR/.current-background.XXXXXX")"
trap 'rm -f -- "$temp_file"' EXIT

case "$mime_type" in
  image/*)
    cp --reflink=auto -- "$source_file" "$temp_file"
    ;;
  video/*)
    if ! command -v ffmpeg >/dev/null 2>&1; then
      log "ffmpeg e necessario para gerar a imagem do SDDM a partir de video"
      exit 1
    fi
    ffmpeg -nostdin -hide_banner -loglevel error -y \
      -ss 1 -i "$source_file" -frames:v 1 -f image2 -vcodec mjpeg "$temp_file"
    ;;
  *)
    log "tipo de arquivo nao suportado: $mime_type"
    exit 1
    ;;
esac

if [[ "$(file --brief --mime-type -- "$temp_file")" != image/* ]]; then
  log "a copia gerada nao foi reconhecida como imagem"
  exit 1
fi

chmod 0644 "$temp_file"

if [[ -f "$TARGET_FILE" ]] && cmp -s -- "$temp_file" "$TARGET_FILE"; then
  log "wallpaper do SDDM ja esta sincronizado"
  exit 0
fi

mv -f -- "$temp_file" "$TARGET_FILE"
trap - EXIT
log "wallpaper sincronizado a partir de $source_file"

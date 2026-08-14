#!/usr/bin/env bash
set -euo pipefail

WALLPAPER_DIR="$HOME/wallpapers"
PAPER_CONF="$(readlink -f "$HOME/.config/hypr/hyprpaper.conf")"
LOCK_CONF="$(readlink -f "$HOME/.config/hypr/hyprlock.conf" 2>/dev/null || true)"

SEL="${1:-}"
[[ -z "$SEL" ]] && exit 0

# aceita "7003" e encontra 7003.jpg/png
WP=""
for ext in jpg jpeg png; do
  if [[ -f "$WALLPAPER_DIR/$SEL.$ext" ]]; then
    WP="$WALLPAPER_DIR/$SEL.$ext"
    break
  fi
done

if [[ -z "$WP" ]]; then
  echo "Wallpaper não encontrado em $WALLPAPER_DIR: $SEL.(jpg/png)"
  exit 1
fi

# pega monitores atuais
mapfile -t MONS < <(hyprctl monitors | awk '/Monitor/ {print $2}')
if [[ ${#MONS[@]} -eq 0 ]]; then
  MONS=("eDP-1")  # fallback
fi

# escreve hyprpaper.conf no FORMATO NOVO (path / fit_mode)
{
  echo "ipc = on"
  echo "splash = false"
  for m in "${MONS[@]}"; do
    echo
    echo "wallpaper {"
    echo "  monitor = $m"
    echo "  path = $WP"
    echo "  fit_mode = cover"
    echo "}"
  done
} > "$PAPER_CONF"

# mantém lockscreen sincronizada (só a primeira ocorrência de path =)
if [[ -n "${LOCK_CONF:-}" && -f "$LOCK_CONF" ]]; then
  sed -i -E "0,/^[[:space:]]*path[[:space:]]*=/{s|^[[:space:]]*path[[:space:]]*=.*|    path = $WP|}" "$LOCK_CONF" || true
fi

# Mantem o proximo login do Pixie SDDM com o mesmo wallpaper.
"$HOME/scripts/sync-sddm-wallpaper.sh" "$WP"

# seu pipeline de cores (mantive igual, só roda se existir)
if [[ -x "$HOME/zenities/.config/eww/scripts/update-color.sh" ]]; then
  "$HOME/zenities/.config/eww/scripts/update-color.sh" "$SEL"
fi

pkill -x mpvpaper 2>/dev/null || true

# recarrega hyprpaper sem travar o eww
"$HOME/scripts/hyprpaper_reload.sh"

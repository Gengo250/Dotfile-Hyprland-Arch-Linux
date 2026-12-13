#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
UNIT_DIR="$ROOT/systemd"
BIN_DIR="${HOME}/.local/bin"

mkdir -p "$BIN_DIR"
ln -sfn -- "$ROOT/wallpaperctl.py" "$BIN_DIR/wallpaperctl"

systemctl --user link \
  "$UNIT_DIR/wallpaper-live.service" \
  "$UNIT_DIR/wallpaper-static.service" \
  "$UNIT_DIR/wallpaper-fallback.service"
systemctl --user daemon-reload

printf 'Instalacao de teste pronta. Valide com:\n'
printf '  %s doctor\n' "$BIN_DIR/wallpaperctl"

#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")/.." && pwd)"
BUILD_ROOT="${XDG_CACHE_HOME:-$HOME/.cache}/wallpaperctl-build/mpvpaper-1.9"
INSTALL_ROOT="$ROOT/vendor/mpvpaper-1.9"
ARCHIVE="$BUILD_ROOT/mpvpaper-1.9.tar.gz"
SOURCE="$BUILD_ROOT/source"
BUILD="$BUILD_ROOT/build"
VENV="$BUILD_ROOT/venv"
URL="https://github.com/GhostNaN/mpvpaper/archive/refs/tags/1.9.tar.gz"
EXPECTED_SHA256="6de941b54941cfd5d00bac62d10ef47c1338f237dac4c78a7185d0f8d30cd4d1"

mkdir -p "$BUILD_ROOT"
if [[ ! -f "$ARCHIVE" ]]; then
  curl -fL --retry 3 --proto '=https' "$URL" -o "$ARCHIVE"
fi

printf '%s  %s\n' "$EXPECTED_SHA256" "$ARCHIVE" | sha256sum --check --status || {
  printf 'Checksum invalido para %s\n' "$ARCHIVE" >&2
  exit 1
}

rm -rf -- "$SOURCE" "$BUILD"
mkdir -p "$SOURCE"
tar -xzf "$ARCHIVE" --strip-components=1 -C "$SOURCE"

if [[ ! -x "$VENV/bin/meson" ]]; then
  python3 -m venv "$VENV"
  "$VENV/bin/pip" install --disable-pip-version-check 'meson==1.9.1'
fi

"$VENV/bin/meson" setup "$BUILD" "$SOURCE" --prefix="$INSTALL_ROOT" --buildtype=release
"$VENV/bin/meson" compile -C "$BUILD"
"$VENV/bin/meson" install -C "$BUILD"

"$INSTALL_ROOT/bin/mpvpaper" --help | grep -q -- '--auto-mode'
printf 'mpvpaper 1.9 local: %s\n' "$INSTALL_ROOT/bin/mpvpaper"

#!/bin/sh

# Entrada preservada do atalho SUPER+SHIFT+W. O frontend QML fornece a
# transicao real entre cards; o Rofi aprovado permanece como fallback intacto.
if [ "${1:-}" = "--rofi" ]; then
    shift
    exec "$HOME/scripts/select_wallpaper_rofi.sh" "$@"
fi

"$HOME/scripts/select_wallpaper_qml.sh" "$@"
status=$?

if [ "$status" -eq 75 ]; then
    exec "$HOME/scripts/select_wallpaper_rofi.sh" "$@"
fi

exit "$status"

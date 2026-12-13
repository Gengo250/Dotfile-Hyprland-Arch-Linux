#!/bin/sh

# Entrada do atalho SUPER+J. O seletor live reutiliza o mesmo frontend QML do
# seletor estatico e preserva o Rofi como fallback.
if [ "${1:-}" = "--rofi" ]; then
    shift
    exec "$HOME/scripts/select_live_wallpaper_rofi.sh" "$@"
fi

"$HOME/scripts/select_live_wallpaper_qml.sh" "$@"
status=$?

if [ "$status" -eq 75 ]; then
    case "${1:-}" in
        --demo|--demo-transition) exit 75 ;;
    esac
    exec "$HOME/scripts/select_live_wallpaper_rofi.sh" "$@"
fi

exit "$status"

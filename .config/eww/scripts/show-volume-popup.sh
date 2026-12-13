#!/usr/bin/env bash
# Mostra o popup de volume do eww apos as teclas de midia.
#
# Nao empurra mais o valor com "eww update current-volume": current-volume e'
# um deflisten alimentado por listen-volume.sh, que ja segue o servidor de
# audio. Escrever por cima criava dois donos para o mesmo valor.
set -uo pipefail

MAX=130

sink="$(pactl get-default-sink 2>/dev/null)"
[[ -n "$sink" ]] || sink="@DEFAULT_SINK@"

volume="$(pactl get-sink-volume "$sink" 2>/dev/null \
  | awk 'match($0, /[0-9]+%/) { print substr($0, RSTART, RLENGTH - 1); exit }')"

if [[ "$volume" =~ ^[0-9]+$ ]] && (( volume > MAX )); then
  pactl set-sink-volume "$sink" "${MAX}%" 2>/dev/null
fi

eww update volume=true
(sleep 4 && eww update volume=false) &

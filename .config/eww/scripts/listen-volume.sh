#!/usr/bin/env bash
# deflisten do eww: publica o volume REAL do sink padrao.
#
# Le sempre do servidor de audio e reage a eventos do pactl, entao teclas de
# midia, pavucontrol e a barra ficam sempre de acordo.
set -uo pipefail

read_volume() {
  pactl get-sink-volume @DEFAULT_SINK@ 2>/dev/null \
    | awk 'match($0, /[0-9]+%/) { print substr($0, RSTART, RLENGTH - 1); exit }'
}

last=""

emit() {
  local volume
  volume="$(read_volume)"
  [[ "$volume" =~ ^[0-9]+$ ]] || return 0
  [[ "$volume" == "$last" ]] && return 0
  last="$volume"
  printf '%s\n' "$volume"
}

emit

while true; do
  # Substituicao de processo, nao pipe: um pipe rodaria o laco em subshell e
  # a deduplicacao via $last seria perdida a cada evento.
  while IFS= read -r event; do
    case "$event" in
      *"on sink"*|*"on server"*) emit ;;
    esac
  done < <(pactl subscribe 2>/dev/null)
  sleep 1
done

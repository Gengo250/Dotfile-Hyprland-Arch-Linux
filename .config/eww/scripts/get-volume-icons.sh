#!/usr/bin/env bash
# Icone de volume da barra, derivado do estado real do sink.
set -uo pipefail

ICON_MUTED=$''
ICON_HIGH=$''
ICON_LOW=$''

sink="$(pactl get-default-sink 2>/dev/null)"
if [[ -z "$sink" ]]; then
  printf '%s\n' "$ICON_MUTED"
  exit 0
fi

muted="$(pactl get-sink-mute "$sink" 2>/dev/null | awk '{print $2}')"
volume="$(pactl get-sink-volume "$sink" 2>/dev/null \
  | awk 'match($0, /[0-9]+%/) { print substr($0, RSTART, RLENGTH - 1); exit }')"
[[ "$volume" =~ ^[0-9]+$ ]] || volume=0

if [[ "$muted" == "yes" ]]; then
  printf '%s\n' "$ICON_MUTED"
elif (( volume > 50 )); then
  printf '%s\n' "$ICON_HIGH"
elif (( volume > 0 )); then
  printf '%s\n' "$ICON_LOW"
else
  printf '%s\n' "$ICON_MUTED"
fi

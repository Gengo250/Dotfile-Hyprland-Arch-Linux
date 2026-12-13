#!/usr/bin/env bash
# Ajusta o volume do sink padrao (o monitor HDMI, quando conectado).
#
# Fonte unica de verdade: o proprio sink do PipeWire/PulseAudio.
# Nao existe arquivo de estado paralelo -- ele dessincronizava da realidade
# e deixava a barra mostrando um valor que o hardware nunca teve.
set -uo pipefail

MAX=130

raw="${1:-}"
[[ "$raw" =~ ^[0-9]+([.][0-9]+)?$ ]] || exit 2

volume="$(awk -v v="$raw" -v m="$MAX" 'BEGIN {
  v = int(v + 0.5)
  if (v < 0) v = 0
  if (v > m) v = m
  print v
}')"

sink="$(pactl get-default-sink 2>/dev/null)"
[[ -n "$sink" ]] || sink="@DEFAULT_SINK@"

# Mexer no slider e' um comando explicito do usuario: sempre reativa a saida.
# Volume 0 significa silencio, nunca um mute travado que trava o controle.
pactl set-sink-mute "$sink" 0 2>/dev/null
pactl set-sink-volume "$sink" "${volume}%" 2>/dev/null

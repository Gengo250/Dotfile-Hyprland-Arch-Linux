#!/usr/bin/env bash
set -e

pkill -x mpvpaper 2>/dev/null || true
pkill -x hyprpaper 2>/dev/null || true
sleep 0.1

# Faz o compositor assumir o novo processo, evitando que ele seja encerrado
# junto com o escopo temporario do script que solicitou o reload.
if hyprctl eval 'hl.dispatch(hl.dsp.exec_cmd("hyprpaper"))' >/dev/null 2>&1; then
  exit 0
fi

nohup setsid -f hyprpaper >/dev/null 2>&1

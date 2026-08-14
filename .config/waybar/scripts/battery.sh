#!/usr/bin/env bash

BAT="/sys/class/power_supply/BAT1"
AC="/sys/class/power_supply/ACAD"
TIME_SCRIPT="$HOME/.config/waybar/scripts/battery_time.sh"

# se não tiver bateria, sai
[ -d "$BAT" ] || { echo "bat N/A"; exit 0; }

cap=$(cat "$BAT/capacity" 2>/dev/null || echo 0)
status=$(cat "$BAT/status" 2>/dev/null || echo Unknown)

# ícone pela %
if   [ "$cap" -ge 90 ]; then icon=""
elif [ "$cap" -ge 70 ]; then icon=""
elif [ "$cap" -ge 50 ]; then icon=""
elif [ "$cap" -ge 30 ]; then icon=""
else icon=""
fi

# pega tempo do script que você JÁ TEM
if [ -x "$TIME_SCRIPT" ]; then
  time_str=$("$TIME_SCRIPT")
else
  time_str=""
fi

case "$status" in
  "Charging")
    if [ -n "$time_str" ]; then
      echo "$cap%  ($time_str)"
    else
      echo "$cap% "
    fi
    ;;
  "Full")
    echo "$cap% "
    ;;
  *)
    if [ -n "$time_str" ]; then
      echo "$cap% $icon ($time_str)"
    else
      echo "$cap% $icon"
    fi
    ;;
esac

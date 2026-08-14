#!/usr/bin/env bash
# calcula tempo da BAT1 mesmo quando o waybar não sabe

BAT="/sys/class/power_supply/BAT1"
AC="/sys/class/power_supply/ACAD"

[ -d "$BAT" ] || { echo "bat N/A"; exit 0; }

status=$(cat "$BAT/status" 2>/dev/null)

# tenta pegar energia/carga atual e total
if [ -f "$BAT/energy_now" ]; then
  now=$(cat "$BAT/energy_now")
  full=$(cat "$BAT/energy_full")
  power=$(cat "$BAT/power_now" 2>/dev/null)
  unit="energy"   # µWh
elif [ -f "$BAT/charge_now" ]; then
  now=$(cat "$BAT/charge_now")
  full=$(cat "$BAT/charge_full")
  power=$(cat "$BAT/current_now" 2>/dev/null)
  volt=$(cat "$BAT/voltage_now" 2>/dev/null)
  unit="charge"   # µAh
else
  echo "tempo indisp."
  exit 0
fi

# se estiver carregando
if [ "$status" = "Charging" ]; then
  # tempo = (full - now) / power
  if [ -n "$power" ] && [ "$power" -gt 0 ]; then
    # µWh / µW = h
    if [ "$unit" = "energy" ]; then
      sec=$(( (full - now) * 3600 / power ))
    else
      # charge: precisamos de voltagem
      if [ -n "$volt" ] && [ "$volt" -gt 0 ]; then
        # power = current * voltage
        # µAh -> µWh: (full-now)*volt / 1e6 ? vamos só aproximar
        # faz do mesmo jeito que o descarregando
        sec=$(( (full - now) * 3600 / power ))
      else
        echo "⚡ charging"
        exit 0
      fi
    fi
    h=$(( sec / 3600 ))
    m=$(( (sec % 3600) / 60 ))
    printf "⚡ %dh %02dm\n" "$h" "$m"
  else
    echo "⚡ charging"
  fi
  exit 0
fi

# se estiver cheio
if [ "$status" = "Full" ]; then
  echo " full"
  exit 0
fi

# se não estiver carregando, está descarregando
# precisamos de power > 0
if [ -z "$power" ] || [ "$power" -eq 0 ]; then
  # tenta montar potência a partir de corrente e tensão
  if [ -n "$volt" ] && [ "$volt" -gt 0 ]; then
    power=$(( power * volt / 1000000 ))
  else
    echo "tempo indisp."
    exit 0
  fi
fi

# descarregando: tempo = now / power
sec=$(( now * 3600 / power ))
h=$(( sec / 3600 ))
m=$(( (sec % 3600) / 60 ))
printf "%dh %02dm\n" "$h" "$m"

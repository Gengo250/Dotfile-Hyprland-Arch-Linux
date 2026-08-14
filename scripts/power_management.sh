#!/usr/bin/env sh
set -eu

readonly ROFI_CONFIG="$HOME/.config/rofi/config-power.rasi"

print_action() {
  case "$1" in
    0) printf '%s\n' 'hyprlock' ;;
    1) printf '%s\n' 'shutdown now' ;;
    2) printf '%s\n' 'reboot' ;;
    3) printf '%s\n' 'systemctl suspend' ;;
    4) printf '%s\n' 'hyprctl dispatch exit' ;;
    *) return 2 ;;
  esac
}

run_action() {
  case "$1" in
    0) hyprlock ;;
    1) shutdown now ;;
    2) reboot ;;
    3) systemctl suspend ;;
    4) hyprctl dispatch exit ;;
    *) return 2 ;;
  esac
}

validate_menu() {
  missing=0

  for command_name in rofi hyprlock shutdown reboot systemctl hyprctl; do
    if ! command -v "$command_name" >/dev/null 2>&1; then
      printf 'dependencia_ausente=%s\n' "$command_name" >&2
      missing=1
    fi
  done

  if [ ! -r "$ROFI_CONFIG" ]; then
    printf 'config_ausente=%s\n' "$ROFI_CONFIG" >&2
    missing=1
  fi

  [ "$missing" -eq 0 ] || return 1

  printf '%s\n' 'acoes=5'
  for action_index in 0 1 2 3 4; do
    printf '%s=' "$action_index"
    print_action "$action_index"
  done
}

case "${1:-}" in
  --validate)
    validate_menu
    exit 0
    ;;
  --dry-run)
    print_action "${2:-}"
    exit $?
    ;;
esac

# O Rofi devolve o indice da entrada, nao o glifo. Assim a fonte e o desenho
# dos icones podem mudar sem alterar qual acao cada card executa.
if choice="$(
  printf '\n\n\n\n\n' |
    rofi \
      -dmenu \
      -replace \
      -no-custom \
      -format i \
      -monitor -1 \
      -config "$ROFI_CONFIG"
)"; then
  run_action "$choice"
else
  rofi_status=$?
  # Cancelar com Esc e uma saida normal do menu.
  [ "$rofi_status" -eq 1 ] && exit 0
  exit "$rofi_status"
fi

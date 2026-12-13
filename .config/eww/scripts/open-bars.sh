#!/usr/bin/env bash
# Abre uma instancia da bar do eww por monitor conectado.
# Uso:
#   open-bars.sh            -> sincroniza uma vez
#   open-bars.sh --watch    -> sincroniza e continua ouvindo hotplug de monitor
set -uo pipefail

EWW_CONFIG="$HOME/.config/eww"
RUNTIME_DIR="${XDG_RUNTIME_DIR:-/tmp}"
# Clientes nunca criam outro daemon quando o IPC falha temporariamente.
# O daemon nao deve herdar os locks nem os pipes temporarios do chamador.
ew() { timeout 5 eww --no-daemonize -c "$EWW_CONFIG" "$@" 8>&- 9>&- </dev/null; }

ensure_daemon() {
    ew ping >/dev/null 2>&1 && return 0
    # Um processo existente com IPC indisponivel precisa de recuperacao pelo
    # launch.sh; iniciar outro aqui deixaria as janelas antigas na tela.
    if pgrep -u "$(id -u)" -x eww >/dev/null; then
        printf '%s\n' 'Eww: daemon sem resposta; use SUPER+R para recuperar.' >&2
        return 1
    fi
    timeout 5 eww -c "$EWW_CONFIG" daemon 8>&- 9>&- </dev/null >/dev/null 2>&1 || return 1
    # daemon retorna antes de o socket estar pronto; aguardar o IPC real.
    for attempt in {1..5}; do
        ew ping >/dev/null 2>&1 && return 0
    done
    printf '%s\n' 'Eww: daemon nao ficou pronto.' >&2
    return 1
}

if [[ "${1-}" == "--watch" ]]; then
    exec 8>"$RUNTIME_DIR/eww-bars-watch.lock"
    flock -n 8 || exit 0
fi

sync_bars() (
    # Serializa hotplug e recuperacao manual, sem bloquear indefinidamente.
    exec 9>"$RUNTIME_DIR/eww-bars-sync.lock"
    flock -w 3 9 || exit 1
    wanted=()
    monitor_json="$(timeout 3 hyprctl -j monitors)" || exit 1
    names="$(jq -r '.[].name' <<<"$monitor_json")" || exit 1
    [[ -n "$names" ]] || exit 0
    mapfile -t wanted <<<"$names"
    ensure_daemon || exit 1
    active="$(ew active-windows 2>/dev/null)" || exit 1

    # Notificacoes e barras compartilham a mesma inicializacao serializada.
    if ! grep -Fqx 'notifications: notifications' <<<"$active"; then
        ew open notifications >/dev/null 2>&1 || exit 1
    fi

    # fecha a instancia generica "bar" (monitor unico) se existir
    if grep -qx 'bar: bar' <<<"$active"; then
        ew close bar >/dev/null 2>&1 || exit 1
    fi

    # abre uma bar por monitor conectado
    for name in "${wanted[@]}"; do
        grep -Fqx "bar-$name: bar" <<<"$active" && continue
        ew open bar --id "bar-$name" --screen "$name" >/dev/null 2>&1 || exit 1
    done

    # fecha barras de monitores que foram removidos
    while IFS= read -r id; do
        name="${id#bar-}"
        if ! printf '%s\n' "${wanted[@]}" | grep -Fxq "$name"; then
            ew close "$id" >/dev/null 2>&1 || exit 1
        fi
    done < <(sed -n 's/^\(bar-[^:]*\): bar$/\1/p' <<<"$active")
)

sync_bars || exit 1

[ "${1-}" = "--watch" ] || exit 0

sock="${XDG_RUNTIME_DIR}/hypr/${HYPRLAND_INSTANCE_SIGNATURE}/.socket2.sock"
[ -S "$sock" ] || exit 0

socat -U - "UNIX-CONNECT:$sock" | while IFS= read -r line; do
    case "$line" in
        monitoradded*|monitorremoved*|monitoraddedv2*)
            sleep 1          # deixa o Hyprland assentar o layout
            sync_bars || printf '%s\n' 'Eww: falha temporaria ao sincronizar barras; aguardando proximo evento.' >&2
            ;;
    esac
done

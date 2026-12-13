#!/usr/bin/env sh

set -eu

WIDGETS="device-control user-profile resource-monitor notification-history music-window custom-calendar"
TRANSITION_SECONDS="0.46"
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/eww-widgets.lock"
exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

recover_eww() {
  "$HOME/scripts/launch.sh" 9>&-
}

open_widget_set() {
  timeout 3 eww update widgets-visible=false 9>&- </dev/null >/dev/null 2>&1 &&
    timeout 8 eww open-many $WIDGETS 9>&- </dev/null >/dev/null 2>&1 || return 1
  sleep 0.05
  timeout 3 eww update widgets-visible=true 9>&- </dev/null >/dev/null 2>&1
}

if ! timeout 2 eww ping </dev/null >/dev/null 2>&1; then
  recover_eww
fi

if ! active_windows="$(timeout 3 eww active-windows </dev/null 2>/dev/null)"; then
  recover_eww
  active_windows="$(timeout 3 eww active-windows </dev/null 2>/dev/null)"
fi

# If even one panel is open, the expected toggle action is to close the panel
# set.  The old all-open test tried to open everything again after a partial
# failure and could compound a stale/duplicated Eww state.
open_widgets=""
for name in $WIDGETS; do
  if printf '%s\n' "$active_windows" | grep -Eq "(^|: )${name}$"; then
    open_widgets="$open_widgets $name"
  fi
done

if [ -n "$open_widgets" ]; then
  if ! timeout 3 eww update widgets-visible=false 9>&- </dev/null >/dev/null 2>&1; then
    recover_eww
  else
    sleep "$TRANSITION_SECONDS"
    if ! timeout 5 eww close $open_widgets 9>&- </dev/null >/dev/null 2>&1; then
      recover_eww
    fi
  fi
else
  if ! open_widget_set; then
    recover_eww
    open_widget_set
  fi
fi

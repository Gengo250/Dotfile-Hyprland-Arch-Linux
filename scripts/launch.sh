#!/usr/bin/env sh

set -eu

# Reload the Eww bar used by SUPER+R. This is not native Waybar.
# Serialize restarts: wallpaper hooks and keybinds may call this script at the
# same time, and concurrent `eww --restart` calls can leave an orphan daemon.
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/eww-launch.lock"
exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

# Hotplug must not open windows while recovery is stopping the daemon.
exec 8>"${XDG_RUNTIME_DIR:-/tmp}/eww-bars-sync.lock"
flock -w 10 8 || exit 1

# Ask the reachable daemon to stop, then terminate any orphan Eww instance
# that no longer owns the runtime socket.  This also makes SUPER+R a recovery
# path when IPC is stale or duplicate bars are visible.
timeout 3 eww --no-daemonize kill 8>&- 9>&- </dev/null >/dev/null 2>&1 || true
pkill -TERM -u "$(id -u)" -x eww 2>/dev/null || true

attempt=0
while pgrep -u "$(id -u)" -x eww >/dev/null 2>&1 && [ "$attempt" -lt 20 ]; do
  sleep 0.1
  attempt=$((attempt + 1))
done

if pgrep -u "$(id -u)" -x eww >/dev/null 2>&1; then
  pkill -KILL -u "$(id -u)" -x eww 2>/dev/null || true
fi

# open-bars.sh takes the same lock and explicitly starts a single daemon.
flock -u 8
exec 8>&-
# Closing fd 9 prevents the daemonized process from holding the restart lock.
timeout 30 "$HOME/.config/eww/scripts/open-bars.sh" 9>&- </dev/null >/dev/null 2>&1

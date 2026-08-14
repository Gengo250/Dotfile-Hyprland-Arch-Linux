#!/usr/bin/env sh

set -eu

# Reload the Eww bar used by SUPER+R. This is not native Waybar.
# Serialize restarts: wallpaper hooks and keybinds may call this script at the
# same time, and concurrent `eww --restart` calls can leave an orphan daemon.
LOCK_FILE="${XDG_RUNTIME_DIR:-/tmp}/eww-launch.lock"
exec 9>"$LOCK_FILE"
flock -n 9 || exit 0

# Ask the reachable daemon to stop, then terminate any orphan Eww instance
# that no longer owns the runtime socket.  This also makes SUPER+R a recovery
# path when IPC is stale or duplicate bars are visible.
timeout 3 eww kill </dev/null >/dev/null 2>&1 || true
pkill -TERM -x eww 2>/dev/null || true

attempt=0
while pgrep -x eww >/dev/null 2>&1 && [ "$attempt" -lt 20 ]; do
  sleep 0.1
  attempt=$((attempt + 1))
done

if pgrep -x eww >/dev/null 2>&1; then
  pkill -KILL -x eww 2>/dev/null || true
fi

# Closing fd 9 prevents the daemonized process from holding the restart lock.
timeout 8 eww open-many bar notifications 9>&- </dev/null >/dev/null 2>&1

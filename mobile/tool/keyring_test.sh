#!/usr/bin/env bash
set -euo pipefail
export HOME="$(mktemp -d)"
export XDG_RUNTIME_DIR="$HOME/run" XDG_DATA_HOME="$HOME/data" XDG_CONFIG_HOME="$HOME/config" XDG_CACHE_HOME="$HOME/cache"
mkdir -m 700 "$XDG_RUNTIME_DIR"
unset GNOME_KEYRING_CONTROL
export PROBE="$1"
DBUS_SESSION_BUS_ADDRESS="unix:path=$HOME/missing" "$PROBE" unavailable
dbus-run-session -- bash -euo pipefail -c '
  openssl rand -hex 24 | gnome-keyring-daemon --unlock --components=secrets >/dev/null
  for mode in write read clear write lock unavailable; do
    echo "probe $mode"
    "$PROBE" "$mode"
  done
'

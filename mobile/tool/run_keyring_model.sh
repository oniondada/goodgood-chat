#!/usr/bin/env bash
# Run from mobile/ with a populated Flutter cache and test-only credentials.
set -euo pipefail
temp="$(mktemp -d)"
export GG_TEST_HELPER="$temp/helper"
g++ -std=c++14 -Wall -Werror -Ilinux/runner tool/keyring_helper.cpp \
  $(pkg-config --cflags --libs libsecret-1) -o "$GG_TEST_HELPER"
export PUB_CACHE="${PUB_CACHE:-$HOME/.pub-cache}"
export HOME="$temp" XDG_RUNTIME_DIR="$temp/run" XDG_DATA_HOME="$temp/data"
export XDG_CONFIG_HOME="$temp/config" XDG_CACHE_HOME="$temp/cache"
mkdir -m 700 "$XDG_RUNTIME_DIR"
unset GNOME_KEYRING_CONTROL
dbus-run-session -- bash -euo pipefail -c '
  openssl rand -hex 24 | gnome-keyring-daemon --unlock --components=secrets >/dev/null
  flutter test --no-pub --reporter expanded tool/keyring_model_test.dart
'

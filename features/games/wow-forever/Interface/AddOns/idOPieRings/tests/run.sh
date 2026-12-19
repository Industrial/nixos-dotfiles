#!/usr/bin/env bash
# Runs the idOPieRings busted suite (Lua 5.1, like the client) from any cwd.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$here"
exec nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted -c \
    busted --helper="$here/helper.lua" -p '%.test%.lua' "$@" "$here"

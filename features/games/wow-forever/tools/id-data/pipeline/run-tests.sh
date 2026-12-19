#!/usr/bin/env bash
# Runs the id-data pipeline's busted specs (tools/**/*.test.lua). The specs
# dofile their modules by paths relative to this directory, so it cds here.
#
#   tools/id-data/pipeline/run-tests.sh [busted args...]
#
# busted: $BUSTED, else `busted` on PATH, else Lua 5.1 + busted from nixpkgs.
set -euo pipefail
cd "$(dirname "$0")"
if [ -n "${BUSTED:-}" ]; then
    exec "$BUSTED" -p '%.test%.lua' "$@" tools
elif command -v busted >/dev/null 2>&1; then
    exec busted -p '%.test%.lua' "$@" tools
else
    exec nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted -c busted -p '%.test%.lua' "$@" tools
fi

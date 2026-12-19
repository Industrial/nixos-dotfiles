#!/usr/bin/env bash
# Runs the idLibTheme busted suite (Lua 5.1, like the client) from any cwd.
#
# tests/parity.test.lua reads idAutomation's compiled theme. idAutomation is a
# submodule, and a git worktree usually has it uninitialised; then the copy in
# the main checkout (found through git's common dir) is used. IDAUTOMATION_DIR
# overrides both.
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
cd "$here"
if [[ -z ${IDAUTOMATION_DIR:-} ]]; then
    addons=$(dirname "$(dirname "$here")")
    if [[ -f "$addons/idAutomation/src/domain/themes/Obsidian.lua" ]]; then
        IDAUTOMATION_DIR="$addons/idAutomation"
    elif common=$(git -C "$here" rev-parse --path-format=absolute --git-common-dir 2>/dev/null); then
        prefix=$(git -C "$here" rev-parse --show-prefix)
        IDAUTOMATION_DIR="$(dirname "$common")/${prefix%idLibTheme/tests/}idAutomation"
    fi
    export IDAUTOMATION_DIR
fi
exec nix shell nixpkgs#lua5_1 nixpkgs#lua51Packages.busted -c \
    busted --helper="$here/helper.lua" -p '%.test%.lua' "$@" "$here"

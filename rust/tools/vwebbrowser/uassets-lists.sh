#!/usr/bin/env bash
# uBlock Origin's own lists from a uAssets checkout, ready for vwebbrowser
# (#565): `uassets-lists.sh UASSETS_DIR OUT_DIR` writes OUT_DIR/ublock-<name>.txt
# for each list below, its `!#include`s expanded (one level, from the same
# filters/ directory, as uBlock Origin does; no included file includes
# another). `!#if` sections are left in: the browser evaluates them
# (src/blocker.vlt `preprocessed`). Used by default.nix and the Flatpak
# manifest alike, so both ship the same lists.
set -euo pipefail
src=${1:?usage: uassets-lists.sh UASSETS_DIR OUT_DIR}
out=${2:?usage: uassets-lists.sh UASSETS_DIR OUT_DIR}
mkdir -p "$out"
for name in filters quick-fixes unbreak privacy; do
    awk -v dir="$src/filters" '
    /^!#include / {
      f = dir "/" $2
      if ((getline line < f) <= 0) { print "uassets-lists: missing include " f > "/dev/stderr"; exit 1 }
      do print line; while ((getline line < f) > 0)
      close(f)
      next
    }
    { print }
  ' "$src/filters/$name.txt" >"$out/ublock-$name.txt"
done

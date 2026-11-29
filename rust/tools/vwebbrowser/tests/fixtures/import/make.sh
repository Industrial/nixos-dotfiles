#!/usr/bin/env bash
# Rebuilds the fixture profiles' databases under home/ from the .sql files
# beside this script (src/import.vlt's tests read them). The profiles.ini
# files and Chromium's Bookmarks JSON are written by hand.
#
#   nix shell nixpkgs#sqlite -c bash tests/fixtures/import/make.sh
set -euo pipefail
here=$(cd "$(dirname "$0")" && pwd)
home=$here/home

made() {
    rm -f "$2"
    sqlite3 "$2" <"$1"
}

made "$here/firefox.sql" "$home/.mozilla/firefox/abcd.default-release/places.sqlite"
made "$here/librewolf.sql" "$home/.librewolf/wxyz.default/places.sqlite"
made "$here/chromium.sql" "$home/.config/chromium/Default/History"

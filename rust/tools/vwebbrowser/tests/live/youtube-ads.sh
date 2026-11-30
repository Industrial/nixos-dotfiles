#!/usr/bin/env bash
# Live YouTube ad check (#565): the BUILT package against the real youtube.com,
# on this machine, never in CI (it needs the network). Each video runs in its
# own private Xvfb, private D-Bus session, private runtime dir and temp
# profile: never the owner's profile, display or Wayland session. A test-only
# user script (yt-ad-verdict.user.js, installed in the temp profile's
# scripts/, #499) writes the verdict into the window title, read with xdotool
# on the private display.
#
#   bin/ci/cargo-standalone package vwebbrowser   # then its store path:
#   tests/live/youtube-ads.sh /nix/store/...-vwebbrowser-X.Y.Z LABEL [URL...]
#
# Per video: every title change, then `FINAL: <verdict> [breakdown]`, also in
# $OUT_DIR/result-LABEL.txt (default .tmp/vwb-youtube-ads). Verdicts: see the
# user script. SHARED=1 keeps one profile for all the videos (cookies carry
# over); VWEBBROWSER_FILTER_DIR in the environment replaces the package's lists.
#
# Why each setting below:
# - GDK_BACKEND=x11 and a private XDG_RUNTIME_DIR: GTK4 falls back to
#   $XDG_RUNTIME_DIR/wayland-0 even with WAYLAND_DISPLAY unset, which is the
#   owner's session.
# - No VWEBBROWSER_HARDWARE_ACCELERATION=never: YouTube calls
#   document.startViewTransition, which aborts WebKitGTK 2.54.3's web process
#   with compositing off (FrameRenderer::graphicsLayerFactory).
# - A fake, clock-synced audio sink: there is no sound server here, and
#   without one the video never advances.
set -u
if [ "${1:-}" = "--inner" ]; then
    # Inside xvfb-run + dbus-run-session: one browser, one URL.
    bin=$2 url=$3 out=$4 wait=$5
    "$bin" "$url" >"$out.browser.log" 2>&1 &
    pid=$!
    last="" verdict="" seen=""
    for i in $(seq 1 $((wait + 30))); do
        sleep 1
        t=$(for w in $("$XDOTOOL_BIN" search --class vwebbrowser 2>/dev/null); do "$XDOTOOL_BIN" getwindowname "$w" 2>/dev/null; done | grep -v '^$' | tr '\n' '|')
        if [ "$t" != "$last" ]; then
            echo "  t=${i}s windows: $t" >>"$out"
            last=$t
        fi
        v=$(printf '%s' "$t" | tr '|' '\n' | grep -o 'YT-[A-Z-]*[0-9]* \[[^]]*\]' | head -1)
        if [ -n "$v" ]; then
            verdict=$v
            [ -z "$seen" ] && seen=$i
        fi
        # Once a verdict shows, the page gets `wait` more seconds (pre-rolls).
        if [ -n "$seen" ] && [ $((i - seen)) -ge "$wait" ]; then break; fi
    done
    echo "FINAL: ${verdict:-none}" >>"$out"
    kill -INT "$pid" 2>/dev/null
    sleep 2
    kill -9 "$pid" 2>/dev/null
    wait "$pid" 2>/dev/null
    exit 0
fi

pkg=${1:?usage: youtube-ads.sh STORE_PATH LABEL [URL...]}
label=${2:?usage: youtube-ads.sh STORE_PATH LABEL [URL...]}
shift 2
urls=("$@")
if [ ${#urls[@]} -eq 0 ]; then
    # Popular, monetised music videos.
    urls=(
        "https://www.youtube.com/watch?v=kJQP7kiw5Fk" # Luis Fonsi - Despacito ft. Daddy Yankee
        "https://www.youtube.com/watch?v=JGwWNGJdvx8" # Ed Sheeran - Shape of You
        "https://www.youtube.com/watch?v=RgKAFK5djSk" # Wiz Khalifa - See You Again ft. Charlie Puth
        "https://www.youtube.com/watch?v=OPf0YbXqDm0" # Mark Ronson - Uptown Funk ft. Bruno Mars
    )
fi
here=$(cd "$(dirname "$0")" && pwd)
repo=$(cd "$here/../../../../.." && pwd)
out_dir=${OUT_DIR:-$repo/.tmp/vwb-youtube-ads}
mkdir -p "$out_dir"
xvfb_run="$(nix build nixpkgs#xvfb-run --print-out-paths --no-link)/bin/xvfb-run"
XDOTOOL_BIN="$(nix build nixpkgs#xdotool --print-out-paths --no-link)/bin/xdotool"
export XDOTOOL_BIN
dbus_run=$(command -v dbus-run-session)
unset WAYLAND_DISPLAY DISPLAY DBUS_SESSION_BUS_ADDRESS VWEBBROWSER_HARDWARE_ACCELERATION
export GDK_BACKEND=x11
export GST_PLUGIN_FEATURE_RANK=fakeaudiosink:MAX,pulsesink:NONE,pipewiresink:NONE,alsasink:NONE,openalsink:NONE
result=$out_dir/result-$label.txt
: >"$result"
[ -n "${SHARED:-}" ] && rm -rf "$out_dir/profile-$label-shared"
n=0
for url in "${urls[@]}"; do
    n=$((n + 1))
    if [ -n "${SHARED:-}" ]; then p=$out_dir/profile-$label-shared; else p=$out_dir/profile-$label-$n && rm -rf "$p"; fi
    mkdir -p "$p"/config/vwebbrowser/scripts "$p"/data "$p"/cache "$p"/state
    mkdir -p -m 700 "$p/run"
    cp "$here/yt-ad-verdict.user.js" "$p/config/vwebbrowser/scripts/"
    export XDG_RUNTIME_DIR=$p/run XDG_CONFIG_HOME=$p/config XDG_DATA_HOME=$p/data XDG_CACHE_HOME=$p/cache XDG_STATE_HOME=$p/state
    titles=$p/titles-$n.txt
    : >"$titles"
    "$xvfb_run" -a -s "-screen 0 1280x800x24" "$dbus_run" -- bash "$here/youtube-ads.sh" --inner "$pkg/bin/vwebbrowser" "$url" "$titles" 20
    echo "== $label video $n: $url" | tee -a "$result"
    tee -a "$result" <"$titles"
done

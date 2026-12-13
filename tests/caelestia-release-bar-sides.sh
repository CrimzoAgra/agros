#!/usr/bin/env bash
# The Caelestia overlay against Caelestia's newest release and its main with the bar on the bottom (AgrOS's default,
# bar.side), the top and the right. caelestia-release.sh and caelestia-overlay.sh's main check run patch.py with no
# settings (the bar on the left), where bar_side does nothing: its ~40 anchors (bar_across) were never checked ahead of
# a release. One comment line added upstream in BatteryStatus.qml put every AgrOS machine's bar back on the left.
# Needs the network (the release kept in ~/.cache/agros-tests by its tag, as caelestia-release.sh keeps it)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
repo=https://github.com/caelestia-dots/shell
patch=$here/.local/share/caelestia-overlay/patch.py
# layout <git checkout> <dest>: Caelestia's QML as its CMakeLists.txt installs it
layout() {
    local dirs d
    dirs=$(sed -n 's/^ *foreach(dir \(.*\))$/\1/p' "$1/CMakeLists.txt")
    [[ -n $dirs ]] || return 1
    mkdir -p "$2"
    for d in $dirs shell.qml; do cp -R "$1/$d" "$2/"; done
}
# unfit <src> <side>: the WARNING lines of a build with the bar on that side (none: all fit)
unfit() {
    rm -rf "$t/dst" && cp -as "$1" "$t/dst"
    stub dots-settings "echo '{\"bar.side\": \"$2\"}'"
    DOTS_SETTINGS=$t/bin/dots-settings python3 "$patch" "$1" "$t/dst" 2>&1 | grep '^WARNING\|^Traceback' || true
}

# The check itself sees a bar_across anchor gone: Caelestia's own BatteryStatus.qml with a comment line in it fits on
# the left (what the release and main checks look at) and not on the bottom
src=/etc/xdg/quickshell/caelestia
if [[ -f $src/modules/bar/components/status/BatteryStatus.qml ]]; then
    cp -R "$src" "$t/mut"
    sed -i 's|^MaterialIcon {$|MaterialIcon {\n    // upstream: a comment|' "$t/mut/modules/bar/components/status/BatteryStatus.qml"
    [[ -z $(unfit "$t/mut" left) ]] || fail "self-check: a comment in BatteryStatus.qml didn't fit with the bar on the left"
    grep -q "bar on the right, top or bottom.*BatteryStatus" <<<"$(unfit "$t/mut" bottom)" ||
        fail "self-check: a comment in BatteryStatus.qml not seen with the bar on the bottom"
    rm -rf "$t/mut"
fi

# The newest release: a failure (it's what CI puts in [agros] next)
tag=$(timeout 60 git ls-remote --tags --refs "$repo" 'v*' 2>/dev/null | sed 's|.*refs/tags/||' | sort -V | tail -1) || true
if [[ -n $tag ]]; then
    cache=$_test_cache/caelestia-shell-$tag
    if [[ ! -f $cache/CMakeLists.txt ]]; then
        rm -rf "$cache" && mkdir -p "${cache%/*}"
        timeout 120 git clone -q --depth 1 --branch "$tag" "$repo" "$cache" 2>/dev/null || rm -rf "$cache"
    fi
    if [[ -f $cache/CMakeLists.txt ]]; then
        layout "$cache" "$t/rel" || fail "Caelestia $tag: the folders it installs not found in its CMakeLists.txt"
        for side in bottom top right; do
            w=$(unfit "$t/rel" "$side")
            [[ -z $w ]] || fail "Caelestia $tag with the bar on the $side: $(paste -sd';' <<<"$w")"
        done
    else
        skipped "Caelestia $tag couldn't be fetched"
    fi
else
    skipped "Caelestia's releases couldn't be fetched"
fi
# Its main: said (ahead), as caelestia-overlay.sh says main's
if timeout 120 git clone -q --depth 1 "$repo" "$t/main-git" 2>/dev/null && layout "$t/main-git" "$t/main"; then
    for side in bottom top right; do
        w=$(unfit "$t/main" "$side")
        [[ -z $w ]] || ahead "Caelestia's main with the bar on the $side: $(paste -sd';' <<<"$w")"
    done
else
    ahead "Caelestia's main couldn't be fetched: not checked"
fi
ok_line caelestia-release-bar-sides

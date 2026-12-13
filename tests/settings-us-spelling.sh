#!/usr/bin/env bash
# Settings in US English, as AgrOS's text is (ba305cd, 6d03c34): the patched Settings app's own words (its page
# descriptions and headings, Tr.tr) say colors, favorites, behavior, visualizers, not Caelestia's colours, favourites,
# behaviour. Built as caelestia-overlay.sh builds it, from the installed Caelestia
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
if [[ ! -d /etc/xdg/quickshell/caelestia ]]; then
    skipped "Caelestia not installed"
    echo "ok settings-us-spelling"
    exit 0
fi
mkdir -p "$t/.local/share" "$t/bin"
printf '#!/bin/sh\necho "{}"\n' >"$t/bin/dots-settings"
printf '#!/bin/sh\nexit 0\n' >"$t/bin/notify-send"
chmod +x "$t/bin/dots-settings" "$t/bin/notify-send"
cp -R "$here/.local/share/caelestia-overlay" "$t/.local/share/"
out=$(HOME=$t XDG_STATE_HOME=$t/state PATH=$t/bin:$PATH DOTS_SETTINGS=$t/bin/dots-settings \
    "$here/.local/bin/caelestia-overlay" 2>&1) || fail "overlay failed: $(tail -3 <<<"$out")"
nexus=$t/.config/quickshell/caelestia/modules/nexus
[[ -d $nexus ]] || fail "no patched Settings"
bad=$(grep -rnoE 'Tr\.tr(Ctx)?\("[^"]*\b([Cc]olour|[Ff]avourites?\b|[Bb]ehaviour|visualis|[Cc]entre\b)[^"]*"' --include='*.qml' "$nexus" |
    sed "s|^$nexus/||" || true)
[[ -z $bad ]] || fail "British spelling in what Settings shows: $(paste -sd';' <<<"$bad")"
echo "ok settings-us-spelling"

#!/usr/bin/env bash
# agros-welcome's LibreWolf step (its Flatpak, started headless through flatpak run): offline at the first login, its theme (Lagoon, from addons.mozilla.org) didn't
# download and the step still counted as done, never tried again. Now it's tried again at the next login (the settings
# not applied a second time), a third failure in a row counted as done; online, the theme is put in and turned on
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home sb=$t/bin prof=$t/home/.config/librewolf/librewolf/x.default
mkdir -p "$sb" "$prof" "$h/.local/share/firefox"
printf '[Profile0]\nName=default\nIsRelative=1\nPath=x.default\nDefault=1\n' >"$h/.config/librewolf/librewolf/profiles.ini"
: >"$prof/prefs.js"
echo 'user_pref("agros.test", true);' >"$h/.local/share/firefox/settings.js"
printf '#!/bin/sh\nexit 1\n' >"$sb/pgrep"   # (no LibreWolf open)
printf '#!/bin/sh\nexit 1\n' >"$sb/curl"    # (offline)
printf '#!/bin/sh\nexit 0\n' >"$sb/librewolf"
# (flatpak: LibreWolf's Flatpak installed unless $t/not-installed; its run the librewolf stand-in, given its arguments)
printf '#!/bin/sh\ncase $1 in\ninfo) [ ! -e %q ] ;;\nrun) shift; while [ "${1#-}" != "$1" ]; do shift; done; shift; exec %q "$@" ;;\nesac\n' \
    "$t/not-installed" "$sb/librewolf" >"$sb/flatpak"
chmod +x "$sb"/*
run() { HOME=$h PATH=$sb:$PATH bash -c 'source "$1"; librewolf_setup' _ "$here/.local/bin/agros-welcome" >/dev/null 2>&1; }
applied() { grep -c '^user_pref("agros.test"' "$prof/prefs.js"; }

# Its Flatpak not installed yet (its install failed): tried again at the next login; removed by you (flatpak-apps'
# list of the ones done): nothing to do
touch "$t/not-installed"
run && fail "LibreWolf's Flatpak not installed, yet its step counted as done"
mkdir -p "$h/.local/state/agros" && echo io.gitlab.librewolf-community >"$h/.local/state/agros/flatpak-apps"
run || fail "LibreWolf removed by you, yet its step failed"
rm "$t/not-installed" "$h/.local/state/agros/flatpak-apps"
mkdir -p "$h/.local/state/caelestia" && echo '{"mode": "dark"}' >"$h/.local/state/caelestia/scheme.json"
run && fail "offline, the LibreWolf step counted as done: its theme never tried again"
grep -q -- '--toolbar-background-color: #000' "$prof/chrome/userChrome.css" 2>/dev/null ||
    fail "a new profile not made AMOLED black (dark scheme, AMOLED unset)"
[[ $(applied) == 1 ]] || fail "LibreWolf's settings not applied once"
run && fail "offline a second login in a row, the LibreWolf step counted as done"
[[ $(applied) == 1 ]] || fail "LibreWolf's settings applied again on the retry"
run || fail "the theme failing a third login in a row not counted as done"

# Online: the theme and the extensions downloaded (by their names on addons.mozilla.org, each saved under its id),
# registered by LibreWolf's start (its extensions.json), then the theme in use
printf '#!/bin/sh\necho "$*" >>%q\nwhile [ $# -gt 0 ]; do [ "$1" = -o ] && { echo xpi >"$2"; exit 0; }; shift; done\nexit 1\n' "$t/curl.log" >"$sb/curl"
ids=(nova-lagoon@mozilla.org jid1-KKzOGWgsW3Ao4Q@jetpack sponsorBlocker@ajay.app '{58204f8b-01c2-4bbc-98f8-9a90458fd9ef}'
    addon@darkreader.org '{762f9885-5a13-4abd-9c77-433dcd38b8fd}')
addons=$(jq -cn --args '{addons: ([{id: "default-theme@mozilla.org", type: "theme", active: true}]
    + [$ARGS.positional[] | {id: ., type: (if . == "nova-lagoon@mozilla.org" then "theme" else "extension" end), active: false}])}' "${ids[@]}")
printf '#!/bin/sh\necho %q >%q\n' "$addons" "$prof/extensions.json" >"$sb/librewolf"
SECONDS=0
run || fail "online, the LibreWolf step failed"
((SECONDS < 20)) || fail "the step waited out its 30 s for add-ons LibreWolf had registered"
for id in "${ids[@]}"; do [[ -s $prof/extensions/$id.xpi ]] || fail "$id not put in the profile"; done
for name in nova-lagoon i-dont-care-about-cookies sponsorblock blocktube darkreader return-youtube-dislikes; do
    grep -q "addons.mozilla.org/firefox/downloads/latest/$name/latest.xpi" "$t/curl.log" || fail "$name not downloaded from addons.mozilla.org"
done
! grep -qi pixiv "$t/curl.log" || fail "BetterPixiv shipped"
[[ $(jq -r '.addons[] | select(.active) | .id' "$prof/extensions.json") == nova-lagoon@mozilla.org ]] ||
    fail "the theme not the one in use: $(cat "$prof/extensions.json")"
[[ $(applied) == 1 ]] || fail "LibreWolf's settings applied again once the theme came"
echo "ok welcome-librewolf-retry"

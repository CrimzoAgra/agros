#!/usr/bin/env bash
# How Steam starts (steam-start): from Lutris (in the tray) and from its launcher entry (--window: the app menu, the
# dock, steam:// links). Steam closed: game-hdr first, then Steam in a scope of its own, and game-hdr again once Steam
# has closed (the games installed meanwhile get it; Steam started from its own entry got none);
# Steam running, handed the arguments; Flathub's Steam the same, before the system's when it's installed (game-hdr's
# readings let into its sandbox); no Steam at all, nothing. Steam's launcher
# entry (.local/share/applications/steam.desktop, the same id as Steam's own: the dock's pin and window lookups keep
# finding it) goes through it, with its window, its actions too
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/.local/bin"
stub() { printf '#!/bin/sh\necho "%s $*" >>%s/ran\n%s\n' "$1" "$t" "${2:-}" >"$3/$1"; chmod +x "$3/$1"; }
stub game-hdr "" "$t/.local/bin"
cp "$here/.local/bin/steam-start" "$t/.local/bin/"  # (beside the stubs: it runs them beside itself)
# (systemd-run: its options noted, then the command run here and now, as the scope runs it)
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub systemd-run 'while [ "${1#-}" != "$1" ]; do shift; done; exec "$@"' "$t/bin"
# (id the real one: with PATH only $t/bin, steam-start's pgrep got an empty -u, and the test took any)
ln -s "$(command -v id)" "$t/bin/id"
for c in readlink dirname sh; do ln -s "$(command -v $c)" "$t/bin/$c"; done  # (its own folder: game-hdr beside it)
run() {
    rm -f "$t/ran"; HOME=$t XDG_RUNTIME_DIR=$t PATH=$t/bin "$t/.local/bin/steam-start" "$@" || fail "exit $?"
    sed -E 's/^(systemd-run --user --scope --quiet --collect --unit=app-steam-)[0-9]+ .*/\1N/' "$t/ran" 2>/dev/null
}
[[ -z $(run steam://rungameid/42) ]] || fail "something started with no Steam: $(run steam://rungameid/42)"
pg="pgrep -u $(id -u) -x steam" fi=$'flatpak info com.valvesoftware.Steam\n'
again=$'\ngame-hdr --install'
# Flathub's Steam: the same, run through flatpak, its sandbox let see what game-hdr reads in there (the screen last
# clicked made first, when it isn't there yet: a file is only seen in there if it was as Steam started)
stub flatpak "" "$t/bin"
stub pgrep "exit 1" "$t/bin"
over=$'flatpak override --user --filesystem=xdg-config/dots:ro --filesystem=xdg-run/hypr:ro --filesystem=xdg-run/agros-last-input:ro com.valvesoftware.Steam'
# (with a game: Steam alone first, in the background, the game handed to it once the containers' shared library cache
# was written since and left alone for 20 s, or after 2 minutes. A stand-in clock: 30 s on at each look, the cache
# written 5 s after the start; the lines sorted, the background's order its own)
printf '#!/bin/sh\nn=100; [ -f %s/clock ] && read -r n <%s/clock; echo $((n + 30)) >%s/clock; echo $n\n' "$t" "$t" "$t" >"$t/bin/date"
printf '#!/bin/sh\necho slept >>%s/slept\n' "$t" >"$t/bin/sleep"
printf '#!/bin/sh\n[ -f %s/cache-written ] && echo 105 || exit 1\n' "$t" >"$t/bin/stat"
chmod +x "$t/bin/date" "$t/bin/sleep" "$t/bin/stat"
cold() {
    rm -f "$t/clock" "$t/slept"; run steam://rungameid/42 >/dev/null
    for _ in $(seq 50); do [[ $(grep -c 'game-hdr --install' "$t/ran") == 2 ]] && break; command sleep 0.1; done
    sort "$t/ran" | sed -E 's/^(systemd-run --user --scope --quiet --collect --unit=app-steam-)[0-9]+ .*/\1N/'
}
want=$(printf '%s\n' "${fi%$'\n'}" "$over" "flatpak run com.valvesoftware.Steam -silent" \
    "flatpak run com.valvesoftware.Steam -silent steam://rungameid/42" game-hdr\ --install game-hdr\ --install "$pg" \
    "systemd-run --user --scope --quiet --collect --unit=app-steam-N" | sort)
touch "$t/cache-written"
[[ $(cold) == "$want" ]] || fail "Flathub's Steam closed, a game: not Steam first, then the game: $(cold)"
[[ ! -f $t/slept ]] || fail "the cache written and left alone, yet waited on"
rm "$t/cache-written"
[[ $(cold) == "$want" ]] || fail "the cache never written: the game not started after 2 minutes: $(cold)"
[[ $(wc -l <"$t/slept") == 3 ]] || fail "the cache never written: not waited 2 minutes: $(wc -l <"$t/slept") looks"
rm "$t/bin/date" "$t/bin/sleep" "$t/bin/stat"
[[ -f $t/agros-last-input ]] || fail "the screen last clicked not made for Flathub's Steam to see"
echo "DP-2 1" >"$t/agros-last-input"
run --window >/dev/null
[[ $(cat "$t/agros-last-input") == "DP-2 1" ]] || fail "the screen last clicked emptied"
stub pgrep "exit 0" "$t/bin"
[[ $(run --window) == "$fi$pg"$'\nflatpak run com.valvesoftware.Steam' ]] || fail "Flathub's Steam running: $(run --window)"
# The system's (no Flathub's)
stub flatpak "exit 1" "$t/bin"
stub steam "" "$t/bin"
stub pgrep "exit 1" "$t/bin"
[[ $(run steam://rungameid/42) == "$fi$pg$again"$'\nsystemd-run --user --scope --quiet --collect --unit=app-steam-N\nsteam -silent steam://rungameid/42'"$again" ]] ||
    fail "Steam closed (Lutris's): $(run steam://rungameid/42)"
[[ $(run --window steam://store) == "$fi$pg$again"$'\nsystemd-run --user --scope --quiet --collect --unit=app-steam-N\nsteam steam://store'"$again" ]] ||
    fail "Steam closed, opened with its window: $(run --window steam://store)"
stub pgrep "exit 0" "$t/bin"
[[ $(run steam://rungameid/42) == "$fi$pg"$'\nsteam -silent steam://rungameid/42' ]] || fail "Steam running: $(run steam://rungameid/42)"
[[ $(run --window) == "$fi$pg"$'\nsteam ' ]] || fail "Steam running, its window: $(run --window)"

# Steam's launcher entry: its main one and every action through steam-start --window, Steam's own id and icon, shown
# for Flathub's Steam too (no TryExec of the system's), whose own entry is hidden: one Steam in the menu
e=$here/.local/share/applications/steam.desktop
[[ -f $e ]] || fail "no launcher entry of AgrOS's for Steam: the app menu and the dock start it without steam-start"
grep -qx 'Exec=steam-start --window %U' "$e" && grep -qx 'Icon=steam' "$e" && ! grep -q '^TryExec=' "$e" &&
    grep -qx 'MimeType=x-scheme-handler/steam;x-scheme-handler/steamlink;' "$e" ||
    fail "Steam's launcher entry: not steam-start --window with Steam's icon and links, or hidden without the system's: $(cat "$e")"
grep -qx 'Hidden=true' "$here/.local/share/applications/com.valvesoftware.Steam.desktop" || fail "Flathub's Steam's own entry not hidden: two Steams"
bad=$(grep '^Exec=' "$e" | grep -v '^Exec=steam-start --window ' || true)
[[ -z $bad ]] || fail "an action of Steam's entry not through steam-start --window: $bad"
actions=$(sed -n 's/^Actions=//p' "$e" | tr ';' '\n' | grep . || true)
[[ $(wc -l <<<"$actions") -ge 9 ]] || fail "Steam's actions missing: $actions"
for a in $actions; do grep -qx "\[Desktop Action $a\]" "$e" || fail "Steam's action $a has no section"; done
echo "ok steam-start"

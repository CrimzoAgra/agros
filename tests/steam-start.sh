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
# (with a game: Steam started with it, in the background, the game handed to it again while Steam's log has it
# dropped within 10 s of starting it, 5 times at most; never if Steam doesn't start it. A stand-in Flathub Steam taking
# a plan, one word a game: drop (started, out of its running list at once), keep, none (not started); its first run
# Steam itself, a run before Steam has started the game a second Steam (the real one never returns); the lines sorted,
# the background's order its own)
# (a stand-in clock, moved on by sleep: Steam's log lines dated by it)
ln -sf "$(type -P awk)" "$t/bin/awk"
printf '#!/bin/sh\nn=1000000000; [ -f %s/clock ] && read -r n <%s/clock; exec %s -d "@$n" "$@"\n' "$t" "$t" "$(type -P date)" >"$t/bin/date"
steamlog=$t/.var/app/com.valvesoftware.Steam/.local/share/Steam/logs
mkdir -p "$steamlog"
cat >"$t/bin/flatpak" <<STEAM
#!/bin/sh
echo "flatpak \$*" >>$t/ran
case "\$*" in *steam://rungameid/42*)
    $(type -P mkdir) $t/steam 2>/dev/null || $(type -P grep) -q 'adding PID' $steamlog/gameprocess_log.txt 2>/dev/null || echo "a second Steam" >>$t/ran
    read -r what rest <$t/plan; echo "\$rest" >$t/plan
    now=\$(date '+[%Y-%m-%d %H:%M:%S]')
    [ "\$what" = none ] || echo "\$now AppID 42 adding PID 7 as a tracked process" >>$steamlog/gameprocess_log.txt
    [ "\$what" = drop ] && echo "\$now Remove 42 from running list" >>$steamlog/gameprocess_log.txt
esac
exit 0
STEAM
printf '#!/bin/sh\necho slept >>%s/slept; n=1000000000; [ -f %s/clock ] && read -r n <%s/clock; echo $((n + $1)) >%s/clock\n' \
    "$t" "$t" "$t" "$t" >"$t/bin/sleep"
chmod +x "$t/bin/flatpak" "$t/bin/sleep" "$t/bin/date"
cold() {
    echo "$1" >"$t/plan"; rm -rf "$t/slept" "$t/clock" "$t/steam" "$steamlog/gameprocess_log.txt"; run steam://rungameid/42 >/dev/null
    for _ in $(seq 50); do [[ $(grep -c 'game-hdr --install' "$t/ran") == 2 ]] && break; command sleep 0.1; done
    sort "$t/ran" | sed -E 's/^(systemd-run --user --scope --quiet --collect --unit=app-steam-)[0-9]+ .*/\1N/'
}
want() {
    { printf '%s\n' "${fi%$'\n'}" "$over" "game-hdr --install" \
        "game-hdr --install" "$pg" "systemd-run --user --scope --quiet --collect --unit=app-steam-N"
      for _ in $(seq "$1"); do echo "flatpak run com.valvesoftware.Steam -silent steam://rungameid/42"; done; } | sort
}
[[ $(cold keep) == "$(want 1)" ]] || fail "Flathub's Steam closed, a game: not Steam started with it, once: $(cold keep)"
[[ $(cold "drop drop keep") == "$(want 3)" ]] || fail "a game Steam dropped at once: not handed to it again: $(cold "drop drop keep")"
[[ $(cold "drop drop drop drop drop drop") == "$(want 5)" ]] || fail "a game Steam keeps dropping: not 5 times at most"
[[ $(cold none) == "$(want 1)" ]] || fail "a game Steam never started: handed to it again"
[[ $(wc -l <"$t/slept") == 121 ]] || fail "a game Steam never started: not given 2 minutes: $(wc -l <"$t/slept")"
rm "$t/bin/date" "$t/bin/awk" "$t/bin/sleep"
stub flatpak "" "$t/bin"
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

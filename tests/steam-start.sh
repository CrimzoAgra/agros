#!/usr/bin/env bash
# How Steam starts (steam-start): from Lutris (in the tray) and from its launcher entry (--window: the app menu, the
# dock, steam:// links). Steam closed: the shader fix and game-hdr first, then Steam in a scope of its own, and both
# again once Steam has closed (the games installed meanwhile get them; Steam started from its own entry got neither);
# Steam running, handed the arguments; Flathub's Steam with no system one; no Steam at all, nothing. Steam's launcher
# entry (.local/share/applications/steam.desktop, the same id as Steam's own: the dock's pin and window lookups keep
# finding it) goes through it, with its window, its actions too
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/.local/bin"
stub() { printf '#!/bin/sh\necho "%s $*" >>%s/ran\n%s\n' "$1" "$t" "${2:-}" >"$3/$1"; chmod +x "$3/$1"; }
stub nvidia-shader-fix "" "$t/.local/bin"
stub game-hdr "" "$t/.local/bin"
cp "$here/.local/bin/steam-start" "$t/.local/bin/"  # (beside the stubs: it runs them beside itself)
# (systemd-run: its options noted, then the command run here and now, as the scope runs it)
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub systemd-run 'while [ "${1#-}" != "$1" ]; do shift; done; exec "$@"' "$t/bin"
# (id the real one: with PATH only $t/bin, steam-start's pgrep got an empty -u, and the test took any)
ln -s "$(command -v id)" "$t/bin/id"
for c in readlink dirname sh; do ln -s "$(command -v $c)" "$t/bin/$c"; done  # (its own folder: the shader fix beside it)
run() {
    rm -f "$t/ran"; HOME=$t PATH=$t/bin "$t/.local/bin/steam-start" "$@" || fail "exit $?"
    sed -E 's/^(systemd-run --user --scope --quiet --collect --unit=app-steam-)[0-9]+ .*/\1N/' "$t/ran" 2>/dev/null
}
[[ -z $(run steam://rungameid/42) ]] || fail "something started with no Steam: $(run steam://rungameid/42)"
stub flatpak "" "$t/bin"
[[ $(run steam://rungameid/42) == $'flatpak info com.valvesoftware.Steam\nflatpak run com.valvesoftware.Steam -silent steam://rungameid/42' ]] ||
    fail "Flathub's Steam: $(run steam://rungameid/42)"
[[ $(run --window) == $'flatpak info com.valvesoftware.Steam\nflatpak run com.valvesoftware.Steam' ]] ||
    fail "Flathub's Steam with its window: $(run --window)"
stub steam "" "$t/bin"
stub pgrep "exit 1" "$t/bin"
pg="pgrep -u $(id -u) -x steam"
[[ $(run steam://rungameid/42) == "$pg"$'\nnvidia-shader-fix --install\ngame-hdr --install\nsystemd-run --user --scope --quiet --collect --unit=app-steam-N\nsteam -silent steam://rungameid/42\nnvidia-shader-fix --install\ngame-hdr --install' ]] ||
    fail "Steam closed (Lutris's): $(run steam://rungameid/42)"
[[ $(run --window steam://store) == "$pg"$'\nnvidia-shader-fix --install\ngame-hdr --install\nsystemd-run --user --scope --quiet --collect --unit=app-steam-N\nsteam steam://store\nnvidia-shader-fix --install\ngame-hdr --install' ]] ||
    fail "Steam closed, opened with its window: $(run --window steam://store)"
stub pgrep "exit 0" "$t/bin"
[[ $(run steam://rungameid/42) == "$pg"$'\nsteam -silent steam://rungameid/42' ]] || fail "Steam running: $(run steam://rungameid/42)"
[[ $(run --window) == "$pg"$'\nsteam ' ]] || fail "Steam running, its window: $(run --window)"

# Steam's launcher entry: its main one and every action through steam-start --window, Steam's own id and icon, hidden
# without the system's Steam (Flathub's has its own entry)
e=$here/.local/share/applications/steam.desktop
[[ -f $e ]] || fail "no launcher entry of AgrOS's for Steam: the app menu and the dock start it without steam-start"
grep -qx 'Exec=steam-start --window %U' "$e" && grep -qx 'Icon=steam' "$e" && grep -qx 'TryExec=/usr/bin/steam' "$e" &&
    grep -qx 'MimeType=x-scheme-handler/steam;x-scheme-handler/steamlink;' "$e" ||
    fail "Steam's launcher entry: not steam-start --window with Steam's icon, links and TryExec: $(cat "$e")"
bad=$(grep '^Exec=' "$e" | grep -v '^Exec=steam-start --window ' || true)
[[ -z $bad ]] || fail "an action of Steam's entry not through steam-start --window: $bad"
actions=$(sed -n 's/^Actions=//p' "$e" | tr ';' '\n' | grep . || true)
[[ $(wc -l <<<"$actions") -ge 9 ]] || fail "Steam's actions missing: $actions"
for a in $actions; do grep -qx "\[Desktop Action $a\]" "$e" || fail "Steam's action $a has no section"; done
echo "ok steam-start"

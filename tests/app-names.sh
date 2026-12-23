#!/usr/bin/env bash
# app-names: an app AgrOS knows gets its plain name, its own first in its description and among its search words, its
# names in other languages dropped and the rest of its entry (actions) kept; another app its own name and a short
# description; none for one hidden (NoDisplay, the launcher's hiddenApps) or already as wanted; yours never replaced;
# a game with no description "Game"; a Chromium-based Flatpak with no flags file Chromium's flag on its commands; an
# app gone takes its entry along; run again, nothing changes. Run by app-names.service
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
grep -q '^ExecStart=/usr/lib/agros/bin/app-names$' "$here/packages/agros-scripts/app-names.service" &&
    grep -qx 'PathChanged=%h/.local/share/applications' "$here/packages/agros-scripts/app-names.path" ||
    fail "app-names isn't run when your apps change"
sys=$t/sys/applications mine=$t/home/.local/share/applications
mkdir -p "$sys" "$mine" "$t/home/.config/caelestia"
echo '{"launcher": {"hiddenApps": ["^hidden-.*$", "listed"]}}' >"$t/home/.config/caelestia/shell.json"
printf '[Desktop Entry]\nType=Application\nName=balenaEtcher\nName[en_GB]=balenaEtcher\nComment=Flash OS images\nComment[pt]=Ver\nKeywords=usb;\nExec=etcher\nIcon=etcher\n\n[Desktop Action home]\nName=Home\nExec=etcher ~\n' >"$sys/balena-etcher.desktop"
printf '[Desktop Entry]\nType=Application\nName=Widget\nGenericName=Widget maker\nComment=Makes widgets. Lots of them.\nExec=widget\n' >"$sys/widget.desktop"
printf '[Desktop Entry]\nType=Application\nName=Plain\nComment=Already short\nExec=plain\n' >"$sys/plain.desktop"
printf '[Desktop Entry]\nType=Application\nName=Gone\nNoDisplay=true\nComment=Helper.\nExec=x\n' >"$sys/nodisplay.desktop"
printf '[Desktop Entry]\nType=Application\nName=Hid\nComment=Hidden one.\nExec=x\n' >"$sys/hidden-one.desktop"
printf '[Desktop Entry]\nType=Application\nName=Listed\nComment=Listed one.\nExec=x\n' >"$sys/listed.desktop"
printf '[Desktop Entry]\nType=Application\nName=Mine\nComment=Your own.\nExec=x\n' >"$sys/vlc.desktop"
printf '[Desktop Entry]\nType=Application\nName=My VLC\nExec=vlc\n' >"$mine/vlc.desktop"
printf '[Desktop Entry]\nType=Application\nName=Some Game\nExec=lutris x\nCategories=Game\n' >"$mine/net.lutris.game-1.desktop"
cp "$mine/vlc.desktop" "$t/vlc.mine"
# (Flatpaks: one Chromium-based whose launcher reads no flags file, one whose launcher reads one, and one not Chromium's)
fp=$t/fp/app
for a in x.chromium x.withflags x.plain; do
    mkdir -p "$fp/$a/current/active/files/bin"; echo "command=run" >"$fp/$a/current/active/metadata"; echo 'exec app "$@"' >"$fp/$a/current/active/files/bin/run"
    [[ $a == x.plain ]] || : >"$fp/$a/current/active/files/resources.pak"
    printf '[Desktop Entry]\nType=Application\nName=%s\nComment=Short\nExec=/usr/bin/flatpak run --command=run --file-forwarding %s @@u %%U @@\nX-Flatpak=%s\n\n[Desktop Action new]\nName=New\nExec=/usr/bin/flatpak run --command=run %s --new\n' \
        "${a#x.}" "$a" "$a" "$a" >"$sys/$a.desktop"
done
echo 'cat "${XDG_CONFIG_HOME}/x-flags.conf"' >"$fp/x.withflags/current/active/files/bin/run"
an() { HOME=$t/home XDG_DATA_HOME=$t/home/.local/share XDG_CONFIG_HOME=$t/home/.config XDG_DATA_DIRS=$t/sys FLATPAK_SYSTEM_DIR=$t/fp "$here/.local/bin/app-names"; }
out=$(an) || fail "app-names failed: $out"
k() { sed -n "/^\[Desktop Entry\]/,/^\[/{s/^$1=//p}" "$mine/$2.desktop"; }
[[ $(k Name balena-etcher) == "USB Writer" && $(k Comment balena-etcher) == "Etcher · put a system image on a USB stick" ]] ||
    fail "a known app not named for what it is: $(cat "$mine/balena-etcher.desktop")"
[[ $(k Keywords balena-etcher) == "usb;balenaEtcher;" ]] || fail "its own name not among its search words: $(k Keywords balena-etcher)"
! grep -q '^\(Name\|Comment\)\[' "$mine/balena-etcher.desktop" || fail "its names in other languages kept (they'd show instead)"
grep -qx 'Exec=etcher ~' "$mine/balena-etcher.desktop" && grep -qx 'Name=Home' "$mine/balena-etcher.desktop" && grep -qx 'Icon=etcher' "$mine/balena-etcher.desktop" ||
    fail "the rest of its entry not kept: $(cat "$mine/balena-etcher.desktop")"
[[ $(k Name widget) == Widget && $(k Comment widget) == "Widget maker" ]] || fail "another app's description not its short generic name: $(cat "$mine/widget.desktop")"
for n in plain nodisplay hidden-one listed; do
    [[ ! -e $mine/$n.desktop ]] || fail "an entry made for $n: $(cat "$mine/$n.desktop")"
done
cmp -s "$mine/vlc.desktop" "$t/vlc.mine" || fail "your own entry replaced"
[[ $(k Comment net.lutris.game-1) == Game && $(k Name net.lutris.game-1) == "Some Game" ]] ||
    fail "a game with no description not given Game: $(cat "$mine/net.lutris.game-1.desktop")"
# A Chromium-based Flatpak reading no flags file: Chromium's colour management off on its commands (washed out in HDR),
# after its id; none for one reading a flags file (flatpak-apps writes it there), nor for one not Chromium's
fl=--disable-features=WaylandWpColorManagerV1
grep -qxF "Exec=/usr/bin/flatpak run --command=run --file-forwarding x.chromium $fl @@u %U @@" "$mine/x.chromium.desktop" &&
    grep -qxF "Exec=/usr/bin/flatpak run --command=run x.chromium $fl --new" "$mine/x.chromium.desktop" ||
    fail "Chromium's flag not on a Chromium-based Flatpak's commands: $(cat "$mine/x.chromium.desktop" 2>&1)"
[[ ! -e $mine/x.withflags.desktop && ! -e $mine/x.plain.desktop ]] || fail "an entry made for a Flatpak that needs no flag on its command"
[[ -z $(an) ]] || fail "something changed when run again"
# An app's description from its comment's first part; the app gone, or now needing none: its entry gone, yours kept
printf '[Desktop Entry]\nType=Application\nName=Widget\nComment=Makes widgets. Lots of them.\nExec=widget\n' >"$sys/widget.desktop"
an >/dev/null
[[ $(k Comment widget) == "Makes widgets" ]] || fail "a description not the comment's first part: $(k Comment widget)"
rm "$sys/balena-etcher.desktop"; printf '[Desktop Entry]\nType=Application\nName=Widget\nComment=Short\nExec=widget\n' >"$sys/widget.desktop"
an >/dev/null
[[ ! -e $mine/balena-etcher.desktop && ! -e $mine/widget.desktop ]] || fail "an entry for an app gone, or needing none, kept: $(ls "$mine")"
cmp -s "$mine/vlc.desktop" "$t/vlc.mine" || fail "your own entry removed or changed"
echo "ok app-names"

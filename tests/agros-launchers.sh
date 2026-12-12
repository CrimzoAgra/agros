#!/usr/bin/env bash
# The everyday AgrOS actions have entries, not only a terminal or a one-off notification: save and restore accounts,
# the hardware apps, the system check (each in a terminal that stays open until Enter, as the first login's buttons) and
# the manual. The system check shown in the app menu; the others hidden there and started by Settings' AgrOS page (by
# their entry). Each one's program AgrOS's own, and its command run (the programs stand-ins)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
apps=$here/.local/share/applications
declare -A want=([agros-save-accounts]="agros-personal --save" [agros-restore-accounts]="agros-personal"
    [agros-hardware-apps]="agros-welcome --system" [agros-check]="agros-check")
mkdir -p "$t/bin"
for p in agros-personal agros-welcome agros-check; do
    [[ -x $here/.local/bin/$p ]] || fail "$p isn't one of AgrOS's programs"
    printf '#!/bin/sh\necho "%s${*:+ $*}" >>%q\n' "$p" "$t/ran" >"$t/bin/$p"
done
# (foot: the command after its title run here, its stdin closed so Enter's wait ends)
printf '#!/bin/sh\n[ "$1" = -T ] || exit 9\nshift 2\nexec "$@" </dev/null\n' >"$t/bin/foot"
chmod +x "$t/bin"/*
for name in "${!want[@]}"; do
    f=$apps/$name.desktop
    [[ -f $f ]] || fail "no app-menu entry $name.desktop"
    if [[ $name == agros-check ]]; then
        grep -q '^NoDisplay=true' "$f" && fail "$name hidden from the app menu"
    else
        grep -q '^NoDisplay=true' "$f" || fail "$name still in the app menu (it's in Settings)"
        grep -q "entry: \"$name\"" "$here/.local/share/caelestia-overlay/AgrosTools.qml" || fail "$name not on Settings' AgrOS page"
    fi
    exec=$(sed -n 's/^Exec=//p' "$f")
    [[ $exec == 'foot -T "AgrOS: '* ]] || fail "$name not in a terminal of its own: $exec"
    rm -f "$t/ran"
    eval "PATH=$t/bin:/usr/bin $exec" >/dev/null 2>&1 || true
    [[ $(cat "$t/ran" 2>/dev/null) == "${want[$name]}" ]] || fail "$name ran $(cat "$t/ran" 2>/dev/null) (Exec=$exec)"
    [[ $exec == *"; echo; read -rp 'Enter closes this window ' _\"" ]] || fail "$name's terminal closes before it's read: $exec"
done
# The manual: opened online, at a page that's there
m=$(sed -n 's/^Exec=gio open https:\/\/github.com\/CrimzoAgra\/agros\/blob\/main\///p' "$apps/agros-manual.desktop")
[[ -n $m && -f $here/$m ]] || fail "the manual's entry doesn't open a page of manual/: $(grep ^Exec= "$apps/agros-manual.desktop")"
grep -q '^NoDisplay=true' "$apps/agros-manual.desktop" && grep -q 'entry: "agros-manual"' "$here/.local/share/caelestia-overlay/AgrosTools.qml" ||
    fail "the manual not moved from the app menu to Settings' AgrOS page"
grep -q '"AgrosTools {}"' "$here/.local/share/caelestia-overlay/patch.py" || fail "Settings has no AgrOS page"
# ...and the first login's notifications say where it is
grep -q "The AgrOS manual is in Settings → AgrOS" "$here/.local/bin/agros-welcome" || fail "the welcome notification doesn't mention the manual"
echo "ok agros-launchers"

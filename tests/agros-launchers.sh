#!/usr/bin/env bash
# The everyday AgrOS actions: the system check in the app menu (in a terminal that stays open until Enter, as the first
# login's buttons); saving and restoring accounts, the hardware apps and VMware run inside Settings' AgrOS page (no
# entries of their own: an old home's taken away by agros-links), each one's program AgrOS's own, and those with no
# terminal to ask in answered there (a password dialog, gpg's passphrase dialog); the manual on Settings' Manual page,
# offline (agros-scripts brings it), each chapter's title its first line, its links to another chapter there
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
apps=$here/.local/share/applications ov=$here/.local/share/caelestia-overlay
mkdir -p "$t/bin"
printf '#!/bin/sh\necho "agros-check${*:+ $*}" >>%q\n' "$t/ran" >"$t/bin/agros-check"
# (foot: the command after its title run here, its stdin closed so Enter's wait ends)
printf '#!/bin/sh\n[ "$1" = -T ] || exit 9\nshift 2\nexec "$@" </dev/null\n' >"$t/bin/foot"
chmod +x "$t/bin"/*
f=$apps/agros-check.desktop
! grep -q '^NoDisplay=true' "$f" || fail "agros-check hidden from the app menu"
exec=$(sed -n 's/^Exec=//p' "$f")
[[ $exec == 'foot -T "AgrOS: '* && $exec == *"; echo; read -rp 'Enter closes this window ' _\"" ]] || fail "agros-check not in a terminal that stays open: $exec"
eval "PATH=$t/bin:/usr/bin $exec" >/dev/null 2>&1 || true
[[ $(cat "$t/ran" 2>/dev/null) == agros-check ]] || fail "agros-check's entry ran $(cat "$t/ran" 2>/dev/null)"
for name in agros-save-accounts agros-restore-accounts agros-hardware-apps agros-manual; do
    [[ ! -e $apps/$name.desktop ]] || fail "$name still has an app of its own (it's in Settings)"
done
# Settings' AgrOS page: each action's program AgrOS's own, run with no terminal
declare -A want=([save]='"agros-personal", "--save"' [restore]='"agros-personal"]' [hardware]='"agros-welcome", "--system"' [vmware]='"agros-welcome", "--vmware"')
for id in "${!want[@]}"; do
    [[ $(grep -F "{ id: \"$id\"" "$ov/AgrosTools.qml") == *"args: [${want[$id]}"* ]] || fail "Settings' AgrOS page doesn't run ${want[$id]} for $id"
done
# ...run in a unit of its own, its output followed, its exit code the page's (the page's own script; systemd stand-ins:
# no unit running, systemd-run running its command right away)
runner=$(python3 -I -c 'import re,sys; print(re.search(r"\"sh\", \"-c\", `(.*?)`,\n", open(sys.argv[1]).read(), re.S).group(1).replace("\\\\", "\\"))' "$ov/AgrosTools.qml")
stub systemctl 'exit 3'
stub systemd-run 'while [[ $1 == -* ]]; do shift; done; "$@"'
printf '#!/bin/sh\necho Saving; printf "\\r  5 MB so far"; printf "\\r  9 MB read in all\\n"; exit 3\n' >"$t/act"; chmod +x "$t/act"
out=$(PATH=$t/bin:$PATH sh -c "$runner" "$t/tools.log" save "$t/act") && fail "an action that failed not said by the page's exit"
[[ $out == $'== save\nSaving\n\n  5 MB so far\n  9 MB read in all' ]] || fail "the action's output not followed: $out"
rc=0; PATH=$t/bin:$PATH sh -c "$runner" "$t/tools.log" "" || rc=$?
[[ $rc == 100 ]] || fail "none running not said (100): $rc"
for p in agros-personal agros-welcome; do [[ -x $here/.local/bin/$p ]] || fail "$p isn't one of AgrOS's programs"; done
grep -q '"AgrosTools {}"' "$ov/patch.py" && grep -q '"AgrosManual {}"' "$ov/patch.py" || fail "Settings has no AgrOS or Manual page"
# (no terminal: agros-welcome --system asks your password in a dialog, VMware's paru given it too; agros-personal says
# what to do without the drive, and its save overwrites its own leftover file without asking)
grep -q 'askpass" "Your password, to install apps for the whole computer"' "$here/.local/bin/agros-welcome" &&
    grep -qF 'paru -S --needed --noconfirm --skipreview ${SUDO_ASKPASS:+--sudoflags -A}' "$here/.local/bin/agros-welcome" ||
    fail "agros-welcome --system can't get a password with no terminal"
out=$(cd "$t" && bash -c ". '$here/.local/bin/agros-personal'; personal_sign_in" </dev/null 2>&1) && fail "signing in with no terminal said done"
[[ $out == "Plug in the pen drive with your accounts and try again"* ]] || fail "no terminal and no drive not said: $out"
grep -qF -- '--yes -o "$drive/$PERSONAL_FILE.new"' "$here/.local/bin/agros-personal" || fail "a leftover .new asks gpg's overwrite question with no terminal"
# The manual: in agros-scripts, linked into each home where the page reads it; each chapter a title
grep -qF 'cp -R --no-preserve=ownership manual "$pkgdir/usr/lib/agros/share/agros-manual"' "$here/packages/agros-scripts/PKGBUILD" ||
    fail "the manual isn't installed for Settings' Manual page"
grep -q 'local/share/agros-manual' "$ov/AgrosManual.qml" || fail "the Manual page reads another folder"
for m in "$here"/manual/[0-9][0-9]-*.md; do [[ $(head -1 "$m") == "# "?* ]] || fail "${m##*/} has no title on its first line"; done
# ...and the first login's notifications say where it is
grep -q "The AgrOS manual is in Settings → Manual" "$here/.local/bin/agros-welcome" || fail "the welcome notification doesn't mention the manual"
echo "ok agros-launchers"

#!/usr/bin/env bash
# The shutdown splash upright on rotated screens (agros-boot's shutdown-splash): at shutdown, with AgrOS's splash set,
# the theme agros-shutdown in /run/plymouth/themes, each screen's turn from the newest screens file a desktop wrote
# (Hyprland's transform 1, 2, 3 as Plymouth angles; normal and flipped ones not turned), the titles in the system's
# language, CachyOS's spinner frames counted; and a plymouthd.conf with that theme, Plymouth's other settings kept,
# which Plymouth's shutdown units read (their drop-in, installed for each, from where the service writes it). Another
# splash set: nothing made, so Plymouth's own shows
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
b=$here/packages/agros-boot
r=$t/root
mkdir -p "$r/etc/plymouth" "$r/home/a/.local/state/agros" "$r/home/b/.local/state/agros" \
    "$r/usr/share/plymouth/themes/cachyos-bootanimation"
printf '[Daemon]\nTheme=cachyos-bootanimation-fast\nShowDelay=0\n' >"$r/etc/plymouth/plymouthd.conf"
echo 'LANG=de_DE.UTF-8' >"$r/etc/locale.conf"
for f in 00 01 02; do : >"$r/usr/share/plymouth/themes/cachyos-bootanimation/throbber-$f.png"; done
# (b's the newest: a's left out)
printf '1920 1080 1\n' >"$r/home/a/.local/state/agros/screens"
touch -d 2000-01-01 "$r/home/a/.local/state/agros/screens"
printf '2560 1440 0\n1920 1080 3\n1080 1920 2\n1280 1024 5\nbroken line\n' >"$r/home/b/.local/state/agros/screens"
run() { AGROS_ROOT=$r python3 "$b/shutdown-splash"; }
run
th=$r/run/plymouth/themes/agros-shutdown s=$th/agros-shutdown.script
[[ -f $s && -f $th/agros-shutdown.plymouth ]] || fail "no theme made: $(find "$r/run" 2>&1)"
grep -qx 'ModuleName=script' "$th/agros-shutdown.plymouth" &&
    grep -qx 'ScriptFile=/run/plymouth/themes/agros-shutdown/agros-shutdown.script' "$th/agros-shutdown.plymouth" &&
    grep -qx 'ImageDir=/usr/share/plymouth/themes/cachyos-bootanimation' "$th/agros-shutdown.plymouth" ||
    fail "the theme file doesn't point at its script and CachyOS's pictures: $(cat "$th/agros-shutdown.plymouth")"
turns=$(grep -o 'turn\[turns\]\.w = [0-9]*; turn\[turns\]\.h = [0-9]*; turn\[turns\]\.a = [^;]*;' "$s")
[[ $turns == $'turn[turns].w = 1920; turn[turns].h = 1080; turn[turns].a = Math.Pi / 2;\nturn[turns].w = 1080; turn[turns].h = 1920; turn[turns].a = Math.Pi;' ]] ||
    fail "the screens' turns not the newest file's, as Plymouth angles (transform 3 a quarter right, 2 half): $turns"
grep -qF 'title_text = "Neustart..."; else title_text = "Wird heruntergefahren...";' "$s" || fail "the titles not in the system's language: $(grep title_text "$s")"
grep -qx 'frames = 3;' "$s" || fail "CachyOS's spinner frames not counted: $(grep '^frames' "$s")"
# The update install's progress at shutdown (plymouth display-message) shown just below the spinner on each screen,
# turned with it, in CachyOS's theme's message font, and hidden again: this theme replaced that one, which shows them,
# and said only its title while updates went in
grep -qx 'Plymouth.SetDisplayMessageFunction(show_message);' "$s" && grep -qx 'Plymouth.SetHideMessageFunction(hide_message);' "$s" &&
    grep -qF 'place(head[i].message, message_image, i, spinner_height / 2 + 16 + message_image.GetHeight() / 2);' "$s" &&
    grep -qF 'message_image = Image.Text(text, 1, 1, 1, 1, "Inter 12");' "$s" &&
    grep -qF 'place(head[i].title, title_image, i, head[i].uh * 0.382 - head[i].uh / 2);' "$s" ||
    fail "the update install's messages not shown on the shutdown splash: $(grep -n 'Message\|place(' "$s")"
# (every function the script calls is defined before the line that first calls it: Plymouth runs it top to bottom)
for f in place turned angle_for set_up look refresh show_message hide_message; do
    read -r def use < <(awk -v f="$f" '$0 ~ "^fun " f "[(]" && !d { d = NR }
        $0 !~ "^fun " && $0 ~ "(^|[^a-z_])" f "[(]" && !u { u = NR } END { print d + 0, u + 0 }' "$s")
    ((def && (!use || def < use))) || fail "$f used (line $use) before it's defined (line $def)"
done
# (a screen that comes up after Plymouth starts, amdgpu's HDMI: looked for at every step, and set up as the first ones;
# one Plymouth took away and added again, back at the picture's origin, where none is put: set up again)
grep -qx 'Plymouth.SetRefreshFunction(refresh);' "$s" && [[ $(sed -n '/^fun refresh()/,/^}/p' "$s" | sed -n 2p) == '    look();' ]] &&
    grep -qF 'if (i >= heads || head[i].w != Window.GetWidth(i) || head[i].h != Window.GetHeight(i) || Window.GetX(i) != head[i].ox)' "$s" &&
    grep -qF 'ox = (i + 1) * 100000;' "$s" ||
    fail "a screen that comes up after Plymouth starts isn't set up: $(grep -n 'look\|set_up' "$s")"
conf=$r/run/agros-shutdown-splash/plymouthd.conf
[[ $(cat "$conf") == $'[Daemon]\nTheme=agros-shutdown\nShowDelay=0' ]] || fail "Plymouth's settings not kept with the theme: $(cat "$conf")"
# (another user's "screens" a link to /dev/zero, a FIFO, a dangling link: passed over, not read as root till memory ran
# out or the splash hung; b's still the one)
mkdir -p "$r/home/c/.local/state/agros" "$r/home/d/.local/state/agros" "$r/home/e/.local/state/agros"
ln -s /dev/zero "$r/home/c/.local/state/agros/screens"; mkfifo "$r/home/d/.local/state/agros/screens"
ln -s "$r/nowhere" "$r/home/e/.local/state/agros/screens"
rm -rf "${r:?}/run"; timeout 10 env AGROS_ROOT="$r" python3 "$b/shutdown-splash" || fail "a user's screens file not a plain one: the splash failed or hung"
[[ $(grep -o 'turn\[turns\]\.w = [0-9]*; turn\[turns\]\.h = [0-9]*; turn\[turns\]\.a = [^;]*;' "$s") == "$turns" ]] ||
    fail "a user's screens file not a plain one: the turns not b's"
# No screens file: nothing turned, the splash still made
rm -rf "${r:?}/run" "${r:?}/home"
run
[[ -f $s ]] && ! grep -q 'turn\[turns\]\.w' "$s" || fail "with no screens file: no theme, or a screen turned"
# Another splash set (chosen, or AMD's): nothing made
rm -rf "${r:?}/run"
printf '[Daemon]\nTheme=cachyos\n' >"$r/etc/plymouth/plymouthd.conf"
run
[[ ! -e $r/run ]] || fail "a shutdown splash made over another splash: $(find "$r/run")"
# The packaging: Plymouth's four shutdown units read the service's settings, from where it writes them; it runs before
# them; installed and enabled
dropin=$(grep -o 'BindReadOnlyPaths=.*' "$b/plymouth-shutdown.conf")
[[ $dropin == 'BindReadOnlyPaths=-/run/agros-shutdown-splash/plymouthd.conf:/etc/plymouth/plymouthd.conf' ]] ||
    fail "the drop-in doesn't read the service's settings over /etc's (or isn't optional): $dropin"
grep -q 'plymouth-$_unit.service.d/agros-shutdown-splash.conf' "$b/PKGBUILD" && grep -q 'for _unit in poweroff reboot halt kexec' "$b/PKGBUILD" ||
    fail "the drop-in not installed for each of Plymouth's shutdown units"
grep -qx 'Before=plymouth-poweroff.service plymouth-reboot.service plymouth-halt.service plymouth-kexec.service' "$b/agros-shutdown-splash.service" &&
    grep -qx 'DefaultDependencies=no' "$b/agros-shutdown-splash.service" || fail "the service doesn't run before Plymouth's shutdown units"
[[ $(grep -c 'agros-shutdown-splash.service' "$b/agros-boot.install") == 3 ]] || fail "the service not enabled at install and upgrade, disabled at removal"
echo "ok shutdown-splash"

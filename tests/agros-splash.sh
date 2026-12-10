#!/usr/bin/env bash
# AgrOS's boot splash (packages/agros-splash): its frames (60, one size, a 2 s loop, small) and splash-theme in a
# throwaway root (AGROS_ROOT) with the boot tools as stand-ins: the theme file made beside the frames (two-step, titles
# in the system's language, the update and progress text where CachyOS's had them) with Plymouth's own dialog pictures
# copied in, and set; --update makes the boot images again only when it changed and is in use, and moves the CachyOS
# animation AgrOS set before to it (its folder gone); --remove puts Plymouth's default back, even when the boot images
# fail; on AMD without simpledrm Plymouth's plain bgrt instead, moved back once simpledrm is on. Its pacman hook runs
# before mkinitcpio's, and no CachyOS splash package is needed any more
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
p=$here/packages/agros-splash
r=$t/root
export AGROS_ROOT=$r
th=$r/usr/share/plymouth/themes dir=$r/usr/share/plymouth/themes/agros
mkdir -p "$dir" "$th/spinner" "$t/bin" "$r/etc"

# The frames: throbber-00 ... throbber-59 (two-step plays a throbber's frames in 2 s, the shutdown splash at 30 a
# second), PNGs of one size, a few KB each, not all alike
python3 -I - "$p/frames" <<'P' || fail "the splash's frames aren't right (above)"
import glob, struct, sys
d = sys.argv[1]
names = sorted(glob.glob(f"{d}/throbber-*.png"))
want = [f"{d}/throbber-{i:02d}.png" for i in range(60)]
if names != want:
    sys.exit(f"FAIL: frames named {[n.rsplit('/', 1)[1] for n in names][:3]}..., {len(names)} of them, not throbber-00..59")
sizes, data = set(), set()
for n in names:
    b = open(n, "rb").read()
    if b[:8] != b"\x89PNG\r\n\x1a\n" or b[12:16] != b"IHDR":
        sys.exit(f"FAIL: {n} isn't a PNG")
    sizes.add(struct.unpack(">II", b[16:24]))
    if len(b) > 12000:
        sys.exit(f"FAIL: {n} is {len(b)} bytes: every boot image carries 60 of them")
    data.add(b)
if len(sizes) != 1:
    sys.exit(f"FAIL: frames of different sizes (the logo would jump): {sizes}")
w, h = sizes.pop()
if not (300 <= w <= 500 and 80 <= h <= 160):
    sys.exit(f"FAIL: frames {w}x{h}, not the logo and name at about its own size")
if len(data) < 20:
    sys.exit(f"FAIL: only {len(data)} different frames: not the animation")
P
cp "$p"/frames/throbber-*.png "$dir/"
for x in entry bullet lock capslock keyboard keymap-render; do echo "plymouth's $x" >"$th/spinner/$x.png"; done

calls() { cat "$t/calls" 2>/dev/null; }
printf '#!/bin/sh\necho "mkinitcpio $*" >>%s/calls\nexit ${MKINITCPIO_RC:-0}\n' "$t" >"$t/bin/mkinitcpio"
cat >"$t/bin/plymouth-set-default-theme" <<EOF
#!/bin/sh
case \$1 in "") cat "$t/theme" ;; -r) echo bgrt >"$t/theme" ;; *) echo "\$1" >"$t/theme" ;; esac
EOF
chmod +x "$t/bin/"*
# (only these of the system's tools: no real mkinitcpio, chwd or plymouth-set-default-theme found)
mkdir "$t/sys"
for x in bash sh env sed grep cat cp rm mkdir mv chmod ls head sha256sum; do ln -s "$(command -v "$x")" "$t/sys/$x"; done
export PATH=$t/bin:$t/sys
st() { "$p/splash-theme" "$@"; }
f=$dir/agros.plymouth

# Made and set: two-step on AgrOS's frames, no closing animation, titles in Portuguese, the update/progress text, the
# dialog's pictures copies (not links: the boot image's copy of the theme keeps a link without its file)
echo 'LANG=pt_PT.UTF-8' >"$r/etc/locale.conf"
echo bgrt >"$t/theme"; rm -f "$t/calls"
st >/dev/null
for l in 'ModuleName=two-step' 'ImageDir=/usr/share/plymouth/themes/agros' 'UseEndAnimation=false' '_Title=A encerrar...' \
    '_Title=A reiniciar...' 'MessageBelowAnimation=true' 'UseProgressBar=true' 'ProgressBarShowPercentComplete=true' \
    '_SubTitle=Do not turn off your computer' 'BackgroundStartColor=0x000000' 'TitleFont=Noto Sans Medium 26'; do
    grep -qxF "$l" "$f" || fail "the theme file lacks $l: $(cat "$f")"
done
[[ $(sed -n '/^\[boot-up\]$/,/^\[/p' "$f") == *UseEndAnimation=false* ]] || fail "the boot's closing animation not off"
for x in entry bullet lock capslock keyboard keymap-render; do
    [[ -f $dir/$x.png && ! -L $dir/$x.png && $(cat "$dir/$x.png") == "plymouth's $x" ]] || fail "Plymouth's $x.png not copied in"
done
compgen -G "$dir/*.new" >/dev/null && fail "a copy left beside the theme's files: $(ls "$dir"/*.new)"
[[ $(cat "$t/theme") == agros && $(calls) == "mkinitcpio -P" ]] || fail "not set, or no boot images: theme $(cat "$t/theme"), $(calls)"
# --update: unchanged, nothing; changed and in use, the boot images; not in use, made again but not set nor built
rm -f "$t/calls"; st --update; [[ -z $(calls) ]] || fail "--update unchanged made the boot images"
echo 'LANG=de_DE.UTF-8' >"$r/etc/locale.conf"
st --update; [[ $(calls) == "mkinitcpio -P" ]] || fail "--update changed and in use: no boot images"
echo 'changed' >"$th/spinner/lock.png"; rm -f "$t/calls"
st --update; [[ $(calls) == "mkinitcpio -P" && $(cat "$dir/lock.png") == changed ]] ||
    fail "a Plymouth update's dialog pictures not in the boot images: $(calls)"
echo bgrt >"$t/theme"; echo 'LANG=fr_FR.UTF-8' >"$r/etc/locale.conf"; rm -f "$t/calls"
st --update; [[ -z $(calls) && $(cat "$t/theme") == bgrt ]] || fail "--update not in use: set, or made the boot images"
grep -q 'Arrêt' "$f" || fail "--update didn't make the theme again"
# The CachyOS animation AgrOS made and set before (cachyos-bootanimation-fast): moved to AgrOS's at the update, its
# folder gone once it's no longer set
legacy=$th/cachyos-bootanimation-fast
mkdir -p "$legacy" && : >"$legacy/cachyos-bootanimation-fast.plymouth"
echo cachyos-bootanimation-fast >"$t/theme"; rm -f "$t/calls"
st --update >/dev/null && [[ $(cat "$t/theme") == agros && $(calls) == "mkinitcpio -P" && ! -e $legacy ]] ||
    fail "the old CachyOS splash not moved to AgrOS's: theme $(cat "$t/theme"), $(calls), $(ls "$legacy" 2>&1)"
# --remove: Plymouth's default back, its files gone (the frames are pacman's), the failure of the boot images its status
rc=0; MKINITCPIO_RC=1 st --remove >/dev/null || rc=$?
((rc == 1)) && [[ $(cat "$t/theme") == bgrt && ! -e $f && ! -e $dir/lock.png && -f $dir/throbber-00.png ]] ||
    fail "--remove with the boot images failing: exit $rc, theme $(cat "$t/theme"), $(ls "$dir" | head -3)"
rm -f "$t/calls"; st --remove && [[ -z $(calls) ]] || fail "--remove, not in use: $(calls)"
# --no-initramfs (agros-boot's install scripts, the hooks: mkinitcpio's hook makes them after the transaction)
st --no-initramfs >/dev/null && [[ $(cat "$t/theme") == agros && -z $(calls) ]] ||
    fail "--no-initramfs: theme $(cat "$t/theme"), calls $(calls)"
st --remove --no-initramfs && [[ $(cat "$t/theme") == bgrt && -z $(calls) ]] || fail "--remove --no-initramfs: $(calls)"
# No frames (agros-splash not there): said, nothing set
mkdir "$t/frames" && mv "$dir"/throbber-*.png "$t/frames/"
[[ $(st) == "No AgrOS splash frames"* && $(cat "$t/theme") == bgrt ]] || fail "no frames, yet set"
mv "$t/frames"/* "$dir/"

# An AMD GPU (chwd --check amd, as CachyOS's installer asks; without chwd, an AMD card in sysfs) without simpledrm:
# Plymouth's plain splash (bgrt) kept, AgrOS's or the old CachyOS one moved to it
printf '#!/bin/sh\n[ "$*" = "--check amd" ]\n' >"$t/bin/chwd" && chmod +x "$t/bin/chwd"
echo bgrt >"$t/theme"; rm -f "$t/calls"
st >/dev/null && [[ $(cat "$t/theme") == bgrt && -z $(calls) ]] || fail "AMD: theme $(cat "$t/theme")"
echo agros >"$t/theme"
st --update >/dev/null && [[ $(cat "$t/theme") == bgrt && $(calls) == "mkinitcpio -P" ]] ||
    fail "AMD: AgrOS's animation not moved off: theme $(cat "$t/theme"), calls $(calls)"
mkdir -p "$legacy"; echo cachyos-bootanimation-fast >"$t/theme"
st --update --no-initramfs >/dev/null && [[ $(cat "$t/theme") == bgrt && ! -e $legacy ]] ||
    fail "AMD: the old CachyOS animation not moved off: theme $(cat "$t/theme")"
printf '#!/bin/sh\nexit 1\n' >"$t/bin/chwd"
st --no-initramfs >/dev/null && [[ $(cat "$t/theme") == agros ]] || fail "chwd: no AMD, yet not set"
rm "$t/bin/chwd"; mkdir -p "$r/sys/class/drm/card1/device" && echo 0x1002 >"$r/sys/class/drm/card1/device/vendor"
echo bgrt >"$t/theme"
st --no-initramfs >/dev/null && [[ $(cat "$t/theme") == bgrt ]] || fail "AMD in sysfs: theme $(cat "$t/theme")"
# ...with Plymouth on simpledrm (UseSimpledrm=1): AgrOS's on AMD too. A plain one (bgrt, or CachyOS's cachyos set
# before) moved back once at the next update; a plain one chosen after that kept
mkdir -p "$r/etc/plymouth" && printf '[Daemon]\nUseSimpledrm=1\nTheme=cachyos\n' >"$r/etc/plymouth/plymouthd.conf"
echo cachyos >"$t/theme"; rm -f "$t/calls" "$r/var/lib/agros/splash-amd-back"
st --update >/dev/null && [[ $(cat "$t/theme") == agros && $(calls) == "mkinitcpio -P" ]] ||
    fail "AMD with simpledrm: AgrOS's splash not back: theme $(cat "$t/theme"), calls $(calls)"
echo bgrt >"$t/theme"; rm -f "$t/calls"
st --update >/dev/null && [[ $(cat "$t/theme") == bgrt && -z $(calls) ]] ||
    fail "AMD with simpledrm: a plain splash chosen after the move not kept: theme $(cat "$t/theme")"

# The hook: after a Plymouth update (its dialog pictures) or agros-splash's own, --update without the boot images, run
# before mkinitcpio's own hook (which both updates start: files in usr/lib/initcpio), which then makes them once
hook=$p/85-agros-splash.hook
grep -qx 'Target = plymouth' "$hook" && grep -qx 'Target = agros-splash' "$hook" &&
    grep -qx 'Exec = /usr/lib/agros/splash-theme --update --no-initramfs' "$hook" || fail "the hook's trigger or command: $(cat "$hook")"
[[ ${hook##*/} < 90-mkinitcpio-install.hook ]] || fail "the hook runs after mkinitcpio's"
grep -qF 'install -Dm644 -t "$pkgdir/usr/share/libalpm/hooks" 85-agros-splash.hook' "$p/PKGBUILD" ||
    fail "the hook not installed under its name"
grep -q 'initcpio-trigger "$pkgdir/usr/lib/initcpio/agros-splash"' "$p/PKGBUILD" ||
    fail "agros-splash ships nothing mkinitcpio's hook watches: new frames never reach the boot images"
# No CachyOS splash package needed (the splash is AgrOS's; AMD's plain one Plymouth's own); agros-boot brings this one
! grep -q 'cachyos-plymouth' "$p/PKGBUILD" "$here/packages/agros-boot/PKGBUILD" || fail "a CachyOS splash package still a dependency"
grep -q "^depends=(.*'agros-splash'" "$here/packages/agros-boot/PKGBUILD" || fail "agros-boot doesn't bring agros-splash"
echo "ok agros-splash"

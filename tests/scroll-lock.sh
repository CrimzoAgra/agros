#!/usr/bin/env bash
# scroll-lock keymap: the system layout's keymap (localectl's 00-keyboard.conf, xkbcli) with Scroll Lock locking Mod3,
# its line after the last modifier_map, its path printed; made again only when the layout changed (the cache, as
# Hyprland runs it at every config load), none for a layout that uses level 5 (Mod3 is its shift there) or already maps
# Scroll Lock, none (nothing printed, nothing left half-made) when the result doesn't compile. scroll-lock sync: the
# light's state for Caelestia's badge
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/home" "$AGROS_ETC/X11/xorg.conf.d"
layout() {  # layout <layout> [<variant>]: localectl's file
    printf 'Section "InputClass"\n        Identifier "system-keyboard"\n        Option "XkbLayout" "%s"\n        Option "XkbVariant" "%s"\nEndSection\n' \
        "$1" "${2:-}" >"$AGROS_ETC/X11/xorg.conf.d/00-keyboard.conf"
}
# xkbcli: a keymap for the layout asked for (level 5 in "neo"'s, Scroll Lock already mapped in "sclk"'s); --keymap: it
# compiles, unless $t/broken is there. Each call noted
stub xkbcli "echo \"\$*\" >>$t/xkb-calls
[[ \$1 == compile-keymap ]] || exit 1
if [[ \$2 == --keymap ]]; then [[ ! -e $t/broken ]]; exit; fi
l=\$3
cat <<K
xkb_keymap {
xkb_keycodes \"evdev\" { <SCLK> = 78; };
xkb_symbols \"pc+\$l\" {
	key <LVL5>               {	[ ISO_Level5_Shift ] };
	key <AC01> { type= \"\$([[ \$l == neo ]] && echo EIGHT_LEVEL || echo ALPHABETIC)\", [ a, A ] };
	modifier_map Lock { <CAPS> };
	modifier_map Mod3 { <LVL5> };
	modifier_map Mod5 { <LVL3>\$([[ \$l == sclk ]] && echo ', <SCLK>') };
};
};
K"
run() { HOME=$t/home PATH=$t/bin:$PATH "$here/.local/bin/scroll-lock" "$@"; }
calls() { grep -c compile-keymap "$t/xkb-calls" 2>/dev/null || true; }
km=$t/home/.cache/scroll-lock/keymap.xkb

# Portuguese: made, Scroll Lock on Mod3 right after the last modifier_map, its path printed
layout pt
[[ $(run keymap) == "$km" ]] || fail "the keymap's path not printed"
grep -q 'xkb_symbols "pc+pt"' "$km" || fail "not the system layout's keymap: $(cat "$t/xkb-calls")"
[[ $(grep -A1 'modifier_map Mod5' "$km" | tail -1) == $'\tmodifier_map Mod3 { <SCLK> };' ]] ||
    fail "Scroll Lock not mapped after the last modifier_map: $(cat "$km")"
[[ $(grep -c '<SCLK> };' "$km") == 1 && ! -e $km.tmp ]] || fail "mapped twice, or its working copy left"
# ...again (the next config load): from the cache, xkbcli not run
n=$(calls)
[[ $(run keymap) == "$km" && $(calls) == "$n" ]] || fail "made again with nothing changed"
# ...the keymap gone meanwhile (a cache cleaned): made again
rm "$km"
[[ $(run keymap) == "$km" && -s $km ]] || fail "a keymap cleaned away not made again"

# Another layout: made again, for it
layout us intl
run keymap >/dev/null
grep -q 'xkb_symbols "pc+us"' "$km" && grep -q -- '--variant intl' "$t/xkb-calls" || fail "a layout changed, the keymap not made again"

# A layout using level 5 (Mod3 its shift): none, nothing printed; and that kept, xkbcli not run for it again
layout neo
[[ -z $(run keymap) ]] || fail "a keymap made for a layout using level 5"
n=$(calls)
[[ -z $(run keymap) && $(calls) == "$n" ]] || fail "a level 5 layout's 'none' not kept"
# ...Scroll Lock already mapped by the layout: none
layout sclk
[[ -z $(run keymap) ]] || fail "a keymap made for a layout that maps Scroll Lock already"

# The result doesn't compile: nothing printed, no working copy left, and tried again next time
layout de
touch "$t/broken"
[[ -z $(run keymap) && ! -e $km.tmp ]] || fail "a keymap that doesn't compile used, or left half-made"
rm "$t/broken"
[[ $(run keymap) == "$km" ]] && grep -q 'pc+de' "$km" || fail "not tried again once it compiles"

# No localectl layout: the default, us
rm "$AGROS_ETC/X11/xorg.conf.d/00-keyboard.conf"
run keymap >/dev/null
grep -q -- '--layout us ' "$t/xkb-calls" || fail "no layout set: not us"

# sync: the light's state (any keyboard's) for the badge
mkdir -p "$t/leds/input3::scrolllock" "$t/leds/input5::scrolllock"
echo 0 >"$t/leds/input3::scrolllock/brightness"
echo 1 >"$t/leds/input5::scrolllock/brightness"
sed "s|/sys/class/leds|$t/leds|" "$here/.local/bin/scroll-lock" >"$t/scroll-lock-sync"
bash "$t/scroll-lock-sync" sync
[[ $(cat "$XDG_RUNTIME_DIR/scroll-lock") == 1 ]] || fail "sync: a keyboard's light on not said"
echo 0 >"$t/leds/input5::scrolllock/brightness"
bash "$t/scroll-lock-sync" sync
[[ $(cat "$XDG_RUNTIME_DIR/scroll-lock") == 0 ]] || fail "sync: every light off not said"
ok_line scroll-lock

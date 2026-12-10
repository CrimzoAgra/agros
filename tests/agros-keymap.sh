#!/usr/bin/env bash
# agros-keymap, Settings' Keyboard rows: each layout keeps its own variant when a second layout is added, changed or
# removed, or the first one's variant or the options change (localectl was given an empty variant and wiped it);
# Alt+Shift added with a second layout unless a grp: switch is set; the variant list is the first layout's (localectl
# was asked for "pt,us"'s, which has none); the same layout again asks nothing (no password prompt)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$AGROS_ETC/X11/xorg.conf.d"
kb=$AGROS_ETC/X11/xorg.conf.d/00-keyboard.conf
# conf <layout> <variant> <options>: localectl's file
conf() {
    printf 'Section "InputClass"\n        Identifier "system-keyboard"\n        MatchIsKeyboard "on"\n        Option "XkbLayout" "%s"\n        Option "XkbModel" "pc105"\n        Option "XkbVariant" "%s"\n        Option "XkbOptions" "%s"\nEndSection\n' \
        "$1" "$2" "$3" >"$kb"
}
# localectl: each call noted; set-x11-keymap writes the file as systemd-localed does; variants known for "pt" only
stub localectl "echo \"\$*\" >>$t/calls
case \$1 in
set-x11-keymap)
    printf 'Section \"InputClass\"\n        Option \"XkbLayout\" \"%s\"\n        Option \"XkbModel\" \"%s\"\n        Option \"XkbVariant\" \"%s\"\n        Option \"XkbOptions\" \"%s\"\nEndSection\n' \"\$2\" \"\$3\" \"\$4\" \"\$5\" >$kb ;;
list-x11-keymap-variants) [[ \$2 == pt ]] && printf 'nodeadkeys\nmac\n' ;;
esac"
run() { PATH=$t/bin:$PATH "$here/.local/bin/agros-keymap" "$@"; }
field() { sed -n "s/.*\"Xkb$1\"[[:space:]]*\"\([^\"]*\)\".*/\1/p" "$kb"; }
now() { echo "$(field Layout)|$(field Variant)|$(field Options)"; }

conf pt nodeadkeys ""
[[ $(run get layout)/$(run get layout2)/$(run get variant) == pt//nodeadkeys ]] || fail "not read: $(run get layout)"
# A second layout: the first's variant kept, Alt+Shift added
run set2 us
[[ $(now) == "pt,us|nodeadkeys,|grp:alt_shift_toggle" ]] || fail "second layout added: $(now)"
[[ $(run get layout2)/$(run get variant) == us/nodeadkeys ]] || fail "read back: $(run get layout2)/$(run get variant)"
# The variants offered: pt's (the first layout's), not "pt,us"'s
[[ $(run variants) == $'\tNone\nnodeadkeys\nmac' ]] || fail "variants: $(run variants | tr '\n' ' ')"
# The variant changed with two layouts: one each
run variant mac
[[ $(now) == "pt,us|mac,|grp:alt_shift_toggle" ]] || fail "variant with two layouts: $(now)"
# The options changed: layouts and variants kept
run options "grp:alt_shift_toggle,caps:escape"
[[ $(now) == "pt,us|mac,|grp:alt_shift_toggle,caps:escape" ]] || fail "options: $(now)"
# The first layout changed: its variant cleared (another layout's), the second kept
run set es
[[ $(now) == "es,us||grp:alt_shift_toggle,caps:escape" ]] || fail "first layout changed: $(now)"
# A second layout with its own variant kept when the first changes; picking the same second again keeps it
conf "pt,us" "nodeadkeys,intl" "grp:win_space_toggle"
run set2 us
[[ $(now) == "pt,us|nodeadkeys,intl|grp:win_space_toggle" ]] || fail "same second layout again: $(now)"
run set fr
[[ $(now) == "fr,us|,intl|grp:win_space_toggle" ]] || fail "second's variant lost with the first changed: $(now)"
# Another second layout: none of the old one's variant; its own grp: switch kept, no Alt+Shift added
conf "pt,us" "nodeadkeys,intl" "grp:win_space_toggle"
run set2 de
[[ $(now) == "pt,de|nodeadkeys,|grp:win_space_toggle" ]] || fail "second layout changed: $(now)"
# The second removed: the first's variant kept
run set2 ""
[[ $(now) == "pt|nodeadkeys|grp:win_space_toggle" ]] || fail "second layout removed: $(now)"
# The same first layout again: localectl not asked (it asks for the password)
: >"$t/calls"
run set pt
[[ ! -s $t/calls ]] || fail "the same layout set again: $(cat "$t/calls")"
# No file (a fresh install before localectl ran): us, with the second
rm "$kb"
[[ -z $(run get layout) ]] || fail "a layout read from no file"
run set2 pt
[[ $(now) == "us,pt||grp:alt_shift_toggle" ]] || fail "second layout with no file: $(now)"
# The schema's Keyboard rows use it (no copy of the file's parsing of their own)
grep -q Xkb "$here/.local/share/dots-settings/schema.json" && fail "the schema parses 00-keyboard.conf itself"
echo "ok agros-keymap"

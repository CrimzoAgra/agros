#!/usr/bin/env bash
# spotify-tray: Spotify's tray menu entries ("Show Spotify", "Minimize to Tray") found whatever Spotify's language: by
# its own translations of them (its locales' .mo files), their accelerator marks (& and dbusmenu's _) left out, at any
# id its menu gives them (as its layout lists them). In English, Portuguese and French; one it doesn't have: not
# clicked, Spotify started instead (--show)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
home=$t/home
locales=$home/.local/share/flatpak/app/com.spotify.Client/current/active/files/extra/share/spotify/locales
mkdir -p "$locales"
# Spotify's translations, as its .mo files have them: the plain labels left in English, the ones with an accelerator
# translated
python3 -I - "$locales" <<'P'
import struct, sys
def mo(path, d):
    d = {"": "Content-Type: text/plain; charset=UTF-8\n", **d}
    keys = sorted(d)
    ids = strs = b""
    offs = []
    for k in keys:
        kb, vb = k.encode(), d[k].encode()
        offs.append((len(ids), len(kb), len(strs), len(vb)))
        ids += kb + b"\0"
        strs += vb + b"\0"
    n = len(keys)
    ko, vo = 28, 28 + n * 8
    io = vo + n * 8
    so = io + len(ids)
    out = struct.pack("<7I", 0x950412DE, 0, n, ko, vo, 0, 0)
    out += b"".join(struct.pack("<2I", l, io + a) for a, l, _, _ in offs)
    out += b"".join(struct.pack("<2I", l, so + a) for _, _, a, l in offs)
    open(path, "wb").write(out + ids + strs)
same = {"Show Spotify": "Show Spotify", "Minimize to Tray": "Minimize to Tray"}
mo(f"{sys.argv[1]}/pt-PT.mo", {**same, "&Show Spotify": "&Mostrar Spotify", "&Minimize to Tray": "&Minimizar para tabuleiro",
                                "Quit Spotify": "Sair do Spotify"})
mo(f"{sys.argv[1]}/fr.mo", {**same, "&Show Spotify": "&Afficher Spotify",
                            "&Minimize to Tray": "&Réduire dans la zone de notification"})
P
# busctl: the tray (Spotify's icon, its menu at /MenuBar) and its menu, $t/menu ("<id> <label>" a line), as GetLayout
# and GetProperty give it (busctl's JSON too); a click noted
stub busctl "args=\" \$* \"
case \$args in
*' RegisteredStatusNotifierItems '*) echo 'as 2 \":1.50/org/ayatana/NotificationItem/net_lutris_Lutris\" \":1.99/org/ayatana/NotificationItem/spotify_client\"' ;;
*' :1.99 /org/ayatana/NotificationItem/spotify_client org.kde.StatusNotifierItem Menu '*) echo 'o \"/MenuBar\"' ;;
*' :1.99 /MenuBar com.canonical.dbusmenu GetLayout '*)
    if [[ \$args == *' --json=short '* ]]; then
        jq -cRn '[inputs | capture(\"^(?<id>[0-9]+) (?<l>.*)\$\") | {type: \"(ia{sv}av)\", data: [(.id | tonumber), {label: {type: \"s\", data: .l}}, []]}]
            | {type: \"u(ia{sv}av)\", data: [7, [0, {\"children-display\": {type: \"s\", data: \"submenu\"}}, .]]}' <$t/menu
    else
        printf 'u(ia{sv}av) 7 0 1 \"children-display\" s \"submenu\" %s' \"\$(grep -c . $t/menu)\"
        while read -r id l; do printf ' (ia{sv}av) %s 1 \"label\" s \"%s\" 0' \"\$id\" \"\$l\"; done <$t/menu; echo
    fi ;;
*' :1.99 /MenuBar com.canonical.dbusmenu GetProperty is '*)
    id=\${args#* GetProperty is }; id=\${id%% *}
    l=\$(sed -n \"s/^\$id //p\" $t/menu)
    [[ -n \$l ]] || { echo 'Call failed: no such item' >&2; exit 1; }
    if [[ \$args == *' --json=short '* ]]; then jq -cn --arg l \"\$l\" '{type: \"v\", data: [{type: \"s\", data: \$l}]}'; else echo \"v s \\\"\$l\\\"\"; fi ;;
*' :1.99 /MenuBar com.canonical.dbusmenu Event isvu '*) id=\${args#* Event isvu }; echo \"clicked \${id%% *}\" >>$t/calls ;;
*) exit 1 ;;
esac"
stub hyprctl "case \$1 in eval) echo \"hyprctl \$2\" >>$t/calls ;; clients) echo '[{\"class\": \"Spotify\"}]' ;; esac"
stub flatpak "echo \"flatpak \$*\" >>$t/calls"
run() { rm -f "$t/calls"; HOME=$home PATH=$t/bin:$PATH timeout 60 "$here/.local/bin/spotify-tray" "$@" >/dev/null 2>&1 </dev/null; }
# (--show clicks in the background and returns at once: what it did, once it's done it, 10 s at most)
settled() { for _ in $(seq 100); do grep -qE '^(clicked|flatpak) ' "$t/calls" 2>/dev/null && return 0; sleep 0.1; done; return 1; }
menu() { printf '%s\n' "$@" >"$t/menu"; }

# Portuguese, dbusmenu's accelerator marks, ids its menu chose: minimised to the tray (its entry clicked), the silent
# rules off again, its window not brought back
menu '13 _Mostrar Spotify' '14 _Minimizar para tabuleiro' '15 Sair do Spotify'
run || fail "spotify-tray failed"
grep -qx 'clicked 14' "$t/calls" || fail "Portuguese: 'Minimizar para tabuleiro' not clicked: $(cat "$t/calls")"
grep -q 'spotify_silent_set(false)' "$t/calls" && ! grep -q 'spotify_show' "$t/calls" ||
    fail "Portuguese: the rules not turned off, or its window brought back: $(cat "$t/calls")"
# ...--show: its own Show entry, Spotify not started again
run --show
settled && grep -qx 'clicked 13' "$t/calls" && ! grep -q '^flatpak' "$t/calls" ||
    fail "Portuguese: 'Mostrar Spotify' not clicked: $(cat "$t/calls" 2>/dev/null)"

# French, with the & of Spotify's own translation, letters outside ASCII and ids past 20 (its layout's)
menu '727 &Afficher Spotify' '728 &Réduire dans la zone de notification'
run || fail "spotify-tray failed"
grep -qx 'clicked 728' "$t/calls" || fail "French: 'Réduire dans la zone de notification' not clicked: $(cat "$t/calls")"
run --show
settled && grep -qx 'clicked 727' "$t/calls" || fail "French: 'Afficher Spotify' not clicked: $(cat "$t/calls" 2>/dev/null)"

# English, its labels as they are; the whole label, not one in part ("Spotify", a title above them, isn't "Show Spotify")
menu '1 Spotify' '2 Show Spotify' '3 Minimize to Tray' '4 Quit'
run --show
settled && grep -qx 'clicked 2' "$t/calls" || fail "English: 'Show Spotify' not clicked (alone): $(cat "$t/calls" 2>/dev/null)"

# No Show entry (another app's words, a language Spotify has no translation for here): nothing clicked, Spotify started
menu '1 Sair do Spotify' '2 Exibir algo'
run --show
settled && ! grep -q '^clicked' "$t/calls" && grep -q '^flatpak run --user com.spotify.Client' "$t/calls" ||
    fail "an entry not Spotify's Show clicked, or Spotify not started: $(cat "$t/calls" 2>/dev/null)"
ok_line spotify-tray

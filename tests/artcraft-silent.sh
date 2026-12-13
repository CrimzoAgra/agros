#!/usr/bin/env bash
# artcraft-silent: ArtCraft started hidden; in a Hyprland session each ArtCraft window that opens (its Flatpak id or its
# .desktop's class) closed, other apps' windows left alone; outside one, started and done (no wait)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# shellcheck disable=SC2016  # (expanded by the stand-ins)
stub flatpak 'echo "flatpak $*" >>"'"$t"'/calls"'
# shellcheck disable=SC2016
stub hyprctl 'echo "hyprctl $*" >>"'"$t"'/calls"'

# Outside Hyprland: ArtCraft started with --hidden, then it ends at once
timeout 5 env -u HYPRLAND_INSTANCE_SIGNATURE PATH="$t/bin:$PATH" python3 "$here/.local/bin/artcraft-silent" ||
    fail "outside Hyprland: failed or waited"
for _ in $(seq 20); do [[ -s $t/calls ]] && break; sleep 0.1; done
grep -qx "flatpak run ai.storyteller.artcraft-launcher --hidden" "$t/calls" || fail "ArtCraft not started hidden: $(cat "$t/calls" 2>/dev/null)"

# In Hyprland: its event socket (a stand-in) sends three windows opening, split across reads, then closes
rm -f "$t/calls"
sock=$XDG_RUNTIME_DIR/hypr/sig/.socket2.sock
mkdir -p "${sock%/*}"
python3 -I - "$sock" <<'P' &
import socket, sys, time
s = socket.socket(socket.AF_UNIX); s.bind(sys.argv[1]); s.listen(1)
c, _ = s.accept()
c.sendall(b"activewindow>>kitty,x\nopenwindow>>aaa1,1,kitty,Terminal\nopenwindow>>bb")
time.sleep(0.2)
c.sendall(b"b2,2,ai.storyteller.artcraft-launcher,ArtCraft\nopenwindow>>ccc3,3,artcraft-launcher,ArtCraft, again\n")
time.sleep(1.5)
c.close()
P
on_exit "kill $! 2>/dev/null"
for _ in $(seq 50); do [[ -S $sock ]] && break; sleep 0.1; done
timeout 10 env HYPRLAND_INSTANCE_SIGNATURE=sig PATH="$t/bin:$PATH" python3 "$here/.local/bin/artcraft-silent" ||
    fail "in Hyprland: failed, or didn't end when the socket closed"
closes=$(grep '^hyprctl' "$t/calls" || true)
[[ $closes == *'address:0xbbb2'* && $closes == *'address:0xccc3'* ]] ||
    fail "an ArtCraft window (by its Flatpak id or its class) not closed: $closes"
[[ $closes != *'address:0xaaa1'* ]] || fail "another app's window closed: $closes"
[[ $(grep -c '^hyprctl dispatch hl.dsp.window.close' <<<"$closes") == 2 ]] || fail "not one close each: $closes"
echo "ok artcraft-silent"

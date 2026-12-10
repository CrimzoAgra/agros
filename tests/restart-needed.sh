#!/usr/bin/env bash
# restart-needed (Settings' Updates page, update-apps): the running kernel's modules gone (pacman replaced them), or a
# newer build of the same kernel beside them, is a new kernel; another kernel installed beside it (an LTS one) isn't;
# NVIDIA's loaded module another version than nvidia-utils is a new graphics driver; neither: nothing, exit 1. In a
# root of the test's own
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
r=$t/root
mkdir -p "$r/proc/sys/kernel" "$r/sys/module/nvidia"
echo 7.3.6-3-cachyos >"$r/proc/sys/kernel/osrelease"
kernel() { mkdir -p "$r/usr/lib/modules/$1" && echo "$2" >"$r/usr/lib/modules/$1/pkgbase" && : >"$r/usr/lib/modules/$1/vmlinuz"; }
kernel 7.3.6-3-cachyos linux-cachyos
kernel 6.18.65-1-cachyos-lts linux-cachyos-lts
stub pacman '[[ "$*" == "-Q nvidia-utils" && -n ${UTILS:-} ]] && echo "nvidia-utils $UTILS"'
need() { RESTART_NEEDED_ROOT=$r PATH=$t/bin:$PATH "$here/.local/bin/restart-needed"; }
out=$(need) && fail "a restart said needed with nothing new: $out"
[[ -z $out ]] || fail "said something with nothing new: $out"
kernel 7.3.7-1-cachyos linux-cachyos
[[ $(need) == "new kernel" ]] || fail "a newer build of the running kernel beside it not said: $(need)"
rm -r "$r/usr/lib/modules/7.3.6-3-cachyos"
[[ $(need) == "new kernel" ]] || fail "the running kernel's modules gone not said: $(need)"
rm -r "$r/usr/lib/modules/7.3.7-1-cachyos"; kernel 7.3.6-3-cachyos linux-cachyos
echo 580.95.05 >"$r/sys/module/nvidia/version"
UTILS=580.95.05-1 need >/dev/null && fail "the driver loaded, the same as installed, said as new"
[[ $(UTILS=580.105.08-2 need) == "new graphics driver" ]] || fail "a new NVIDIA driver not said: $(UTILS=580.105.08-2 need)"
rm -r "$r/usr/lib/modules/7.3.6-3-cachyos"
[[ $(UTILS=580.105.08-2 need) == "new kernel and graphics driver" ]] || fail "both not said: $(UTILS=580.105.08-2 need)"
echo "ok restart-needed"

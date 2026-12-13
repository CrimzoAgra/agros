#!/usr/bin/env bash
# soname-guard (a PreTransaction hook on every pacman run that takes away a library file: most updates, as a library's
# full-version file name goes with each release) reads the gated packages' ELF headers in batches, as soname-hold does,
# not one readelf per file: with AgrOS's 10 gated Hyprland packages that was 576 ms of every such pacman run against 56
# ms batched (measured 2026-12-13 on an AgrOS install)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/usr/lib"
export T=$t
for i in $(seq 1 20); do : >"$t/usr/lib/libhypr$i.so.1"; done
echo 'IgnorePkg = hyprland' >"$AGROS_GATE"
# shellcheck disable=SC2016  # (expanded by the stand-ins)
stub pacman 'case " $* " in *" -Ql"*" hyprland "*) ls "$T"/usr/lib/libhypr*.so.1 ;; esac; exit 0'
# shellcheck disable=SC2016
stub readelf 'echo x >>"$T/readelf.log"; exit 0'
printf '%s\n' usr/lib/libgone.so.1 | PATH=$t/bin:$PATH "$here/.local/bin/soname-guard" >/dev/null 2>&1 ||
    fail "refused a run no gated package's library goes in"
n=$(wc -l <"$t/readelf.log")
((n <= 2)) || fail "soname-guard ran readelf $n times for hyprland's 20 files (one per file, at every pacman run that takes a library away), not in batches"
echo "ok soname-guard-batched"

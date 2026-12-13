#!/usr/bin/env bash
# soname-hold reads a library's new provides with pacman -Si, which prints one block per repo that has the package
# (CachyOS's repos first, then Arch's: glibc, sndio...). pacman installs the first repo's; the provides of every block
# are read together, so an older build left in a later repo (Arch's extra, still libsndio.so=7) hides that the one
# installed (cachyos-extra-znver4's, libsndio.so=9) takes libsndio.so.7 away: libcava not held for, Caelestia not starting
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/bin" "$t/usr/lib"
: >"$t/usr/lib/libcava.so.1" && : >"$t/usr/lib/libsndio.so.7"
export SONAME_HOLD_LIBDIR=$t/usr/lib T=$t
# shellcheck disable=SC2016  # (expanded by the stand-ins)
cat >"$t/bin/pacman" <<'P'
#!/bin/bash
case " $* " in
    *" -Sl "*) echo 'agros libcava 1.0.0-1 [installed]' ;;
    *" -Qu "*) echo "sndio 1.10-1 -> 1.11-1" ;;
    *" -Ql -- "*) [[ " $* " == *" sndio "* ]] && echo "sndio $T/usr/lib/libsndio.so.7"
                  [[ " $* " == *" libcava "* ]] && echo "libcava $T/usr/lib/libcava.so.1"; true ;;
    *" -Si "*) [[ ${*: -1} == sndio ]] && printf '%s\n' 'Repository      : cachyos-extra-znver4' 'Version         : 1.11-1' \
        'Provides        : libsndio.so=9-64' 'Depends On      : glibc' '' 'Repository      : extra' 'Version         : 1.10-1' \
        'Provides        : libsndio.so=7-64' 'Depends On      : glibc' '' ;;
esac
exit 0
P
printf '#!/bin/sh\nfor f; do [ "${f##*/}" = libcava.so.1 ] && echo " 0x0000000000000001 (NEEDED)             Shared library: [libsndio.so.7]"; done\nexit 0\n' >"$t/bin/readelf"
chmod +x "$t/bin/pacman" "$t/bin/readelf"
o=$(PATH=$t/bin:$PATH "$here/.local/bin/soname-hold" "$t/pacman.conf")
[[ $o == "sndio libcava libsndio.so.7" ]] ||
    fail "sndio's update (the first repo's, libsndio.so=9) not held for libcava: a later repo's older block (libsndio.so=7) read with it: '$o'"
echo "ok soname-hold-first-repo"

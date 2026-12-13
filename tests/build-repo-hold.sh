#!/usr/bin/env bash
# ci/published.sh (build-repo.sh): a package that didn't build held back, the published one kept with its signature
# checked, and with the packages of the repo it needs (by name or what they provide), not those built here nor Arch's;
# a tampered copy refused, and so is one signed by another key, even one the keyring the build runs gpg with has (only
# AgrOS's public key counts, $keyring); none published: the build fails. A published repo here (file://), signed with a
# key of the test's own. hold_new swaps this run's new builds for the published ones, AgrOS's own too when
# AGROS_HOLD_OWN names them (agros-hyprbars with a Hyprland held back)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export GNUPGHOME=$t/gnupg
mkdir -m 700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-gen-key 'AgrOS test <test@agros.invalid>' default sign never >/dev/null 2>&1
key=$(gpg --list-secret-keys --with-colons 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
# (AgrOS's public key alone, as build-repo.sh makes it from ci/agros.asc; and another key in gpg's own keyring)
keyring=$t/agros.gpg
gpg --batch --quiet --export "$key" >"$keyring" 2>/dev/null
gpg --batch --quiet --passphrase '' --quick-gen-key 'Not AgrOS <other@agros.invalid>' default sign never >/dev/null 2>&1
other=$(gpg --list-secret-keys --with-colons other@agros.invalid 2>/dev/null | awk -F: '$1 == "fpr" { print $10; exit }')
pub=$t/pub out=$t/out work=$t/work
mkdir -p "$pub" "$out" "$work"
# pkg <dir> <name> <version> [<line>...]: a package (its .PKGINFO; "installed = " and "pkgbuild_sha256sum = " lines: its
# .BUILDINFO; "file = <path>": a file in it, a program (true's copy) under usr/bin), signed
pkg() {
    local d=$1 n=$2 v=$3 s p; s=$(mktemp -d); shift 3
    printf 'pkgname = %s\npkgver = %s\narch = x86_64\n' "$n" "$v" >"$s/.PKGINFO"
    printf '%s\n' "$@" | grep -Ev '^(installed|pkgbuild_sha256sum|file) = |^$' >>"$s/.PKGINFO" || true
    printf '%s\n' "$@" | grep -E '^(installed|pkgbuild_sha256sum) = ' >"$s/.BUILDINFO" || true
    for p in "$@"; do
        [[ $p == 'file = '* ]] || continue
        p=$s/${p#file = } && mkdir -p "${p%/*}"
        case $p in
            */usr/bin/*-tar) cp "$(type -P bsdtar)" "$p" ;;
            */usr/bin/*) cp "$(type -P true)" "$p" ;;
            *) : >"$p" ;;
        esac
    done
    # shellcheck disable=SC2046  # (no .BUILDINFO, no files: not in the package)
    bsdtar -cf "$d/$n-$v-x86_64.pkg.tar.zst" --zstd -C "$s" .PKGINFO $([[ -s $s/.BUILDINFO ]] && echo .BUILDINFO) \
        $([[ -d $s/usr ]] && echo usr)
    gpg --batch --quiet -u "${SIGNER:-$key}" --detach-sign "$d/$n-$v-x86_64.pkg.tar.zst" 2>/dev/null
    rm -rf "$s"
}
pkg "$pub" app 1-1 'depend = libx>=2' 'depend = glibc' 'depend = built-dep'
pkg "$pub" libx 2-1 'depend = libdeep'
pkg "$pub" libdeep 1-1
pkg "$pub" built-dep 1-1
pkg "$pub" quickshell-git 0.3-1.1 'provides = quickshell=0.3'
pkg "$pub" lonely 1-1
pkg "$pub" agros-hyprbars 0.57.2.r3.abc-1 'depend = hyprland>=0.57.0'
SIGNER=$other pkg "$pub" stranger 1-1
# (for reused: heavy, built from $t/heavy/PKGBUILD with libq 5-1: a program that needs libc.so.6, one that needs bsdtar's
# libraries, a Python 3.11 module)
mkdir -p "$t/heavy" && echo 'pkgname=heavy' >"$t/heavy/PKGBUILD"
pkg "$pub" heavy 2-1 'depend = libq>=5' 'installed = libq-5-1-x86_64' 'file = usr/bin/heavy' 'file = usr/bin/heavy-tar' \
    'file = usr/lib/python3.11/heavy.py' "pkgbuild_sha256sum = $(sha256sum <"$t/heavy/PKGBUILD" | cut -d' ' -f1)"
# (and relab, published relabelled as its own release, 2-1.1: keep_published's rebuild for a new library)
mkdir -p "$t/relab" && echo 'pkgname=relab' >"$t/relab/PKGBUILD"
pkg "$pub" relab 2-1.1 'file = usr/bin/relab' "pkgbuild_sha256sum = $(sha256sum <"$t/relab/PKGBUILD" | cut -d' ' -f1)"
# (one that provides more than a pipe holds: found by its name all the same, published or here. Under pipefail a
# grep -q stopping at the name failed the search, its provides cut off: quickshell-git and Calamares never found)
mapfile -t many < <(seq -f 'provides = p%g' 1 20000)
pkg "$pub" bigprov 1-1 "${many[@]}"
repo-add -q "$pub/agros.db.tar.gz" "$pub"/*.pkg.tar.zst 2>/dev/null
cp --remove-destination "$pub/agros.db.tar.gz" "$pub/agros.db"
gpg --batch --quiet -u "$key" --detach-sign "$pub/agros.db"
# (built here: a newer built-dep)
pkg "$out" built-dep 2-1
export AGROS_PUBLISHED=file://$pub
# (curl itself, but only the current copy asked for, a ?t= query past Pages' CDN's: without one, a failure)
real=$(type -P curl)
mkdir "$t/curl"
printf '#!/bin/bash\nfor a; do [[ $a != file://* || $a == *"?t="[0-9]* ]] || exit 22; done\nexec %q "$@"\n' "$real" >"$t/curl/curl"
chmod +x "$t/curl/curl"
export PATH=$t/curl:$PATH
asb() { "$@"; }
chown() { :; }  # (the builder account, CI's)
held=()
# shellcheck source=../ci/published.sh
. "$here/ci/published.sh"
pub_db >/dev/null && pub_desc bigprov >/dev/null || fail "a published package that provides much not found by its name"
mkdir -p "$t/o2" && cp "$pub"/bigprov-1-1-x86_64.pkg.tar.zst "$t/o2/"
(out=$t/o2; out_has bigprov) || fail "a package here that provides much not found by its name"
carry_over app >/dev/null || fail "a held package not kept from the published repo"
got=$(cd "$out" && ls ./*.pkg.tar.zst | sed 's|^\./||' | paste -sd' ')
[[ $got == "app-1-1-x86_64.pkg.tar.zst built-dep-2-1-x86_64.pkg.tar.zst libdeep-1-1-x86_64.pkg.tar.zst libx-2-1-x86_64.pkg.tar.zst" ]] ||
    fail "not the held package with the repo's packages it needs (and not the one built here): $got"
for f in app libx libdeep; do [[ -s $(ls "$out/$f"-*.sig) ]] || fail "$f kept without its signature"; done
carry_over quickshell >/dev/null && [[ -e $out/quickshell-git-0.3-1.1-x86_64.pkg.tar.zst ]] ||
    fail "a package found by what it provides not kept"
# A published copy that doesn't match its signature: refused, not left in the repo
printf 'x' >>"$pub/lonely-1-1-x86_64.pkg.tar.zst"
carry_over lonely >/dev/null && fail "a tampered published package kept"
[[ ! -e $out/lonely-1-1-x86_64.pkg.tar.zst ]] || fail "a tampered published package left in the repo"
# ...and one signed by another key (one gpg itself would call good: it has that key)
gpg --batch --verify "$pub/stranger-1-1-x86_64.pkg.tar.zst.sig" "$pub/stranger-1-1-x86_64.pkg.tar.zst" 2>/dev/null || fail "test setup: the other key's signature not good to gpg"
carry_over stranger >/dev/null && fail "a published package signed by another key kept"
[[ ! -e $out/stranger-1-1-x86_64.pkg.tar.zst ]] || fail "a published package signed by another key left in the repo"
# hold: said ("<name>: <why>"); none published: the build stops
grep -qx "app: it didn't build" <<<"$(hold app "it didn't build" >/dev/null; printf '%s\n' "${held[@]}")" ||
    fail "a hold not said: $(hold app x 2>&1)"
(hold nosuch "it didn't build" >/dev/null) && fail "a package with none published to keep didn't stop the build"
# hold_new (the tests found this run's new AUR builds broke them): each new build swapped for the published one, the
# published files and AgrOS's own left as they are, one never published left out
rm -f "${out:?}"/*
cp "$pub/libdeep-1-1-x86_64.pkg.tar.zst"* "$out/"  # (kept as published by the build)
pkg "$out" libx 3-1 'depend = libdeep'
pkg "$out" agros-system r9-1
pkg "$out" agros-hyprbars 0.58.0.r3.abc-1 'depend = hyprland>=0.58.0'
pkg "$out" brand-new 1-1
held=()
hold_new "broke the tests" >/dev/null
got=$(cd "$out" && ls ./*.pkg.tar.zst | sed 's|^\./||' | paste -sd' ')
[[ $got == "agros-hyprbars-0.58.0.r3.abc-1-x86_64.pkg.tar.zst agros-system-r9-1-x86_64.pkg.tar.zst libdeep-1-1-x86_64.pkg.tar.zst libx-2-1-x86_64.pkg.tar.zst" ]] ||
    fail "this run's new builds not swapped for the published ones: $got"
[[ $(printf '%s\n' "${held[@]}" | sort | paste -sd,) == "brand-new: broke the tests,libx: broke the tests" ]] ||
    fail "the held ones not said: ${held[*]}"
# ...and AgrOS's own too when AGROS_HOLD_OWN names them (agros-hyprbars, built for an Arch Hyprland the tests held
# back: the published one, built for the approved Hyprland, kept), no other of AgrOS's own
held=()
AGROS_HOLD_OWN=agros-hyprbars hold_new "held while an Arch update breaks the tests" >/dev/null
got=$(cd "$out" && ls ./agros-*.pkg.tar.zst | sed 's|^\./||' | paste -sd' ')
[[ $got == "agros-hyprbars-0.57.2.r3.abc-1-x86_64.pkg.tar.zst agros-system-r9-1-x86_64.pkg.tar.zst" ]] &&
    [[ -e $out/agros-hyprbars-0.57.2.r3.abc-1-x86_64.pkg.tar.zst.sig ]] ||
    fail "agros-hyprbars not held with the Hyprland held back: $got"
[[ $(printf '%s\n' "${held[@]}") == "agros-hyprbars: held while an Arch update breaks the tests" ]] ||
    fail "agros-hyprbars held, not said: ${held[*]}"
# ...and with AGROS_HOLD_ONLY ("<name>: <why>" lines: the new build that broke the tests, one a new install fails with),
# only those, AgrOS's own too, each with its why; the other new builds left to go out
rm -f "${out:?}"/*
cp "$pub/libdeep-1-1-x86_64.pkg.tar.zst"* "$out/"
pkg "$out" libx 3-1 'depend = libdeep'
pkg "$out" built-dep 2-1
pkg "$out" agros-hyprbars 0.58.0.r3.abc-1
pkg "$out" agros-system r9-1
held=()
AGROS_HOLD_ONLY=$'libx: its new build fails lutris\nagros-hyprbars: a new install fails with it\nnosuch: x' hold_new "broke the tests" >/dev/null
got=$(cd "$out" && ls ./*.pkg.tar.zst | sed 's|^\./||' | paste -sd' ')
[[ $got == "agros-hyprbars-0.57.2.r3.abc-1-x86_64.pkg.tar.zst agros-system-r9-1-x86_64.pkg.tar.zst built-dep-2-1-x86_64.pkg.tar.zst libdeep-1-1-x86_64.pkg.tar.zst libx-2-1-x86_64.pkg.tar.zst" ]] ||
    fail "not only the new builds AGROS_HOLD_ONLY names held: $got"
[[ $(printf '%s\n' "${held[@]}" | sort | paste -sd,) == "agros-hyprbars: a new install fails with it,libx: its new build fails lutris" ]] ||
    fail "the ones AGROS_HOLD_ONLY names not said with their why: ${held[*]}"
# (a published one that can't be fetched, Pages down or its copy not checking out: stopped, not left out of the repo)
rm -f "${out:?}"/*
pkg "$out" libx 3-1 'depend = libdeep'
cp "$pub/libx-2-1-x86_64.pkg.tar.zst" "$t/libx.real" && printf 'x' >>"$pub/libx-2-1-x86_64.pkg.tar.zst"
(hold_new "broke the tests" >/dev/null) && fail "a published one that couldn't be fetched left out, the rest went on"
cp "$t/libx.real" "$pub/libx-2-1-x86_64.pkg.tar.zst"
# reused: the published package kept, not built, unless its rebuild would go out: its version or PKGBUILD changed, a
# library it needs gone from the repos, another Python (makepkg and pacman stand-ins: the version $REL gives, the
# library $GONE not in any repo's file list, the repos' Python at $PY; each file list search logged in $t/fcalls)
mkdir -p "$t/bin"
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ "$1" = --printsrcinfo ] && printf "pkgbase = %%s\\n\\tpkgver = 2\\n\\tpkgrel = %%s\\n\\npkgname = %%s\\n" "${NAME:-heavy}" "${REL:-1}" "${NAME:-heavy}"\nexit 0\n' >"$t/bin/makepkg"
# shellcheck disable=SC2016
cat >"$t/bin/pacman" <<P
#!/bin/bash
case \$1 in
    -Fy) exit 0 ;;
    -Fq) echo "\$*" >>$t/fcalls; [[ \$2 == "\${GONE:-}" ]] && exit 1; echo core/some ;;
    -F) echo "\$*" >>$t/fcalls; shift; [[ \$1 == --machinereadable ]] && shift; [[ \$1 == -- ]] && shift
        for l; do [[ \$l == "\${GONE:-}" ]] || printf '%s\0%s\0%s\0%s\n' core some 1-1 "usr/lib/\$l"; done ;;
    -Sp) [[ \$4 == python ]] && echo "\${PY:-3.11.9-1}" ;;
esac
exit 0
P
chmod +x "$t/bin/"*
heavy() { rm -f "$out"/heavy-*; (PATH=$t/bin:$PATH; reused "$t/heavy") >/dev/null; }
rm -f "$t/fcalls"
heavy && [[ -e $out/heavy-2-1-x86_64.pkg.tar.zst && -e $out/heavy-2-1-x86_64.pkg.tar.zst.sig ]] ||
    fail "an unchanged package not kept as published"
# (its libraries asked of pacman's file lists at once: one search reads them all, 3-4 s, and one a library took ~6
# minutes of every run over the AUR packages)
lib=$(readelf -d "$(type -P bsdtar)" | sed -n 's/.*(NEEDED).*\[\(libarchive[^]]*\)\].*/\1/p')
[[ -n $lib ]] || fail "test setup: bsdtar needs no libarchive"
[[ $(wc -l <"$t/fcalls") == 1 ]] && grep -qF "$lib" "$t/fcalls" ||
    fail "the libraries not asked of pacman at once: $(cat "$t/fcalls")"
GONE=$lib heavy && fail "kept though one of several libraries it needs is gone"
# (a newer libq alone: its rebuild would be thrown away, built_against the same, so not built: caelestia-shell and
# Calamares were, every run)
LIBQ=6-1 heavy || fail "built though only a dependency's version changed"
readelf -d "$(type -P true)" | grep 'NEEDED.*libc.so.6' >/dev/null || fail "test setup: true doesn't need libc.so.6"
GONE=libc.so.6 heavy && fail "kept though a library it needs is gone"
PY=3.12.1-1 heavy && fail "kept though Python changed"
REL=2 heavy && fail "kept though its version changed"
echo 'pkgname=heavy # new' >"$t/heavy/PKGBUILD"
heavy && fail "kept though its PKGBUILD changed"
[[ ! -e $out/heavy-2-1-x86_64.pkg.tar.zst ]] || fail "a package to build left in the repo as published"
# (published relabelled, 2-1.1, its .SRCINFO still 2-1: kept, not rebuilt every run to be relabelled and thrown away)
(PATH=$t/bin:$PATH; NAME=relab reused "$t/relab") >/dev/null && [[ -e $out/relab-2-1.1-x86_64.pkg.tar.zst ]] ||
    fail "a package published relabelled (2-1.1) not kept for its unchanged 2-1"
rm -f "$out"/relab-*
# (but one ci/republish.txt names, a wrong build: built, never kept and relabelled as if it were the rebuild)
mkdir -p "$t/rp/ci" && echo relab-2-1.1-x86_64.pkg.tar.zst >"$t/rp/ci/republish.txt"
# shellcheck disable=SC2034 # (root: read by reused)
(PATH=$t/bin:$PATH; root=$t/rp; NAME=relab reused "$t/relab") >/dev/null && fail "a published build ci/republish.txt names kept"
rm -f "$out"/relab-*
# The AUR packages CI holds unbuilt (AGROS_AUR_HELD, ci/aur-maintainers.sh's "<name> <base> <why>"): each base's
# build files fenced off (git's own rewrite of its AUR address, checked with git itself), each held one kept as
# published alone (what it needs is built or kept itself: one carried over too would sit beside its new build) and
# installed with no dependency checks, said why; one not held: 1, built; one held with none published: the build stops.
# And build-repo.sh does so for paru's list, Quickshell and caelestia-shell, before any of them is fetched
rm -f "${out:?}"/* "$t/calls"
mkdir -p "$t/home"
held_run() {
    (
        asb() { echo "$*" >>"$t/calls"; [[ $1 != git ]] || HOME=$t/home "$@"; }
        pacman() { echo "pacman $*" >>"$t/calls"; }
        AGROS_AUR_HELD=$'app app-base its AUR maintainers changed (a to b) on 2026-11-03: its last build kept until 2026-11-17\nnosuch nosuch gone from the AUR' \
            aur_fence
        "$@"
    )
}
o=$(held_run keep_held app) || fail "a held package not kept: $o"
[[ $o == *"app: its AUR maintainers changed (a to b) on 2026-11-03: its last build kept until 2026-11-17"* ]] || fail "why it's held not said: $o"
got=$(cd "$out" && ls | paste -sd' ')
[[ $got == "app-1-1-x86_64.pkg.tar.zst app-1-1-x86_64.pkg.tar.zst.sig" ]] || fail "not the held package kept alone, with its signature: $got"
grep -qxF "repo-add -q $out/agros.db.tar.gz $out/app-1-1-x86_64.pkg.tar.zst" "$t/calls" &&
    grep -qx 'pacman -Sdd --needed --noconfirm --asdeps app' "$t/calls" || fail "the kept one not installed for what needs it: $(cat "$t/calls")"
e=$(HOME=$t/home GIT_TERMINAL_PROMPT=0 git ls-remote https://aur.archlinux.org/app-base.git 2>&1) && fail "a held base's build files fetched"
[[ $e == *nonexistent/agros-held/app-base.git* ]] || fail "a held base's build files not fenced off: $e"
held_run keep_held libx >/dev/null && fail "a package not held kept unbuilt"
[[ ! -e $out/libx-2-1-x86_64.pkg.tar.zst ]] || fail "a package not held carried over"
held_run keep_held nosuch >/dev/null 2>&1 && fail "a held package with none published to keep didn't stop the build"
for l in 'aur_fence' 'keep_held quickshell-git || {' 'keep_held caelestia-shell || {' \
    'for p in "${aur[@]}"; do keep_held "$p" || left+=("$p"); done' '[[ -z ${aur_held[caelestia-shell]:-} ]] && aur_clone'; do
    grep -qF -- "$l" "$here/ci/build-repo.sh" || fail "build-repo.sh doesn't hold the AUR packages CI holds: no $l"
done
# aur_clone: an AUR clone that fails tried again, three times (the AUR's 5xx now and then held Quickshell as "AgrOS's
# fix didn't build"); still failing, said as that, and the hold then says so. build-repo.sh clones Quickshell and
# Caelestia with it (git's stand-in fails while $t/clonefails has lines left, one taken a try)
clone_run() {
    (
        asb() { echo "$*" >>"$t/calls"; [[ ! -s $t/clonefails ]] || { sed -i 1d "$t/clonefails"; return 1; }; mkdir -p "${*: -1}"; }
        AGROS_RETRY_WAIT=0 aur_clone "$@"
    )
}
rm -rf "$t/calls" "$t/qs"; printf 'x\nx\n' >"$t/clonefails"
clone_run quickshell-git "$t/qs" >/dev/null && [[ -d $t/qs ]] || fail "an AUR clone that failed twice not tried a third time"
[[ $(grep -cxF "git clone -q https://aur.archlinux.org/quickshell-git.git $t/qs" "$t/calls") == 3 ]] ||
    fail "not the AUR's address cloned, three times: $(cat "$t/calls")"
rm -rf "$t/calls" "$t/qs"; printf 'x\nx\nx\nx\n' >"$t/clonefails"
o=$(clone_run quickshell-git "$t/qs") && fail "an AUR clone that always failed read as fetched"
[[ $o == *"quickshell-git: its AUR build files couldn't be fetched"* && $(wc -l <"$t/calls") == 3 ]] ||
    fail "an AUR clone that always failed not said, or not tried three times: $o / $(cat "$t/calls")"
for l in 'aur_clone quickshell-git "$work/quickshell-git" || { why=$fetch_why; false; }' 'hold quickshell-git "$why"' \
    '[[ -d $work/caelestia-shell ]] || why=$fetch_why' 'hold caelestia-shell "$why"'; do
    grep -qF -- "$l" "$here/ci/build-repo.sh" || fail "build-repo.sh's hold doesn't say its AUR build files couldn't be fetched: no $l"
done
! grep -n 'asb git clone -q https://aur.archlinux.org/\(quickshell-git\|caelestia-shell\)' "$here/ci/build-repo.sh" ||
    fail "an AUR clone in build-repo.sh not tried again (aur_clone)"
# src_fetch: the sources a package's build files name (makepkg --verifysource, in its folder) tried again, three times
# (Quickshell's git server's 502 held it as "AgrOS's fix didn't build"); still failing, said as that, and the hold then
# says so. build-repo.sh fetches Quickshell's that way before its build (makepkg's stand-in fails while $t/srcfails has
# lines left, one taken a try)
src_run() {
    (
        asb() { echo "$PWD $*" >>"$t/calls"; [[ ! -s $t/srcfails ]] || { sed -i 1d "$t/srcfails"; return 1; }; }
        AGROS_RETRY_WAIT=0 src_fetch "$@"
    )
}
rm -rf "$t/calls" "$t/qs"; mkdir "$t/qs"; printf 'x\nx\n' >"$t/srcfails"
src_run quickshell-git "$t/qs" >/dev/null || fail "sources that failed twice not tried a third time"
[[ $(grep -cxF "$t/qs makepkg --verifysource --noconfirm" "$t/calls") == 3 ]] ||
    fail "not its sources fetched in its folder, three times: $(cat "$t/calls")"
rm -f "$t/calls"; printf 'x\nx\nx\nx\n' >"$t/srcfails"
o=$(src_run quickshell-git "$t/qs") && fail "sources that always failed read as fetched"
[[ $o == *"quickshell-git: its sources couldn't be downloaded"* && $(wc -l <"$t/calls") == 3 ]] ||
    fail "sources that always failed not said, or not tried three times: $o / $(cat "$t/calls")"
l='{ src_fetch quickshell-git "$work/quickshell-git" || { why=$src_why; false; }; } &&'
grep -qF -- "$l" "$here/ci/build-repo.sh" || fail "build-repo.sh's hold doesn't say Quickshell's sources couldn't be downloaded: no $l"
# aur_unchanged: paru's list cut to what changed. Each cloned where paru clones it; one reused keeps left out, it and
# what it needs (carried over) added to the repo here; one it doesn't keep, or whose clone fails, built. Nothing kept:
# the repo left alone. One built here that came over with a kept one taken out again, signature too. (git's and reused's
# stand-ins: those $KEEP names kept, with dep and buildme's published copy; noclone's clone fails, built though kept)
unchanged_run() {
    (
        asb() {
            echo "$*" >>"$t/calls"
            [[ $1 == git && ${*: -1} != */noclone ]] && mkdir -p "${*: -1}" && : >"${*: -1}/PKGBUILD"
            return 0
        }
        pacman() { echo "pacman $*" >>"$t/calls"; }
        reused() {
            [[ " $KEEP " == *" ${1##*/} "* ]] || return 1
            : >"$out/${1##*/}-1-1-x86_64.pkg.tar.zst"; : >"$out/${1##*/}-1-1-x86_64.pkg.tar.zst.sig"
            : >"$out/dep-1-1-x86_64.pkg.tar.zst"; : >"$out/buildme-0.9-1-x86_64.pkg.tar.zst"
            : >"$out/buildme-0.9-1-x86_64.pkg.tar.zst.sig"
        }
        aur=(keepme buildme noclone)
        AGROS_PARU_CLONE=$t/paru aur_unchanged >/dev/null
        echo "${aur[*]}"
    )
}
rm -f "${out:?}"/* "$t/calls"; rm -rf "$t/paru"
o=$(KEEP="keepme noclone" unchanged_run)
[[ $o == "buildme noclone" ]] || fail "paru's list not cut to the packages that changed: $o"
grep -qxF "repo-add -q $out/agros.db.tar.gz $out/dep-1-1-x86_64.pkg.tar.zst $out/keepme-1-1-x86_64.pkg.tar.zst" "$t/calls" &&
    grep -qx 'pacman -Sy --noconfirm' "$t/calls" || fail "the kept ones not added to the repo here: $(cat "$t/calls")"
[[ ! -e $out/buildme-0.9-1-x86_64.pkg.tar.zst && ! -e $out/buildme-0.9-1-x86_64.pkg.tar.zst.sig ]] ||
    fail "a package built here left beside it as published, carried over with a kept one: $(ls "$out")"
grep -qxF "git clone -q https://aur.archlinux.org/buildme.git $t/paru/buildme" "$t/calls" ||
    fail "not cloned where paru clones: $(cat "$t/calls")"
rm -f "${out:?}"/* "$t/calls"; rm -rf "$t/paru"
o=$(KEEP='' unchanged_run)
[[ $o == "keepme buildme noclone" ]] && ! grep -qE '^(repo-add|pacman)' "$t/calls" ||
    fail "nothing kept, yet the list cut or the repo changed: $o / $(cat "$t/calls")"
grep -qF -- '    aur_unchanged' "$here/ci/build-repo.sh" || fail "build-repo.sh builds the unchanged AUR packages (no aur_unchanged)"

# The AUR build files built are the ones the aur job checked (AGROS_AUR_PINS): one whose AUR HEAD moved since, held
# before anything's built (fenced); one built from another commit than its pin, swapped for the published one after
(
    rm -f "${out:?}"/*
    aur_held=() held=()
    # (git: the AUR's HEADs, $t/heads' "<base> <commit>"; a clone's, its .git/agros-head)
    git() {
        case $1 in
            ls-remote) local b=${2##*/}; awk -v b="${b%.git}" '$1 == b { print $2 "\tHEAD" }' "$t/heads" ;;
            -C) cat "$2/.git/agros-head" ;;
            config) echo "git $*" >>"$t/fence" ;;
        esac
    }
    a=$(printf a%.0s {1..40}) b=$(printf b%.0s {1..40}) c=$(printf c%.0s {1..40})
    printf '%s\n' "app $a" "lonely $a" >"$t/heads"
    export AGROS_AUR_PINS="app app $a
lonely lonely $b"
    aur_pins_check
    [[ -z ${aur_held[app]:-} ]] || fail "one whose AUR HEAD is its pin held: ${aur_held[app]}"
    [[ ${aur_held[lonely]:-} == "its AUR build files changed after CI checked who can push them"* ]] ||
        fail "one whose AUR HEAD moved since the check not held: ${aur_held[lonely]:-}"
    grep -qF "url.file:///nonexistent/agros-held/lonely.git.insteadOf" "$t/fence" || fail "the moved one not fenced off"
    # (built: app from a commit pushed during the build)
    mkdir -p "$t/paru/app/.git" && echo "$c" >"$t/paru/app/.git/agros-head"
    pkg "$out" app 9-1
    AGROS_PARU_CLONE=$t/paru aur_pins_verify >/dev/null
    [[ ! -e $out/app-9-1-x86_64.pkg.tar.zst && -e $out/app-1-1-x86_64.pkg.tar.zst ]] ||
        fail "one built from build files pushed after the check not swapped for the published one: $(ls "$out")"
    grep -q "^app: built from AUR build files pushed after" <<<"$(printf '%s\n' "${held[@]}")" || fail "the swap not said: ${held[*]}"
    # (its pin's commit: kept as built)
    rm -f "${out:?}"/*; held=(); echo "$a" >"$t/paru/app/.git/agros-head"; pkg "$out" app 9-1
    AGROS_PARU_CLONE=$t/paru aur_pins_verify >/dev/null
    [[ -e $out/app-9-1-x86_64.pkg.tar.zst && ${#held[@]} == 0 ]] || fail "one built from its pin's build files held: ${held[*]}"
) || exit 1
# A new AUR dependency (not in aur/packages.txt, never published): left out, what needs it held as published, said;
# the rest kept as built
(
    rm -f "${out:?}"/*; held=()
    root=$t/root; mkdir -p "$root/aur"; printf 'app\nbuilt-dep\n' >"$root/aur/packages.txt"
    pkg "$out" app 9-1 'depend = shiny-new>=1' 'depend = glibc'
    pkg "$out" shiny-new 1-1
    pkg "$out" built-dep 3-1
    new_deps_hold >/dev/null
    got=$(cd "$out" && ls ./*.pkg.tar.zst | sed 's|^\./||' | paste -sd' ')
    [[ $got == *"app-1-1-x86_64.pkg.tar.zst"* && $got != *shiny-new* && $got != *app-9-1* && $got == *built-dep-3-1* ]] ||
        fail "a new AUR dependency not left out with what needs it held, or the rest touched: $got"
    grep -q "^app: it needs shiny-new now, a new AUR dependency" <<<"$(printf '%s\n' "${held[@]}")" || fail "the hold not said: ${held[*]}"
    grep -qF -- '    new_deps_hold' "$here/ci/build-repo.sh" && grep -qF -- '    aur_pins_check' "$here/ci/build-repo.sh" &&
        grep -qF -- '    aur_pins_verify' "$here/ci/build-repo.sh" || fail "build-repo.sh doesn't run the AUR pins' checks or new_deps_hold"
) || exit 1
echo "ok build-repo-hold"

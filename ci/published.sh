# shellcheck shell=bash
# Sourced by build-repo.sh: the published repo's packages kept in place of this run's. A package that didn't build held
# back, the published one kept (hold); one whose rebuild would only be thrown away not built (reused); this run's new
# AUR builds swapped for the published ones (hold_new, --hold-new); the AUR packages CI holds unbuilt (keep_held). Uses
# its $out, $work, $keyring, $AGROS_PUBLISHED, asb and the held array (each "<name>: <why>"); sets $stamp,
# build-repo.sh's keep_published's too
# shellcheck disable=SC2154  # ($out, $work, $keyring, asb: build-repo.sh's)
# verify_sig <sig> <file>: a good signature by AgrOS's key, checked against $keyring (ci/agros.asc's key) alone, with
# gpgv: no other key, the builder's keyring neither (the AUR build scripts', it may hold anything)
verify_sig() { gpgv --keyring "$keyring" "$1" "$2" >/dev/null 2>&1; }
# (?t= on each fetch of the published repo: Pages' CDN keeps a copy up to 10 minutes after a deploy, an older
# database, or a 404 from before a file was published; the query asks for the current one, as mirror.sh's fetch)
stamp=$(date +%s)
hold() { held+=("$1: $2"); echo "!! $1: $2: the published one kept"; carry_over "$1" || exit 1; }
# aur_clone <base> <dir>: its AUR build files, tried again a minute later, three times (the AUR answers a 5xx now and
# then): one that still fails said as that, not held as its build or AgrOS's patch failing ("has Quickshell fixed it?")
aur_clone() {
    local i
    for i in 1 2 3; do
        asb git clone -q "https://aur.archlinux.org/$1.git" "$2" && return 0
        rm -rf "$2"
        ((i == 3)) || sleep "${AGROS_RETRY_WAIT:-60}"
    done
    echo "!! $1: its AUR build files couldn't be fetched, three tries"
    return 1
}
# src_fetch <name> <dir>: the sources its build files in <dir> name, downloaded and checked, not built (makepkg
# --verifysource), tried again a minute later, three times, as aur_clone (Quickshell's own git server answered a 502 on
# 2026-12-08, and the hold said AgrOS's patch didn't build): one that still fails said as that
src_fetch() {
    local i
    for i in 1 2 3; do
        (cd "$2" && asb makepkg --verifysource --noconfirm) && return 0
        ((i == 3)) || sleep "${AGROS_RETRY_WAIT:-60}"
    done
    echo "!! $1: its sources couldn't be downloaded, three tries"
    return 1
}
# The published database, read once; field <desc> <NAME>: a field of a package's entry in it
pubdb=$work/pubdb
field() { awk -v f="%$2%" '$0 == f { on = 1; next } /^%/ { on = 0 } on && NF' "$1"; }
pub_db() {
    [[ -d $pubdb ]] && return 0
    [[ -n ${AGROS_PUBLISHED:-} ]] || { echo "!! no published repo to keep packages from"; return 1; }
    curl -fsSL --retry 8 --retry-delay 15 --max-time 120 -o "$work/pub.db" "$AGROS_PUBLISHED/agros.db?t=$stamp" &&
        curl -fsSL --retry 8 --retry-delay 15 --max-time 60 -o "$work/pub.db.sig" "$AGROS_PUBLISHED/agros.db.sig?t=$stamp" &&
        verify_sig "$work/pub.db.sig" "$work/pub.db" &&
        mkdir -p "$pubdb" && bsdtar -xf "$work/pub.db" -C "$pubdb" ||
        { echo "!! the published database couldn't be read or verified"; rm -rf "$pubdb"; return 1; }
}
# pub_desc <name>: the published package of that name, or that provides it
pub_desc() {
    local d
    for d in "$pubdb"/*/desc; do
        # (grep reads it all, not -q: -q stopped at the name, what it provides then hit a closed pipe, and pipefail
        # (build-repo.sh's) took the found package for none: one that provides anything was never found)
        { field "$d" NAME; field "$d" PROVIDES | sed 's/[<>=].*//'; } | grep -xF -- "$1" >/dev/null && { echo "$d"; return 0; }
    done
    return 1
}
# out_has <name>: a package here is or provides it
out_has() {
    local f
    for f in "$out"/*.pkg.tar*; do
        [[ $f == *.sig ]] && continue
        bsdtar -xOf "$f" .PKGINFO 2>/dev/null | sed -n 's/^\(pkgname\|provides\) = \([^<>=]*\).*/\2/p' | grep -xF -- "$1" >/dev/null &&
            return 0
    done
    return 1
}
# carry_over <name> [alone]: the published package into the repo here, unless one is built; then each of its
# dependencies this repo publishes (the official ones pacman finds in Arch's), but with "alone" (one kept before the
# builds: those it needs are built or kept themselves, and one carried over then would sit beside its new build)
carry_over() {
    local desc f dep
    out_has "$1" && return 0
    pub_db && desc=$(pub_desc "$1") || { echo "!! $1: none published to keep"; return 1; }
    f=$(field "$desc" FILENAME)
    curl -fsSL --retry 8 --retry-delay 15 --max-time 600 -o "$out/$f" "$AGROS_PUBLISHED/$f?t=$stamp" &&
        curl -fsSL --retry 8 --retry-delay 15 --max-time 60 -o "$out/$f.sig" "$AGROS_PUBLISHED/$f.sig?t=$stamp" &&
        verify_sig "$out/$f.sig" "$out/$f" ||
        { echo "!! $f: the published copy couldn't be read or verified"; rm -f "$out/$f" "$out/$f.sig"; return 1; }
    chown builder: "$out/$f" "$out/$f.sig"
    echo "-- $f: the published one kept"
    [[ ${2:-} != alone ]] || return 0
    for dep in $(field "$desc" DEPENDS | sed 's/[<>=].*//'); do
        if pub_desc "$dep" >/dev/null; then carry_over "$dep" || return 1; fi
    done
}

# reused <dir>: the PKGBUILD in <dir> not built, the published package kept instead, when its rebuild would only be
# thrown away: the same name and version (its sources fetched, pkgver() run), the same PKGBUILD (the checksum makepkg
# keeps in .BUILDINFO: AgrOS's patches and swaps edit it), and what built_against (build-repo.sh) publishes a rebuild
# for unchanged: every library its programs need still in the repos (a new Boost's soname: built), the same Qt, the same
# Python. Anything else or unclear: 1, built as before (built_against then checks that build). Skips the long builds of
# a run that changes none of them
reused() {
    local info name ver desc f bi dep='' log x s cur pub pv found libs
    # (each way it gives up said, with why: one that never said built every time, unseen)
    log=$(cd "$1" && asb makepkg -od --noconfirm 2>&1) ||
        { echo "-- ${1##*/}: built (its sources not fetched to compare: $(tail -n3 <<<"$log" | paste -sd' '))"; return 1; }
    info=$(cd "$1" && asb makepkg --printsrcinfo 2>&1) ||
        { echo "-- ${1##*/}: built (no .SRCINFO to compare: $(tail -n3 <<<"$info" | paste -sd' '))"; return 1; }
    name=$(sed -n 's/^pkgname = //p' <<<"$info" | head -n1)
    ver=$(awk -F' = ' '/^\tepoch = /{e=$2":"} /^\tpkgver = /{v=$2} /^\tpkgrel = /{r=$2} END{print e v "-" r}' <<<"$info")
    out_has "$name" && return 0  # (built here already, as another's dependency)
    pub_db >/dev/null 2>&1 && desc=$(pub_desc "$name") || { echo "-- $name $ver: built (none published)"; return 1; }
    # (or that version relabelled, <rel>.<n>: a rebuild for a new library kept as its own release, build-repo.sh's
    # keep_published. Compared exactly, every run after one rebuilt it whole, then kept the published file anyway)
    pv=$(field "$desc" VERSION)
    [[ $(field "$desc" NAME) == "$name" && ($pv == "$ver" || $pv =~ ^"$ver"\.[0-9]+$) ]] ||
        { echo "-- $name $ver: built (published: $(field "$desc" NAME) $pv)"; return 1; }
    # (nor one known to be wrong, ci/republish.txt: its rebuild is what goes out, as its next release)
    ! grep -qxF "$(field "$desc" FILENAME)" "${root:-.}/ci/republish.txt" 2>/dev/null ||
        { echo "-- $name $ver: built (the published build is wrong: ci/republish.txt)"; return 1; }
    log=$(carry_over "$name" 2>&1) || { echo "-- $name $ver: built (the published one not fetched: $log)"; return 1; }
    f=$out/$(field "$desc" FILENAME)
    bi=$(bsdtar -xOf "$f" .BUILDINFO 2>/dev/null)
    grep -qxF "pkgbuild_sha256sum = $(sha256sum <"$1/PKGBUILD" | cut -d' ' -f1)" <<<"$bi" || dep=PKGBUILD
    # (the libraries: each one it needs, but its own, found in the repos' file lists, this repo's too: synced each time,
    # it grows as the build goes. All asked of pacman at once: each pacman -F reads every repo's file list, 3-4 s, and
    # one a library took ~6 minutes over the AUR packages, more than building them)
    x=$(mktemp -d) && bsdtar -xf "$f" -C "$x" 2>/dev/null
    libs=()
    for s in $(find "$x" -type f \( -name '*.so*' -o -perm -u+x \) -print0 2>/dev/null | xargs -0r readelf -d 2>/dev/null |
        sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u); do
        [[ -n $(find "$x" -name "$s" -print -quit) ]] || libs+=("$s")
    done
    if [[ -z $dep ]] && ((${#libs[@]})); then
        pacman -Fy >/dev/null 2>&1
        # (each file found, "<repo>\0<package>\0<version>\0<path>": the libraries by their file's name)
        found=$(pacman -F --machinereadable -- "${libs[@]}" 2>/dev/null | tr '\0' '\t' |
            awk -F'\t' 'NF >= 4 { n = split($4, p, "/"); print p[n] }')
        for s in "${libs[@]}"; do
            grep -qxF -- "$s" <<<"$found" || { dep="the library $s (gone)"; break; }
        done
    fi
    # (Qt's and Python's versions without Arch's rebuild number, as built_against: x.y for Python)
    if [[ -z $dep ]] && find "$x" -type f -print0 | xargs -0r readelf -d 2>/dev/null | grep 'NEEDED.*\[libQt6' >/dev/null; then
        pub=$(sed -n 's/^installed = qt6-base-\(.*\)-[^-]*-[^-]*$/\1/p' <<<"$bi")
        cur=$(pacman -Sp --print-format '%v' qt6-base 2>/dev/null | tail -n1); cur=${cur%-*}
        [[ $pub == "$cur" ]] || dep="Qt ($pub, now ${cur:-gone})"
    fi
    pub=$(find "$x/usr/lib" -maxdepth 1 -name 'python3.*' -printf '%f\n' 2>/dev/null | head -n1)
    if [[ -z $dep && -n $pub ]]; then
        cur=$(pacman -Sp --print-format '%v' python 2>/dev/null | tail -n1 | cut -d. -f1,2)
        [[ $pub == "python$cur" ]] || dep="Python ($pub, now python${cur:-gone})"
    fi
    rm -rf "$x"
    if [[ -n $dep ]]; then
        echo "-- $name $ver: built ($dep changed since the published one)"
        rm -f "$f" "$f.sig"
        return 1
    fi
    echo "-- ${f##*/}: unchanged, the published one kept (not built)"
}

# hold_new <why>: each package here neither AgrOS's own nor the published file swapped for the published one (one never
# published: left out), said in held. AgrOS's own too when AGROS_HOLD_OWN names it (CI: agros-hyprbars, built for Arch's
# Hyprland, while the tests hold that Hyprland back: the published one is built for the approved one, which the machines
# and the ISO stay on, and the plugin only starts on the Hyprland it was built for). AGROS_HOLD_ONLY ("<name>: <why>"
# lines: the one new build that broke the tests, ci/test-passes.sh; one a new install fails with, ci/install-test.sh):
# only those, AgrOS's own too, each said with its why, the other new builds left to go out. One published that can't be
# fetched (Pages down past the retries, a copy that doesn't check out) stops it: left out, it went out missing from the
# repo, said as "new, none published"
hold_new() {
    local pubfiles f n l why names=()
    pub_db || exit 1
    pubfiles=$(for f in "$pubdb"/*/desc; do field "$f" FILENAME; done)
    for f in "$out"/*.pkg.tar*; do
        [[ $f == *.sig ]] && continue
        grep -qxF -- "${f##*/}" <<<"$pubfiles" && continue
        n=$(bsdtar -xOf "$f" .PKGINFO | sed -n 's/^pkgname = //p')
        why=$1
        if [[ -n ${AGROS_HOLD_ONLY:-} ]]; then
            why=
            while IFS= read -r l; do [[ ${l%%: *} != "$n" ]] || why=${l#*: }; done <<<"$AGROS_HOLD_ONLY"
            [[ -n $why ]] || continue
        elif [[ ( ${f##*/} == agros-* || $n == agros-* ) && " ${AGROS_HOLD_OWN:-} " != *" $n "* ]]; then
            continue
        fi
        names+=("$n: $why")
        rm -f "$f" "$f.sig"
    done
    for l in "${names[@]}"; do
        held+=("$l")
        n=${l%%: *}
        if pub_desc "$n" >/dev/null; then carry_over "$n" || exit 1; else echo "!! $n: new, none published: left out"; fi
    done
}

# The AUR packages CI holds without building them (AGROS_AUR_HELD, ci/aur-maintainers.sh's, "<name> <base> <why>"
# each: their AUR maintainers changed days ago, or the AUR no longer has them). aur_fence reads them (aur_held, by
# name) and fences their build files off: the builder's git (paru's) told to fetch each base's from nowhere, so a build
# that would still want one (a dependency it didn't find installed) fails, and is held itself, rather than run the new
# maintainers' files. Not said in $AGROS_HELD (CI's held issue, which GitHub notifies of): nothing went wrong, and the
# weekly status says what's held, until when
declare -A aur_held=()
aur_fence() {
    local n b why
    while read -r n b why; do
        [[ -n $why ]] || continue
        aur_held[$n]=$why
        asb git config --global "url.file:///nonexistent/agros-held/$b.git.insteadOf" "https://aur.archlinux.org/$b.git"
    done <<<"${AGROS_AUR_HELD:-}"
}
# keep_held <name>: one aur_held has kept as published, alone (carry_over), and installed here as a dependency, no
# dependency checks (what needs it builds against it: paru and makepkg find it installed, not on the AUR); none
# published to keep: the build fails, as hold's. 1: not held, build it
keep_held() {
    local f
    [[ -n ${aur_held[$1]:-} ]] || return 1
    echo "-- $1: ${aur_held[$1]}"
    carry_over "$1" alone || exit 1
    f=$(field "$(pub_desc "$1")" FILENAME)
    { asb repo-add -q "$out/agros.db.tar.gz" "$out/$f" && pacman -Sy --noconfirm >/dev/null &&
        pacman -Sdd --needed --noconfirm --asdeps "$1" >/dev/null; } ||
        echo "!! $1: kept, but not installed here: what needs it may not build"
}

# aur_unchanged: paru's list ($aur) cut to the packages that changed. Each is cloned where paru clones it, and one that
# reused keeps (its version, PKGBUILD, libraries, Qt and Python as published) is left out, kept with what it needs and
# added to the repo for what's built against it. Every run built all ~16 again, 4-5 minutes, then kept the published
# files anyway. One whose clone or check fails is built, as before; one that changed, from the sources fetched here
aur_unchanged() {
    local p d f before left=() new=()
    before=$(cd "$out" && LC_ALL=C ls)
    for p in "${aur[@]}"; do
        d=${AGROS_PARU_CLONE:-/home/builder/.cache/paru/clone}/$p
        { [[ -f $d/PKGBUILD ]] || asb git clone -q "https://aur.archlinux.org/$p.git" "$d" >/dev/null 2>&1; } &&
            [[ -f $d/PKGBUILD ]] && reused "$d" || left+=("$p")
    done
    aur=("${left[@]}")
    # (what a kept one needs came over with it: one of those built here goes, its published copy would sit beside the
    # new build, and paru's --needed could take it as built)
    for f in $(comm -13 <(echo "$before") <(cd "$out" && LC_ALL=C ls) | grep '\.pkg\.tar' | grep -v '\.sig$'); do
        if [[ " ${left[*]} " == *" ${f%-*-*-*} "* ]]; then rm -f "$out/$f" "$out/$f.sig"; else new+=("$f"); fi
    done
    ((${#new[@]})) || return 0
    asb repo-add -q "$out/agros.db.tar.gz" "${new[@]/#/$out/}" && pacman -Sy --noconfirm >/dev/null ||
        echo "!! the AUR packages kept unbuilt not added to the repo here: what needs them may not build"
}

# out_drop <name>: this run's file of that package (by its .PKGINFO's name) and its signature out of the repo
out_drop() {
    local f
    for f in "$out"/*.pkg.tar*; do
        [[ $f == *.sig ]] && continue
        [[ $(bsdtar -xOf "$f" .PKGINFO 2>/dev/null | sed -n 's/^pkgname = //p') == "$1" ]] && rm -f "$f" "$f.sig"
    done
    return 0
}

# The AUR build files built are the ones whose maintainers CI checked: AGROS_AUR_PINS, the aur job's ("<name> <base>
# <commit>" each, the AUR's HEAD of its build files as it checked who can push them, git ls-remote). A push between that
# job and this one's clone (an orphan adopted and pushed to minutes after the check) was built at once, signed and
# published, then held from the published one: the new maintainer's build. aur_pins_check, before anything is built:
# one whose AUR HEAD moved since held this run (fenced as aur_fence's); aur_pins_verify, after: one built from another
# commit than its pin (pushed during the build) swapped for the published one. The next run checks them again
aur_pins_check() {
    local n b c now
    while read -r n b c; do
        [[ -n $c && -z ${aur_held[$n]:-} ]] || continue
        now=$(git ls-remote "https://aur.archlinux.org/$b.git" HEAD 2>/dev/null | cut -f1) || now=
        [[ -n $now && $now != "$c" ]] || continue
        aur_held[$n]="its AUR build files changed after CI checked who can push them (${c:0:9} to ${now:0:9}): the published one kept, the next run checks again"
        asb git config --global "url.file:///nonexistent/agros-held/$b.git.insteadOf" "https://aur.archlinux.org/$b.git"
    done <<<"${AGROS_AUR_PINS:-}"
}
aur_pins_verify() {
    local n b c d head
    while read -r n b c; do
        [[ -n $c && -z ${aur_held[$n]:-} ]] || continue
        for d in "${AGROS_PARU_CLONE:-/home/builder/.cache/paru/clone}/$b" "$work/$b"; do
            [[ -d $d/.git ]] && head=$(asb git -C "$d" rev-parse HEAD 2>/dev/null) && [[ $head != "$c" ]] || continue
            out_drop "$n"
            hold "$n" "built from AUR build files pushed after CI checked who can push them (${head:0:9}, not ${c:0:9}): the next run checks again"
            break
        done
    done <<<"${AGROS_AUR_PINS:-}"
}

# new_deps_hold: a new AUR dependency (paru builds what an AUR package newly needs; caelestia-shell's are added to the
# build) that aur/packages.txt doesn't list and was never published, left out, and what needs it held, its published
# one kept, said: ci/own-check.sh refuses a name it doesn't know, and that stopped the whole release, AgrOS's own fixes
# too, until a person listed it. Listed (its review), it's built at the next run
new_deps_hold() {
    local f name known info d unknown=()
    known=$(sed -e 's/#.*//' -e 's/[[:space:]]//g' -e 's|^.*/||' "$root/aur/packages.txt"; printf '%s\n' quickshell-git cachyos-calamares-next)
    if pub_db >/dev/null 2>&1; then known+=$'\n'$(awk '/^%NAME%$/ { getline; print }' "$pubdb"/*/desc /dev/null); fi
    for f in "$out"/*.pkg.tar*; do
        [[ $f == *.sig ]] && continue
        name=$(bsdtar -xOf "$f" .PKGINFO 2>/dev/null | sed -n 's/^pkgname = //p')
        [[ -z $name || $name == agros-* ]] && continue
        grep -qxF -- "$name" <<<"$known" && continue
        echo "!! $name: a new AUR dependency aur/packages.txt doesn't list: left out"
        unknown+=("$name")
        rm -f "$f" "$f.sig"
    done
    ((${#unknown[@]})) || return 0
    for f in "$out"/*.pkg.tar*; do
        [[ $f == *.sig || ! -e $f ]] && continue
        info=$(bsdtar -xOf "$f" .PKGINFO 2>/dev/null) || continue
        for d in $(sed -n 's/^depend = \([^<>=]*\).*/\1/p' <<<"$info"); do
            printf '%s\n' "${unknown[@]}" | grep -qxF -- "$d" || continue
            name=$(sed -n 's/^pkgname = //p' <<<"$info")
            rm -f "$f" "$f.sig"
            hold "$name" "it needs $d now, a new AUR dependency aur/packages.txt doesn't list: add it there (its review), and it's built"
            break
        done
    done
}

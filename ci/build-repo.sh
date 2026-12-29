#!/usr/bin/env bash
# Builds the [agros] pacman repo: AgrOS's own packages (packages/*, by makepkg), the AUR packages AgrOS uses
# (aur/packages.txt, with the AUR packages they need, by paru into a local repo) and CachyOS's installer, rebuilt. All
# unsigned: it runs AUR build scripts, so AgrOS's signing key is never here (CI's sign job signs what passed the
# tests, ci/sign-repo.sh, in a container that ran none of this); it refuses to run with a secret key at hand.
# Run in an Arch container, as root (it makes a "builder" user for makepkg):
#   ci/build-repo.sh <out dir>           the repo in <out dir> (agros.db, agros.files, the packages)
#   ci/build-repo.sh <out dir> --hold-new   this run's new AUR builds there swapped for the published ones (below)
# Environment: AGROS_HELD (a file: the packages that didn't build, their published ones kept, "<name>: <why>" each),
# AGROS_SKIP_AUR=1 (only AgrOS's own packages: no AUR ones, no Calamares; CI's agros job), AGROS_SKIP_OWN=1 (all but
# AgrOS's own: CI's repo job, the agros job's put beside its repo by the jobs after it), AGROS_AUR_HELD (the AUR
# packages to hold, unbuilt: ci/aur-maintainers.sh), AGROS_PUBLISHED (the published repo's URL: a package already there
# under the same version is kept as published, its signature checked against AgrOS's public key, ci/agros.asc, but for a
# compiled one built against other libraries (rebuilt and published); the build fails when the published copy can't be
# read or verified, or when one of AgrOS's own packages changed with its version not raised)
set -euo pipefail
shopt -s extglob  # (make_db's pattern, read as the function is)
root=$(cd "$(dirname "$0")/.." && pwd)

# No secret key here: the secret itself, an old caller's GPGKEY (this signed once), or one in root's keyring or the
# builder's (an AUR build script, run as the builder with sudo, could read either and send it out)
secret=${AGROS_GPG_KEY:+AGROS_GPG_KEY }${GPGKEY:+GPGKEY }
for g in "${GNUPGHOME:-$HOME/.gnupg}" /home/builder/.gnupg; do
    if compgen -G "$g/private-keys-v1.d/*" >/dev/null; then secret+="$g "; fi
done
[[ -z $secret ]] || {
    echo "!! A secret signing key is at hand (${secret% }): build-repo.sh runs AUR build scripts and never signs" \
        "(ci/sign-repo.sh does, apart). Run it without the key"
    exit 1
}
out=$(mkdir -p "${1:?usage: build-repo.sh <out dir>}" && cd "$1" && pwd)

[[ $EUID -eq 0 ]] || { echo "Run as root (in a container)"; exit 1; }
id builder >/dev/null 2>&1 || useradd -m builder
echo 'builder ALL=(ALL) NOPASSWD: ALL' >/etc/sudoers.d/builder
chown -R builder: "$out"
work=$(mktemp -d) keydir=
# (gone however this ends: --hold-new's early exit, a failed build, as at the end)
trap 'rm -rf "$work" ${keydir:+"$keydir"}' EXIT
cp -a "$root" "$work/agros"
chown -R builder: "$work"
asb() { sudo -u builder -H "$@"; }

# AgrOS's public key (ci/agros.asc), the published files' signatures checked against it alone (published.sh's
# verify_sig): a keyring of its own, root's, out of the builder's reach (the builder's keyring is the AUR build
# scripts' to change). agros-keyring is made from it (the public key and its primary key's fingerprint), and pacman
# here trusts it (the published repo's signed database and packages are read below)
keydir=$(mktemp -d)
keyring=$keydir/agros.gpg
gpg --homedir "$keydir" --batch --quiet --dearmor -o "$keyring" <"$root/ci/agros.asc"
fpr=$(gpg --homedir "$keydir" --batch --with-colons --show-keys "$root/ci/agros.asc" | awk -F: '$1 == "fpr" { print $10; exit }')
[[ -s $keyring && -n $fpr ]] || { echo "!! No key in ci/agros.asc"; exit 1; }
cp "$keyring" "$work/agros/packages/agros-keyring/agros.gpg"
echo "$fpr:4:" >"$work/agros/packages/agros-keyring/agros-trusted"
chown builder: "$work/agros/packages/agros-keyring/"agros*
{ pacman-key --add "$keyring" && pacman-key --lsign-key "$fpr"; } >/dev/null 2>&1 ||
    echo "!! AgrOS's key not added to pacman's keyring (pacman-key --init first?)"

# portable <pkg>: its programs and libraries run on any PC AgrOS installs on: no AVX-512. makepkg's flags are fixed
# below, but a project's own build files can still ask for the build machine's CPU, and GitHub's runners have AVX-512
# (Hyprland died on hyprbars' at every login, 2026-11-26). Those that have it printed. Each disassembled in parallel.
# AVX-512: its registers (zmm, the masks, xmm16-31 and ymm16-31: what -march=native gives with 256-bit vectors, the
# compilers' default there) and its broadcasts. Not looked at: upstream's own builds (a -bin package: nothing compiled
# here, so nothing of this machine's CPU in it), and Go's programs built for v1-v3 (its compiler takes no -march: what
# AVX-512 they have is its runtime's, behind a check of the CPU it runs on). Both had it and run on any PC (Equibop's
# Electron, spicetify, 2026-11-30): every new version of theirs was held back
portable() {
    local d bad
    [[ $(bsdtar -xOf "$1" .PKGINFO 2>/dev/null | sed -n 's/^pkgbase = //p') != *-bin ]] || return 0
    d=$(mktemp -d)
    bsdtar -xf "$1" -C "$d" --exclude '.*' 2>/dev/null
    bad=$(find "$d" -type f \( -perm -u+x -o -name '*.so*' \) -print0 | xargs -0r -P"$(nproc)" -n1 sh -c '
        objdump -d --no-show-raw-insn "$1" 2>/dev/null |
            grep -qE "%zmm|%k[0-7]|%[xy]mm(1[6-9]|2[0-9]|3[01])|\{1to[0-9]+\}" || exit 0
        objdump -h "$1" 2>/dev/null | grep -q "[.]go[.]buildinfo" && grep -aqE "GOAMD64=v[123]" "$1" && exit 0
        echo "${1##*/}"' _ |
        sort | paste -sd' ')
    rm -rf "$d"
    [[ -z $bad ]] || { echo "$bad"; return 1; }
}

# make_db: the database of the packages here
make_db() {
    local pkgs f bad name
    # The builds made here (not signed yet: what's kept from the published repo has its .sig), the agros job's own ones
    # left to it: one with AVX-512 in it taken out, the published one held
    for f in *.pkg.tar.zst; do
        [[ -e $f && ! -e $f.sig && $f != *-any.pkg.tar.zst ]] || continue
        [[ -n ${AGROS_SKIP_OWN:-} && $f == agros-* ]] && continue
        bad=$(portable "$f") && continue
        name=$(bsdtar -xOf "$f" .PKGINFO 2>/dev/null | sed -n 's/^pkgname = //p')
        rm -f "$f"
        hold "${name:-${f%-*-*-*}}" "built with AVX-512, which most PCs lack (in $bad)"
    done
    # Every package here, whatever its compression or none (an AUR PKGBUILD may set its own PKGEXT: one left out of the database
    # was built for nothing), not their .sig files
    shopt -s nullglob
    pkgs=(*.pkg.tar?(.zst|.xz|.gz|.bz2|.lz4|.lzo|.lrz|.Z))
    shopt -u nullglob
    if [[ -n ${AGROS_PUBLISHED:-} ]]; then
        for f in "${pkgs[@]}"; do
            # (those checked after their build, above, or in CI's agros job)
            [[ $f == agros-*-any.pkg.tar.zst || ( -n ${AGROS_SKIP_OWN:-} && $f == agros-* ) ]] || keep_published "$f"
        done
        # (listed again: a rebuild published as its version's next release has a new name)
        shopt -s nullglob
        pkgs=(*.pkg.tar?(.zst|.xz|.gz|.bz2|.lz4|.lzo|.lrz|.Z))
        shopt -u nullglob
    fi
    # The database made again from the packages here (paru's local repo already holds the AUR ones: added over it, each
    # warned that its entry already existed)
    rm -f agros.db agros.db.tar.gz agros.files agros.files.tar.gz agros.db*.sig agros.files*.sig
    asb repo-add agros.db.tar.gz "${pkgs[@]/#/./}"
    # GitHub Pages serves no symlinks: the database's names as real files
    for f in agros.db agros.files; do
        [[ -L $f ]] && cp --remove-destination "$(readlink -f "$f")" "$f"
        if [[ -L $f.sig ]]; then cp --remove-destination "$(readlink -f "$f.sig")" "$f.sig"; fi
    done
}
held=()
# shellcheck source=published.sh
. "$root/ci/published.sh"
# --hold-new (CI, when the tests found this run's new AUR builds broke them): each package here that is neither AgrOS's
# own nor the published file swapped for the published one (one never published: left out); nothing built, and no
# database made: the release makes it next, each package's .PKGINFO checked first (ci/repo-db.sh), the published ones
# brought back here too. AGROS_HOLD_WHY: why, said for each one in $AGROS_HELD; AGROS_HOLD_OWN: AgrOS's own packages
# swapped too (their names: agros-hyprbars while Arch's Hyprland is held back); AGROS_HOLD_ONLY: only the new builds it
# names, "<name>: <why>" lines (the one that broke the tests, one a new install fails with), AgrOS's own too
if [[ ${2:-} == --hold-new ]]; then
    cd "$out"
    hold_new "${AGROS_HOLD_WHY:-its new build held back}"
    if ((${#held[@]})); then printf '%s\n' "${held[@]}"; fi >>"${AGROS_HELD:-/dev/null}"
    exit 0
fi

# The repo, empty to start with, known to pacman (the AUR packages' own AUR dependencies are installed from it)
# (an empty archive: repo-add with no packages warns, twice, that it made an empty database)
if [[ ! -e $out/agros.db.tar.gz ]]; then
    for db in db files; do
        asb bsdtar -czf "$out/agros.$db.tar.gz" --files-from /dev/null && asb ln -sf "agros.$db.tar.gz" "$out/agros.$db"
    done
fi
grep -q '^\[agros\]' /etc/pacman.conf ||
    printf '\n[agros]\nSigLevel = Never\nServer = file://%s\n' "$out" >>/etc/pacman.conf
pacman -Sy --noconfirm >/dev/null

# No separate debug packages (Arch's makepkg makes them by default)
sed -i 's/^\(OPTIONS=(.*\) debug/\1 !debug/' /etc/makepkg.conf
# Built for any x86-64 machine, with Arch's flags: CachyOS's makepkg.conf (its pacman, in the container since CI took
# CachyOS's packages) builds for the CPU it runs on (-march=native -O3, Rust's target-cpu=native), and GitHub's runners
# have AVX-512: agros-hyprbars came out with it (26 Nov) and Hyprland died loading it on any CPU without (most Intel's)
# (MAKEPKG_CONF_D: the tests' stand-in for /etc/makepkg.conf.d)
conf_d=${MAKEPKG_CONF_D:-/etc/makepkg.conf.d}
sed -i -e 's/-march=native/-march=x86-64 -mtune=generic/g' -e 's/-mtune=native//g' -e 's/ -O3 / -O2 /g' "${MAKEPKG_CONF:-/etc/makepkg.conf}"
[[ ! -f $conf_d/rust.conf ]] || sed -i -e 's/ *-C target-cpu=native//g' -e 's/-C opt-level=3/-C opt-level=2/g' "$conf_d/rust.conf"
if grep -sE '^[^#]*(march|mtune|target-cpu)=native' "${MAKEPKG_CONF:-/etc/makepkg.conf}" "$conf_d"/*.conf; then
    echo "!! makepkg still builds for this machine's CPU: what it builds wouldn't run on others"
    exit 1
fi
# 1. AgrOS's own packages, first: one changed with its version not raised fails the build (below) before the long
# builds of the AUR's and Calamares. No dependencies installed to build them: they're files and settings, but for
# agros-vmware's shim, built against libdrm, agros-hyprbars, a Hyprland plugin
# (Hyprland's headers), agros-overlay-white, a Vulkan layer (Vulkan's headers), and agros-apps, Rust apps (Rust, GTK 4,
# libqalculate, libsoup, libshumate and GStreamer, with the plugins its Camera's test records with). Keyring first. (Not with
# AGROS_SKIP_OWN: CI builds them in a job of their own, the agros job, where no AUR build script runs, and the release
# checks they're still what it built: ci/own-check.sh)
[[ -n ${AGROS_SKIP_OWN:-} ]] ||
    pacman -T libdrm hyprland vulkan-headers rust gtk4 libqalculate libsoup3 libshumate gstreamer \
        gst-plugins-base gst-plugins-good >/dev/null ||
    pacman -S --needed --noconfirm libdrm hyprland vulkan-headers rust gtk4 libqalculate libsoup3 libshumate \
        gstreamer gst-plugins-base gst-plugins-good >/dev/null
# (the shared MIME database, which agros-apps' tests read file types from: in this container Media Player's found
# every name's type unknown, no .mkv a video, 2026-12-25. Built here, and said when it still isn't there)
if [[ -z ${AGROS_SKIP_OWN:-} ]]; then
    update-mime-database /usr/share/mime
    [[ -s /usr/share/mime/mime.cache ]] || echo "-- no MIME database: $(find /usr/share/mime -maxdepth 1 | head -8 | paste -sd' ')"
fi
[[ -n ${AGROS_SKIP_OWN:-} ]] && own=() || own=("$work/agros/packages/agros-keyring" "$work"/agros/packages/*/)
for d in "${own[@]}"; do
    d=${d%/}; p=${d##*/}
    [[ $p == agros-keyring && -n ${keyring_done:-} ]] && continue
    [[ $p == agros-keyring ]] && keyring_done=1
    [[ -f $d/PKGBUILD ]] || continue
    echo "-- $p"
    # (--nodeps on purpose: makepkg's warning that it skips them left out)
    (cd "$d" && asb env PKGDEST="$out" makepkg -f --nodeps --noconfirm 2>&1 |
        sed -u '/WARNING: Skipping dependency checks/d')
done
cd "$out"
# A package whose version hasn't changed keeps the file already published, when its signature checks out: a rebuild
# is a different file under the same name, and a copy of the old one in pacman's cache then reads as corrupted. But not
# a compiled one whose rebuild needs other libraries (a new Boost: the installer didn't start) or another Qt (its
# private API: Quickshell): the rebuild goes out instead, so new installs and the ISO get one that runs
# What a package was built against: the libraries its programs need, and Qt's version (its exit status means nothing:
# only for comparing, in [[ ]])
built_against() {
    local d=$work/unpacked
    rm -rf "$d" && mkdir "$d" && bsdtar -xf "$1" -C "$d" 2>/dev/null || return 0
    local libs
    libs=$(find "$d" -type f \( -name '*.so*' -o -perm -u+x \) -print0 2>/dev/null | xargs -0r readelf -d 2>/dev/null |
        sed -n 's/.*(NEEDED).*\[\(.*\)\]/\1/p' | sort -u)
    echo "$libs"
    # Python's version, for Python modules (no library of its own to need: they'd sit in an old python3.N)
    bsdtar -tf "$1" 2>/dev/null | grep -o '^usr/lib/python3\.[0-9]*' | sort -u
    # Qt's version (not Arch's rebuild number), for what uses Qt: the others had it in the container too
    grep -q '^libQt6' <<<"$libs" &&
        sed -n 's/^installed = qt6-base-\(.*\)-[^-]*-[^-]*$/qt \1/p' "$d/.BUILDINFO"
}
# What it holds, not when or how it was built: its name, version and relations, and its files' paths, types, modes,
# link targets and checksums (only these: a change in makepkg's or bsdtar's other fields doesn't read as a change). A
# package of AgrOS's own changed with its version not raised
contents() {
    bsdtar -xOf "$1" .PKGINFO 2>/dev/null |
        grep -E '^(pkgname|pkgver|depend|optdepend|provides|conflict|replaces|backup) = ' | sort
    # (mtree's /set lines give the fields a file's line leaves out)
    bsdtar -xOf "$1" .MTREE 2>/dev/null | zcat | awk '
        function kv(i) { k = $i; v = $i; sub(/=.*/, "", k); sub(/^[^=]*=/, "", v) }
        $1 == "/set" { for (i = 2; i <= NF; i++) { kv(i); set[k] = v }; next }
        $1 == "/unset" { for (i = 2; i <= NF; i++) delete set[$i]; next }
        $1 ~ /^\.\// && $1 !~ /^\.\/\.(PKGINFO|BUILDINFO)$/ {
            split("", a); for (k in set) a[k] = set[k]
            for (i = 2; i <= NF; i++) { kv(i); a[k] = v }
            print $1, "type=" a["type"], "mode=" a["mode"], "link=" a["link"], "sha256=" a["sha256digest"]
        }' | sort
}
# A package file's name, version, release and architecture (<name>-<version>-<release>-<arch>.pkg.tar.*)
pkg_parts() {
    local b=${1%.pkg.tar*} arch rel ver
    arch=${b##*-} b=${b%-*}
    rel=${b##*-} b=${b%-*}
    ver=${b##*-}
    echo "${b%-*} $ver $rel $arch"
}
# <file> <release>: the same package as another release of its version: its .PKGINFO's version changed, its .MTREE
# made again (as makepkg makes it), packed again under its new name, the old file and signature gone. Prints the new
# name
relabel() {
    local f=$1 rel=$2 name ver arch new d files
    read -r name ver _ arch < <(pkg_parts "$f")
    new=$name-$ver-$rel-$arch.pkg.tar.zst
    d=$work/relabel
    rm -rf "$d" && mkdir "$d" && bsdtar -xpf "$f" -C "$d" || return 1
    sed -i "s/^pkgver = .*/pkgver = $ver-$rel/" "$d/.PKGINFO"
    rm -f "$d/.MTREE"
    (cd "$d" && mapfile -t files < <(LC_ALL=C ls -A) &&
        LANG=C bsdtar -czf .MTREE --format=mtree \
            --options='!all,use-set,type,uid,gid,mode,time,size,md5,sha256,link' "${files[@]}" &&
        LANG=C bsdtar -cf "$OLDPWD/$new" --zstd .MTREE "${files[@]}") || return 1
    rm -rf "$d" "$f" "$f.sig"
    chown builder: "$new"
    echo "$new"
}
# The published file kept for <file>, when its version is already published: the published database (signed, read once)
# lists it, else it's a new version. Not asked of Pages by its file: a file not there yet came back as a 503 as often as
# a 404, for minutes at a time, and the build stopped (a 404 could also be the CDN's from before it was published, and a
# rebuild went out under a name users already have)
# An AUR package rebuilt against other libraries than the published one (a library it needs renamed: sndio's
# libsndio.so.7 to .so.9) goes out as the next release of its version (1.0.0-1 to 1.0.0-1.1, then 1.0.0-1.2): under
# the same name, machines that had it kept the old build (pacman installs no version it has), its library gone, and
# Caelestia didn't start. Republished once like that, each build of that version is that release's (compared with it,
# kept as it), not the plain one, older to pacman. The next version from the AUR starts plain again. Prints the file it
# kept or made (its name may have changed): make_db lists the folder again after
# shellcheck disable=SC2154  # ($stamp: published.sh's)
keep_published() {
    local f=$1 code d listed="" name ver rel arch p mid k=0
    pub_db || exit 1
    if [[ $f != agros-* ]]; then
        read -r name ver rel arch < <(pkg_parts "$f")
        for d in "$pubdb"/*/desc; do
            p=$(field "$d" FILENAME)
            [[ $p == "$name-$ver-$rel."* ]] || continue
            mid=${p#"$name-$ver-$rel."}
            [[ ${mid%%-*} =~ ^[0-9]+$ && ${mid#*-} == "$arch.pkg.tar."* ]] && ((${mid%%-*} > k)) && k=${mid%%-*}
        done
        if ((k)); then
            f=$(relabel "$f" "$rel.$k") || { echo "!! $1: couldn't be made release $rel.$k"; exit 1; }
        fi
    fi
    for d in "$pubdb"/*/desc; do [[ $(field "$d" FILENAME) == "$f" ]] && { listed=1; break; }; done
    [[ -n $listed ]] || return 0
    # (a published build known to be wrong, ci/republish.txt: the rebuild goes out as its next release, which machines
    # that have it update to; once out, under its new name, the line no longer matches)
    if [[ $f != agros-* ]] && grep -qxF "$f" "$root/ci/republish.txt" 2>/dev/null; then
        f=$(relabel "$f" "$rel.$((k + 1))") || { echo "!! $1: couldn't be made release $rel.$((k + 1))"; exit 1; }
        echo "-- $f: the rebuild published (ci/republish.txt: the published build was wrong)"
        return 0
    fi
    # Listed: read, or stopped here (Pages down, a timeout), not a rebuild published under its name
    # (--retry: a timeout or a 5xx from Pages tried again, for 2 minutes; ?t=: published.sh's stamp, the current copy)
    code=$(curl -sSL --retry 8 --retry-delay 15 --max-time 300 -o "$work/pub" -w '%{http_code}' "$AGROS_PUBLISHED/$f?t=$stamp" 2>/dev/null) ||
        code=000
    [[ $code == 200 ]] || { echo "!! $f: the published copy couldn't be read (HTTP $code)"; exit 1; }
    curl -fsSL --retry 8 --retry-delay 15 --max-time 60 -o "$work/pub.sig" "$AGROS_PUBLISHED/$f.sig?t=$stamp" ||
        { echo "!! $f: the published copy's signature couldn't be read"; exit 1; }
    verify_sig "$work/pub.sig" "$work/pub" ||
        { echo "!! $f: the published copy's signature doesn't check out"; exit 1; }
    if [[ $f != agros-*-any.pkg.tar.zst && $(built_against "$work/pub") != "$(built_against "$f")" ]]; then
        # (AgrOS's own compiled ones keep their name: their version counts the commits that touch them already)
        if [[ $f != agros-* ]]; then
            f=$(relabel "$f" "$rel.$((k + 1))") || { echo "!! $1: couldn't be made release $rel.$((k + 1))"; exit 1; }
        fi
        echo "-- $f: the rebuild published (built against other libraries, Qt or Python than the published one)"
        return 0
    fi
    # (the fixed versions: agros-desktop, agros-welcome, agros-keyring, agros-nvidia, agros-wine; not compiled ones,
    # whose build differs with each compiler: agros-vmware's, agros-overlay-white's, agros-apps' and
    # agros-hyprbars' versions count the commits that touch what they're built from, so a change to them is always a
    # new version)
    # One versioned by the commits (a pkgver()) differs only if built differently from the same commit: a build that
    # isn't reproducible (it read something besides the repo), stopped here too rather than published over or hidden
    if [[ $f == agros-*-any.pkg.tar.zst && $(contents "$work/pub") != "$(contents "$f")" ]]; then
        local name
        name=$(bsdtar -xOf "$f" .PKGINFO 2>/dev/null | sed -n 's/^pkgname = //p')
        if grep -q '^pkgver()' "$root/packages/$name/PKGBUILD" 2>/dev/null; then
            echo "!! $f: built from the same commit as the published one, but its contents differ: packages/$name doesn't build reproducibly"
        else
            echo "!! $f changed but its version didn't: raise pkgver in packages/$name/PKGBUILD"
        fi
        diff <(contents "$work/pub") <(contents "$f") | head -20 || true  # (diff cut off by head: not the failure)
        exit 1
    fi
    mv -f "$work/pub" "$f" && mv -f "$work/pub.sig" "$f.sig" && chown builder: "$f" "$f.sig"
    echo "-- $f: the published file kept"
}
if [[ -n ${AGROS_PUBLISHED:-} && -z ${AGROS_SKIP_OWN:-} ]]; then
    for f in agros-*-any.pkg.tar.zst; do keep_published "$f"; done
fi

# A package that doesn't build (an AUR change, AgrOS's patch or Calamares changes no longer fitting, a download that
# failed) holds back: the published one is kept (its signature checked), with the packages of this repo it needs, and
# the rest goes out as usual, not the whole repo held up. Said in $AGROS_HELD ("<name>: <why>" each, for CI's issue).
# None published to keep (its first build): the build fails
# The AUR packages and CachyOS's installer built without compiler warnings: theirs (quickshell's hundreds), not
# AgrOS's to fix, and they buried the log. AgrOS's own packages (1.) built before, with them
cp /etc/makepkg.conf "$work/makepkg.conf"
printf '\nCFLAGS+=" -w"\nCXXFLAGS+=" -w"\n' >>/etc/makepkg.conf

# 2. The AUR packages, with paru (it builds the AUR dependencies too, in order, and adds them all to the repo)
if [[ -z ${AGROS_SKIP_AUR:-} ]]; then
    command -v paru >/dev/null || pacman -S --needed --noconfirm paru 2>/dev/null || {
        asb git clone -q https://aur.archlinux.org/paru-bin.git "$work/paru-bin"
        (cd "$work/paru-bin" && asb makepkg -si --noconfirm)
    }
    mapfile -t aur < <(grep -v '^\s*\(#\|$\)' "$root/aur/packages.txt")
    # PipeWire's JACK for what needs a "jack" (never jack2, which AgrOS doesn't install either)
    pacman -S --needed --noconfirm pipewire-jack >/dev/null
    # (an AUR build running node without listing it, spicetify-cli's did. Arch's: CachyOS's, first in pacman.conf,
    # can lag an Arch library's new version, and node then doesn't start (libsimdjson.so.34, November 2026))
    pacman -S --needed --noconfirm extra/nodejs >/dev/null
    # The keys AUR sources are signed with (papirus-folders' author, 1BA35B1B...: its PKGBUILD's validpgpkeys), kept in
    # the repo: the keyserver timed out (16 minutes, then the build failed)
    asb gpg --batch --import <"$root/ci/papirus-folders.asc" ||  # (read here: the builder may not read the checkout)
        echo "!! papirus-folders' signing key not imported: it won't build"
    asb mkdir -p /home/builder/.config/paru
    printf '[options]\nLocalRepo = agros\nSkipReview\nNoCheck\n' |
        asb tee /home/builder/.config/paru/paru.conf >/dev/null
    # The AUR packages CI holds, unbuilt (AGROS_AUR_HELD, ci/aur-maintainers.sh: their AUR maintainers changed days ago,
    # or the AUR no longer has them): their build files fenced off, each kept as published (keep_held, published.sh)
    aur_fence
    # (and those whose AUR build files moved since that check: AGROS_AUR_PINS, aur_pins_check)
    aur_pins_check
    fetch_why="its AUR build files couldn't be fetched, three tries a minute apart (the AUR down?)"
    # ninja's status lines for steps with no description (blank) left out
    # (and makepkg's note that it builds in the sources it unpacked: paru unpacks, then builds, always)
    aur_build() {
        asb paru -S --noconfirm --needed --localrepo=agros "${aur[@]}" 2>&1 |
            sed -u -e '/^\[[0-9]*\/[0-9]*\] *$/d' -e '/WARNING: Using existing \$srcdir\/ tree/d'
    }
    # Quickshell first, with AgrOS's fix (aur-agros-patch: the boot's rebuild on a new Qt adds it the same way), into
    # the repo: caelestia-shell's quickshell-git taken from it, by its name (CachyOS's noctalia-qs only claims it), not
    # built from the AUR without the fix. Its build files or the patch no longer fitting: the published one held. Nothing
    # it's built from changed: the published one kept, not built (reused, published.sh: 7 minutes)
    # (its build files not fetched, the AUR down: said as that, not as the fix; nor its own sources, Quickshell's git
    # server down: fetched before the build, src_fetch)
    why="AgrOS's fix (packages/agros-system/aur-patches) didn't build: has Quickshell fixed it itself?"
    src_why="its sources couldn't be downloaded, three tries a minute apart (Quickshell's git server down?)"
    keep_held quickshell-git || {
        { aur_clone quickshell-git "$work/quickshell-git" || { why=$fetch_why; false; }; } &&
        asb "$work/agros/packages/agros-system/aur-agros-patch" "$work/quickshell-git" quickshell-git &&
        { reused "$work/quickshell-git" ||
            { { src_fetch quickshell-git "$work/quickshell-git" || { why=$src_why; false; }; } &&
                (cd "$work/quickshell-git" && asb env PKGDEST="$out" makepkg -s --noconfirm); }; }; } ||
        hold quickshell-git "$why"
    asb repo-add -q "$out/agros.db.tar.gz" "$out"/quickshell-git-*.pkg.tar.zst
    pacman -Sy --noconfirm >/dev/null
    # caelestia-shell apart from the others, after them (4 minutes: kept when unchanged, as Quickshell), its AUR
    # dependencies (those no repo has) built with the others
    mapfile -t aur < <(printf '%s\n' "${aur[@]}" | grep -vx caelestia-shell)
    if [[ -z ${aur_held[caelestia-shell]:-} ]] && aur_clone caelestia-shell "$work/caelestia-shell"; then
        for d in $(cd "$work/caelestia-shell" && asb makepkg --printsrcinfo | sed -n 's/^\t\(depends\|makedepends\) = \([^<>=]*\).*/\2/p'); do
            pacman -Sp "$d" >/dev/null 2>&1 || [[ " ${aur[*]} " == *" $d "* ]] || aur+=("$d")
        done
    fi
    # (the held ones kept, not built: what needs them builds against those)
    left=()
    for p in "${aur[@]}"; do keep_held "$p" || left+=("$p"); done
    aur=("${left[@]}")
    # (the unchanged ones kept, not built: aur_unchanged, published.sh)
    aur_unchanged
    # (twice: a download that drops, GitHub's now and then, fails only its package; the second pass builds what's left)
    # One that still didn't build: the published one held, with what it needs
    ((${#aur[@]} == 0)) || aur_build || aur_build || true
    pacman -Sy --noconfirm >/dev/null
    why="it didn't build from the AUR (the build's log above)"
    [[ -d $work/caelestia-shell ]] || why=$fetch_why
    keep_held caelestia-shell || { [[ -d $work/caelestia-shell ]] && { reused "$work/caelestia-shell" ||
        (cd "$work/caelestia-shell" && asb env PKGDEST="$out" makepkg -s --noconfirm); }; } ||
        hold caelestia-shell "$why"
    for p in "${aur[@]}"; do
        out_has "${p#*/}" || hold "${p#*/}" "it didn't build from the AUR (the build's log above)"
    done
    # (built from other build files than CI checked: aur_pins_verify; a new AUR dependency: new_deps_hold)
    aur_pins_verify
    new_deps_hold
fi

# 3. CachyOS's installer, rebuilt against the libraries of today (CachyOS's own copy can lag behind an Arch update:
# built for Boost 1.91, it didn't start once Arch moved to 1.92). Its version a ".<calamares_rel>" above CachyOS's
# (below); the live ISO has it from [agros] (packages_desktop.x86_64). The partition names drawn in the theme's text
# colours, not black and grey (unreadable on AgrOS's dark installer); the package list's highlight gone on a click on
# no row (Qt's single selection keeps it, its extended one clears it); the language list's English names in the
# highlight's text colour on the highlighted row (drawn in the list's own, they were lost in the highlight); GRUB only,
# the bootloader page's choice gone; the welcome logo and the time zone map scaled to the window, centred (ci/calamares-
# layout.patch: the logo shared the room with a stretch and sat at the bottom, the map was a fixed 780x340 at the top)
# Plain text swaps, each checked after (the build fails when one no longer fits), and that patch (it not applying fails)
# Any change to the swaps, the patch or the pins below (calamares_pkgbuild, calamares_src) raises calamares_rel, with a
# line for it below holding their new checksum: an unchanged version would keep the old installer published, so the
# build fails when their checksum isn't the one recorded for this calamares_rel (each rel's line kept as it is: a new
# checksum under an old rel fails just the same). (7's line counts the pins since they joined the checksum, its
# installer unchanged: a pin moved on alone had its new build thrown away for the published one, silently)
if [[ -z ${AGROS_SKIP_AUR:-} ]]; then
    calamares_rel=9
    case $calamares_rel in
        5) calamares_sum=2db12fafcbd8 ;;
        6) calamares_sum=025bcfdf8226 ;;
        7) calamares_sum=4dd603b19be3 ;;
        8) calamares_sum=6df933dbc961 ;;
        9) calamares_sum=f7ab3c68f96d ;;
    esac
    # CachyOS's recipe as AgrOS last checked it (a commit of CachyOS-PKGBUILDS), and the installer's code at the commit
    # AgrOS last checked on that recipe's branch (calamares_src, for the recipe's #branch=), not their newest: a change of
    # theirs reaches AgrOS's installer only once looked at, these moved on and calamares_rel raised. (Their 5c2ef554
    # (Their 5c2ef554 moved the recipe to the cachyos branch and a new name, cachyos-calamares, unannounced; AgrOS followed once its
    # package list had no handheld group left, as that branch's installer installs every group, platform: or not. The recipe has
    # since moved back to the cachyos-dev branch, as cachyos-calamares-next, with cachyos-installer-libs-next: followed here.)
    # The weekly status (ci/status.sh) says when either has moved on
    calamares_pkgbuild=4eff11cae973620a3ac09518c30d204790c28b36
    calamares_src=4870029d08930f0e5c18d8c01e6e6ac4fb1f3acb
    # (not fetched: its build below finds no folder, and the published one is held)
    { asb git clone -q --no-checkout --depth 1 --filter=blob:none --sparse https://github.com/CachyOS/CachyOS-PKGBUILDS.git "$work/cachyos-pkgbuilds" &&
        (cd "$work/cachyos-pkgbuilds" && asb git fetch -q --depth 1 --filter=blob:none origin "$calamares_pkgbuild" &&
            asb git sparse-checkout set cachyos-calamares && asb git checkout -q "$calamares_pkgbuild"); } ||
        echo "!! CachyOS's PKGBUILDs couldn't be fetched (at $calamares_pkgbuild)"
    cat >"$work/calamares-labels" <<'SH'
    patch -Np1 -i "$startdir/calamares-layout.patch"
    sed -i -e 's/painter->setPen( Qt::black );/painter->setPen( palette().windowText().color() );/' -e 's/painter->setPen( Qt::gray );/painter->setPen( palette().placeholderText().color() );/' src/modules/partition/gui/PartitionLabelsView.cpp
    sed -i 's/^\( *\)ui->groupswidget->setModel( c->model() );$/&\n\1ui->groupswidget->setSelectionMode( QAbstractItemView::ExtendedSelection );/' src/modules/netinstall/NetInstallPage.cpp
    sed -i 's/^\( *index.data( Calamares::Locale::TranslationsModel::EnglishLabelRole ).toString()\) );$/\1, option.state \& QStyle::State_Selected ? QPalette::HighlightedText : QPalette::NoRole );/' src/modules/welcome/WelcomePage.cpp
    # GRUB only: the bootloader page's choice (none: AgrOS's installer has no such page) read as GRUB where the compiled
    # modules read it: the ZFS pool's GRUB compatibility, the partition page's GRUB settings and its BIOS hint, the
    # boot partition made on erase-disk (agros-iso's agros-calamares-config does the same for the Python modules)
    sed -i 's/gs->value( "packagechooser_bootloader" ).toString()/QStringLiteral( "grub" )/' \
        src/modules/zfs/ZfsJob.cpp src/modules/partition/Config.cpp src/modules/partition/PartitionViewStep.cpp \
        src/modules/partition/core/PartitionActions.cpp
    # Installed beside Windows (or replacing a partition): an EFI partition already there is used if it's at least the
    # minimum size (partition.conf's efi.minimumSize, agros-iso's agros-calamares-config), not refused below the size a
    # new one is made (512 MB): Windows makes its own 100 MB, and "Install alongside" stayed greyed out. GRUB needs a few
    # MB there (the kernels are on the system's partition)
    sed -i -e 's/PartUtils::isEfiFilesystemRecommendedSize( efiPartition )/PartUtils::isEfiFilesystemMinimumSize( efiPartition )/' \
        -e 's/Calamares::BytesToMiB( PartUtils::efiFilesystemRecommendedSize() )/Calamares::BytesToMiB( PartUtils::efiFilesystemMinimumSize() )/' \
        -e 's/is too small (recommended %1 MiB), please use manual partition/is too small (at least %1 MiB), please use manual partition/' \
        src/modules/partition/gui/ChoicePage.cpp
    # (each one checked: a CachyOS or Calamares change that moves a line fails the build, not a silent unchanged installer)
    grep -q 'palette().windowText().color()' src/modules/partition/gui/PartitionLabelsView.cpp &&
        grep -q 'palette().placeholderText().color()' src/modules/partition/gui/PartitionLabelsView.cpp &&
        grep -q 'setSelectionMode( QAbstractItemView::ExtendedSelection )' src/modules/netinstall/NetInstallPage.cpp &&
        grep -q 'QPalette::HighlightedText : QPalette::NoRole' src/modules/welcome/WelcomePage.cpp &&
        grep -q 'bootloader = QStringLiteral( "grub" )' src/modules/zfs/ZfsJob.cpp &&
        grep -q 'AgrOS: the map scaled to fit' src/modules/locale/timezonewidget/timezonewidget.cpp &&
        [[ $(grep -c 'PartUtils::isEfiFilesystemMinimumSize( efiPartition )' src/modules/partition/gui/ChoicePage.cpp) == 3 ]] &&
        ! grep -q 'efiFilesystemRecommendedSize' src/modules/partition/gui/ChoicePage.cpp &&
        ! grep -rq 'packagechooser_bootloader' src/modules --include=*.cpp ||
        { echo "AgrOS's changes to Calamares no longer fit (ci/build-repo.sh)"; return 1; }
SH
    cp "$root/ci/calamares-layout.patch" "$work/"  # (for the builder, who may not read the checkout)
    sum=$(printf '%s\n' "$calamares_pkgbuild" "$calamares_src" |
        cat - "$work/calamares-labels" "$work/calamares-layout.patch" | sha256sum | cut -c1-12)
    [[ $sum == "${calamares_sum:-}" ]] || {
        echo "!! The Calamares swaps or pins changed: raise calamares_rel to $((calamares_rel + 1)) and add its line," \
            "$((calamares_rel + 1))) calamares_sum=$sum ;; (ci/build-repo.sh)"
        exit 1
    }
    # calamares_modules <package>: each module its settings' sequences name (a "module@instance" by its module) built
    # into it. Calamares' CMake leaves out a module whose library is missing, saying nothing (cachyos-staging's gucc,
    # without the cachyos-installer library), and the installer then stops at that step
    calamares_modules() {
        local d m n=0 missing=()
        d=$(mktemp -d)
        bsdtar -xf "$1" -C "$d" || { rm -rf "$d"; return 1; }
        for m in $(find "$d" -name 'settings*.conf' -path '*calamares*' -exec awk '
            /^sequence:/ { on = 1; next }
            on && /^[^[:space:]#-]/ { on = 0 }
            on && /^[[:space:]]*-[[:space:]]*[A-Za-z0-9_.-]+(@[A-Za-z0-9_.-]+)?[[:space:]]*$/ {
                sub(/^[[:space:]]*-[[:space:]]*/, ""); sub(/[@[:space:]].*/, ""); print }' {} + | sort -u); do
            n=$((n + 1))
            [[ -f $d/usr/lib/calamares/modules/$m/module.desc ]] || missing+=("$m")
        done
        rm -rf "$d"
        # (the build taken out: the published one kept in its place, hold)
        ((n)) || { echo "!! ${1##*/}: no settings with a sequence of modules in it"; rm -f "$1" "$1.sig"; return 1; }
        ((${#missing[@]} == 0)) || { echo "!! ${1##*/}: its settings name modules it wasn't built with: ${missing[*]}"; rm -f "$1" "$1.sig"; return 1; }
    }
    # (CachyOS's own pkgrel with a dot already: not raised, and AgrOS's build would have CachyOS's version)
    # (it not building, AgrOS's changes no longer fitting: the published one held)
    (cd "$work/cachyos-pkgbuilds/cachyos-calamares" &&
        { grep -q '^pkgrel=[0-9]*$' PKGBUILD || { echo "!! cachyos-calamares: its pkgrel isn't a plain number"; false; }; } &&
        asb sed -i "s/^pkgrel=\([0-9]*\)$/pkgrel=\1.$calamares_rel/" PKGBUILD &&
        asb sed -i "s|^\(source=(calamares::\"git+\${url}.git\)#branch=cachyos-dev\")$|\1#commit=$calamares_src\")|" PKGBUILD &&
        { grep -q "#commit=$calamares_src\")$" PKGBUILD || { echo "!! cachyos-calamares: its source isn't the cachyos-dev branch any more"; false; }; } &&
        asb cp "$work/calamares-layout.patch" . &&
        asb sed -i -e "/^prepare() {/{n;r $work/calamares-labels" -e '}' PKGBUILD &&
        # (no prepare() to add them to: CachyOS's installer built without them, its checks with them, published as AgrOS's)
        { grep -qxF '    patch -Np1 -i "$startdir/calamares-layout.patch"' PKGBUILD ||
            { echo "!! cachyos-calamares: no prepare() { line for AgrOS's changes"; false; }; } &&
        { reused "$PWD" || asb env PKGDEST="$out" makepkg -s --noconfirm; } &&
        calamares_modules "$out"/cachyos-calamares-next-[0-9]*.pkg.tar.zst) ||
        hold cachyos-calamares-next "CachyOS's installer didn't build with AgrOS's changes (the build's log above)"
fi
cp "$work/makepkg.conf" /etc/makepkg.conf

make_db
# (what was held, for CI's issue)
if ((${#held[@]})); then printf '%s\n' "${held[@]}"; fi >"${AGROS_HELD:-/dev/null}"
rm -rf "$work" "$keydir"
ls -la "$out"

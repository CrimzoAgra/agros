#!/usr/bin/env bash
# ci/own-check.sh (CI's release, before the sign job signs and Pages publishes the whole out/ folder): a file in the
# repo job's output that is neither a package nor a signature (planted by an AUR build script, root there) must be
# refused, or it goes out on AgrOS's Pages site under the release, unchecked
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v bsdtar >/dev/null || { skipped "no bsdtar"; echo "skip own-check-extra (no bsdtar)"; exit 0; }
r=$t/repo
mkdir "$r"
# pkg <file> <name>: a package of that name, as tests/ci-own-check.sh makes them
pkg() {
    local s v=${1#"$2-"}; s=$(mktemp -d)
    printf 'pkgname = %s\npkgver = %s\n' "$2" "${v%-*}" >"$s/.PKGINFO"
    echo x >"$s/data"
    (cd "$s" && bsdtar -cf "$r/$1" --zstd .PKGINFO data)
    rm -rf "$s"
}
pkg agros-keyring-1-1-any.pkg.tar.zst agros-keyring
pkg quickshell-git-1-1-x86_64.pkg.tar.zst quickshell-git
sums=$(cd "$r" && sha256sum agros-keyring-1-1-any.pkg.tar.zst)
check() { AGROS_OWN_SUMS=$sums "$here/ci/own-check.sh" "$r" 2>&1; }
o=$(check) || fail "test setup: a good repo refused: $o"
# A page planted beside the packages: refused
printf '<script>alert(1)</script>\n' >"$r/index.html"
o=$(check) && fail "a planted non-package file (index.html) passed own-check, and would be published: $o"
echo "ok own-check-extra"

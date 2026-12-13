#!/usr/bin/env bash
# The Caelestia overlay against Caelestia's newest release (its newest v* tag, what the AUR's caelestia-shell builds and
# CI puts in [agros] next), its QML as it installs it: every feature fits. One that doesn't is lost on every machine the
# day that release goes out (or the release is held back for good). Needs the network; the release kept in
# ~/.cache/agros-tests by its tag (a tag never changes)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
repo=https://github.com/caelestia-dots/shell
tag=$(timeout 60 git ls-remote --tags --refs "$repo" 'v*' 2>/dev/null | sed 's|.*refs/tags/||' | sort -V | tail -1) || true
[[ -n $tag ]] || { skipped "Caelestia's releases couldn't be fetched"; echo "ok caelestia-release"; exit 0; }
cache=$_test_cache/caelestia-shell-$tag
if [[ ! -f $cache/CMakeLists.txt ]]; then
    rm -rf "$cache" && mkdir -p "${cache%/*}"
    timeout 120 git clone -q --depth 1 --branch "$tag" "$repo" "$cache" 2>/dev/null ||
        { rm -rf "$cache"; skipped "Caelestia $tag couldn't be fetched"; echo "ok caelestia-release"; exit 0; }
fi
# (the folders its CMakeLists.txt installs, as tests/caelestia-overlay.sh lays out Caelestia's main)
dirs=$(sed -n 's/^ *foreach(dir \(.*\))$/\1/p' "$cache/CMakeLists.txt")
[[ -n $dirs ]] || fail "Caelestia $tag: the folders it installs not found in its CMakeLists.txt"
mkdir "$t/src"
for d in $dirs shell.qml; do cp -R "$cache/$d" "$t/src/"; done
cp -as "$t/src" "$t/dst"
stub dots-settings 'echo "{}"'
out=$(DOTS_SETTINGS=$t/bin/dots-settings python3 "$here/.local/share/caelestia-overlay/patch.py" "$t/src" "$t/dst" 2>&1) || true
grep -q '^Traceback' <<<"$out" && fail "patch.py crashed on Caelestia $tag: $(tail -n3 <<<"$out")"
# (the features whose own anchors are gone, not those skipped only because they need one of them)
# (the four windows' members are said inside its one line, "...instead: <name>, <why>; <name>, <why>")
own=$(sed -e 's/ instead: /\n/' -e 's/; /\n/g' <<<"$out" | sed -e 's/^WARNING: //' -e 's/ skipped, this Caelestia/, this Caelestia/' |
    sed -n "s/^\(.*\), this Caelestia version doesn't fit the patch (\(.*\))$/\1 [\2]/p")
lost=$(grep -c '^WARNING' <<<"$out" || true)
[[ -z $own ]] || fail "Caelestia $tag doesn't fit $(wc -l <<<"$own") features ($lost warnings with those needing them): $(paste -sd';' <<<"$own")"
# (and none skipped otherwise: one whose patch failed on it)
[[ $lost == 0 ]] || fail "Caelestia $tag: $lost features skipped: $(grep '^WARNING' <<<"$out" | paste -sd';')"
echo "ok caelestia-release"

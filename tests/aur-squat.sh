#!/usr/bin/env bash
# ci/aur-maintainers.sh: an AUR package [agros] carries that the AUR deleted (its name then free for anyone to take)
# "keeps its last build for good: that one needs a person" (its header). Someone else registering the freed name must
# not be built from their files and signed by AgrOS's key 14 days later with nobody asked
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v jq >/dev/null || { skipped "no jq"; echo "skip aur-squat (no jq)"; exit 0; }
export GNUPGHOME=$t/gnupg
mkdir -m700 "$GNUPGHOME" "$t/site" "$t/bin"
gpg --batch --quiet --passphrase '' --quick-gen-key "agros <agros@agros.invalid>" ed25519 sign never >/dev/null 2>&1
gpg --batch --quiet --armor --export agros@agros.invalid >"$t/agros.asc" 2>/dev/null
# (curl: the AUR's RPC answered from $t/aur, "<name> <base> <maintainer>:<co>" lines; the site from $t/site; as
# tests/ci-aur-maintainers.sh's stand-in)
cat >"$t/bin/curl" <<'C'
#!/bin/bash
for a; do case $a in http*) url=$a ;; esac; done
o= w=
while (($#)); do case $1 in -o) o=$2; shift ;; -w) w=1 ;; esac; shift; done
if [[ $url == *aur.archlinux.org/rpc/* ]]; then
    grep -o 'arg\[\]=[^&]*' <<<"$url" | cut -d= -f2 | while read -r n; do
        read -r _ base who < <(awk -v n="$n" '$1 == n' "$T/aur") || continue
        jq -n --arg n "$n" --arg b "$base" --arg w "$who" '{Name: $n, PackageBase: $b,
            Maintainer: ($w | split(":")[0] | if . == "-" then null else . end),
            CoMaintainers: ($w | split(":")[1] | if . == "" then [] else split(",") end)}'
    done | jq -s '{type: "multiinfo", results: .}'
    exit 0
fi
f=$T/site/${url%%\?*}; f=$T/site/${f##*/}
if [[ -e $f ]]; then cp "$f" "$o"; code=200; else code=404; fi
if [[ -n $w ]]; then printf %s "$code"; else [[ $code == 200 ]] || exit 22; fi
C
chmod +x "$t/bin/curl"
names=$({ sed -e 's/#.*//' -e 's/[[:space:]]//g' -e 's|^.*/||' "$here/aur/packages.txt" | grep .; echo quickshell-git; } | LC_ALL=C sort -u)
for n in $names; do echo "$n $n someone:"; done >"$t/aur"
run() {
    PATH=$t/bin:$PATH T=$t AGROS_NOW=$1 AGROS_PUBKEY=$t/agros.asc "$here/ci/aur-maintainers.sh" https://agros.invalid/x86_64 \
        "$t/state" "$t/held" >"$t/log" 2>&1 || return 1
    cp "$t/state" "$t/site/agros-aur-maintainers"
    gpg --batch --quiet --yes -u agros@agros.invalid --detach-sign "$t/site/agros-aur-maintainers" 2>/dev/null
}
run 2026-11-01 || fail "test setup: $(cat "$t/log")"
# libcava deleted from the AUR: held for good
sed -i '/^libcava /d' "$t/aur"
run 2026-11-02 && grep -q '^libcava libcava gone from the AUR' "$t/held" || fail "test setup: a deleted one not held: $(cat "$t/held")"
# Someone else registers the freed name, and 15 days go by
echo 'libcava libcava squatter:' >>"$t/aur"
run 2026-11-03 || fail "$(cat "$t/log")"
run 2026-11-18 || fail "$(cat "$t/log")"
grep -q '^libcava ' "$t/held" ||
    fail "a deleted AUR package re-registered by someone else is built from their files after 14 days, nobody asked: $(grep '^libcava ' "$t/state")"
echo "ok aur-squat"

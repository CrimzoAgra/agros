#!/usr/bin/env bash
# rings.sh: AgrOS's two release rings on GitHub Pages. Every build CI puts out goes to the testing ring,
# <base>/x86_64-testing (machines with Settings' "Get updates early (testing)" on: agros-ring); the stable ring,
# <base>/x86_64 (every other machine, new installs, the ISO), gets a testing set once it has been there 24 hours with no
# newer one replacing it, or when the owner promotes it by hand (.github/workflows/rings.yml). A Pages deploy puts the
# whole site out, so each one fetches what it keeps from the site as published (ci/mirror.sh fetch: every signature
# checked against AgrOS's key, ci/agros.asc) and signs nothing
#   rings.sh latest <base>               the newest ring's address, which CI reads its own records back from:
#                                        <base>/x86_64-testing, or <base>/x86_64 while that has none yet (a 404)
#   rings.sh since <dir> <published>     <dir>/agros-testing-since, "<epoch> <fingerprint>": when this set (its packages'
#                                        file names and agros-approved) came to testing; <published>'s time kept while
#                                        it's the same set (CI's daily run of an unchanged commit)
#   rings.sh due <base> [<commit>]       due=true when testing has a set the stable ring hasn't, old enough (or, given
#                                        <commit>, testing's is that one's); due=false otherwise. A cheap look, nothing
#                                        checked: promote decides again
#   rings.sh publish <base> <out>        CI's publish: <out>/x86_64, this run's signed set, moved to <out>/x86_64-testing;
#                                        the stable ring as published fetched into <out>/x86_64 (none yet: a copy of the
#                                        testing set), testing's agros-arch-ok and agros-pass-time put over its own
#   rings.sh promote <base> <out> [<commit>]  both rings into <out>, testing's set as the stable one too, the stable ring's
#                                        pause (agros-pause) kept: given <commit> (by hand), only if testing's set is that
#                                        commit's; without, only once it has been in testing $AGROS_SOAK_HOURS (24) hours
#   rings.sh site <base> <out>           both rings as published into <out> (the pause's deploy)
# due and promote write promoted=/due= and commit=<testing's> to $GITHUB_OUTPUT (or stdout); each fails, said, on what
# it can't read or check
set -uo pipefail
usage="usage: rings.sh latest <base> | since <dir> <published> | due <base> [<commit>] | publish <base> <out> | promote <base> <out> [<commit>] | site <base> <out>"
root=$(cd "$(dirname "$0")/.." && pwd)
key=${AGROS_PUBKEY:-$root/ci/agros.asc}
gho=${GITHUB_OUTPUT:-/dev/stdout}
soak=${AGROS_SOAK_HOURS:-24}
die() { echo "::error::$*"; exit 1; }
w=$(mktemp -d) || exit 1
trap 'rm -rf "$w"' EXIT
# code <url>: its HTTP code, 000 when nothing answered (?t=: the current copy, not one Pages' CDN keeps 10 minutes)
code() { local c; c=$(curl -sS --retry 8 --retry-delay 15 -o "${2:-/dev/null}" -w '%{http_code}' "$1?t=$(date +%s)" 2>/dev/null) || c=000; echo "$c"; }
fetch() { "$root/ci/mirror.sh" fetch "$1" "$2" "$key" || die "$1 couldn't be fetched with every signature AgrOS's"; }
# records <url> <dir>: CI's own unsigned records, read only by CI and the weekly status, carried as published
records() {
    local f
    for f in agros-cpu-repos agros-flaky; do
        [[ $(code "$1/$f" "$2/$f") == 200 ]] || rm -f "$2/$f"
    done
}
# commit <agros.db>: the commit its agros-system was built from (r<count>.<commit>), as ci/newer.sh reads it
commit() {
    bsdtar -xOf "$1" 2>/dev/null |
        awk '$0 == "%NAME%" { getline; n = $0 } $0 == "%VERSION%" { getline; if (n == "agros-system") print }' |
        sed -n 's/^r[0-9]*\.\([0-9a-f]\{7,40\}\)-.*/\1/p' | head -n1
}
# same <want> <have>: the same commit, one at least 7 characters and the other starting with it
same() { [[ ${#1} -ge 7 && -n $2 && ($1 == "$2"* || $2 == "$1"*) ]]; }

case ${1:-} in
latest)
    base=${2:?$usage}
    case $(code "$base/x86_64-testing/agros.db") in
        200) echo "$base/x86_64-testing" ;;
        404) echo "$base/x86_64" ;;
        *) die "$base/x86_64-testing/agros.db couldn't be read" ;;
    esac
    ;;
since)
    dir=${2:?$usage} pub=${3:?$usage}
    shopt -s nullglob
    fp=$({ (cd "$dir" && printf '%s\n' *.pkg.tar* | grep -v '\.sig$' | LC_ALL=C sort); cat "$dir/agros-approved" 2>/dev/null; } |
        sha256sum | cut -d' ' -f1)
    read -r e f 2>/dev/null <"$pub"
    [[ ${e:-} =~ ^[0-9]+$ && ${f:-} == "$fp" ]] || e=$(date +%s)
    echo "$e $fp" >"$dir/agros-testing-since"
    echo "-- in testing since $(date -ud "@$e" '+%F %R') UTC"
    ;;
due)
    base=${2:?$usage} want=${3:-}
    [[ $(code "$base/x86_64-testing/agros-testing-since" "$w/t") == 200 ]] || die "testing's agros-testing-since couldn't be read"
    [[ $(code "$base/x86_64/agros-testing-since" "$w/s") =~ ^(200|404)$ ]] || die "the stable ring's agros-testing-since couldn't be read"
    read -r since _ <"$w/t"
    due=false
    if cmp -s "$w/t" "$w/s" 2>/dev/null; then echo "-- the stable ring has testing's set already"
    elif [[ -n $want ]]; then due=true
    elif [[ $since =~ ^[0-9]+$ ]] && (($(date +%s) - since >= soak * 3600)); then due=true
    else echo "-- testing's set has been there $((($(date +%s) - ${since:-0}) / 3600)) of $soak hours"; fi
    echo "due=$due" >>"$gho"
    ;;
publish)
    base=${2:?$usage} out=${3:?$usage}
    [[ -s $out/x86_64/agros.db && ! -e $out/x86_64-testing ]] || die "$out/x86_64 isn't a release to put out"
    mv "$out/x86_64" "$out/x86_64-testing" || exit 1
    case $(code "$base/x86_64/agros.db") in
        200) fetch "$base/x86_64" "$w/stable"; mv "$w/stable" "$out/x86_64" || exit 1 ;;
        404)
            echo "-- no stable ring published yet: the testing set is the stable one too"
            cp -a "$out/x86_64-testing" "$out/x86_64" && rm -f "$out/x86_64/agros-cpu-repos" "$out/x86_64/agros-flaky" || exit 1 ;;
        *) die "$base/x86_64/agros.db couldn't be read" ;;
    esac
    # (whether AgrOS's checks pass on Arch today is CI's word, not a build's: agros-check's 10 days, the ISO's day)
    for f in agros-arch-ok agros-pass-time; do
        rm -f "$out/x86_64/$f" "$out/x86_64/$f.sig"
        for g in "$f" "$f.sig"; do [[ ! -f $out/x86_64-testing/$g ]] || cp "$out/x86_64-testing/$g" "$out/x86_64/$g" || exit 1; done
    done
    echo "-- testing: this run's set; stable: as published ($(commit "$out/x86_64/agros.db"))"
    ;;
promote)
    base=${2:?$usage} out=${3:?$usage} want=${4:-}
    fetch "$base/x86_64-testing" "$w/testing"
    [[ -f $w/testing/agros-testing-since.sig ]] || die "testing's set has no signed agros-testing-since: how long it has been there isn't known"
    read -r since _ <"$w/testing/agros-testing-since"
    [[ $since =~ ^[0-9]+$ ]] || die "testing's agros-testing-since isn't a time"
    tc=$(commit "$w/testing/agros.db")
    echo "commit=$tc" >>"$gho"
    fetch "$base/x86_64" "$w/stable"
    if cmp -s "$w/testing/agros-testing-since" "$w/stable/agros-testing-since"; then
        echo "-- the stable ring has testing's set (${tc:-no commit}) already"
        echo "promoted=false" >>"$gho"
        exit 0
    fi
    if [[ -n $want ]]; then
        same "$want" "$tc" || die "testing has ${tc:-no commit}'s set, not $want's: nothing promoted"
    elif (($(date +%s) - since < soak * 3600)); then
        echo "-- testing's set (${tc:-no commit}) has been there $((($(date +%s) - since) / 3600)) of $soak hours: not yet"
        echo "promoted=false" >>"$gho"
        exit 0
    fi
    mkdir -p "$out" && cp -a "$w/testing" "$out/x86_64-testing" && cp -a "$w/testing" "$out/x86_64" || exit 1
    records "$base/x86_64-testing" "$out/x86_64-testing"
    # (the fleet's pause is the stable ring's own: it stays across a promotion, testing never has one)
    rm -f "$out/x86_64/agros-pause" "$out/x86_64/agros-pause.sig"
    for f in agros-pause agros-pause.sig; do [[ ! -f $w/stable/$f ]] || cp "$w/stable/$f" "$out/x86_64/$f" || exit 1; done
    echo "-- promoted: ${tc:-no commit}'s set, in testing since $(date -ud "@$since" '+%F %R') UTC, is the stable ring's"
    echo "promoted=true" >>"$gho"
    ;;
site)
    base=${2:?$usage} out=${3:?$usage}
    fetch "$base/x86_64-testing" "$w/testing"
    fetch "$base/x86_64" "$w/stable"
    mkdir -p "$out" && mv "$w/testing" "$out/x86_64-testing" && mv "$w/stable" "$out/x86_64" || exit 1
    records "$base/x86_64-testing" "$out/x86_64-testing"
    ;;
*) echo "$usage" >&2; exit 2 ;;
esac

#!/usr/bin/env bash
# ci/rings.sh (CI's publish job, the rings workflow): every build goes to the testing ring, the stable ring kept beside
# it as published (fetched with every signature checked; none yet: the testing set) with testing's word on Arch; a
# testing set promoted to the stable ring only once it has been there 24 hours (or by hand, only the commit named), the
# stable ring's pause kept across it, nothing promoted twice; CI's records read back from testing while it's there. A
# site here (curl a stand-in serving $t/site), signed with a key of the test's own
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v gpg >/dev/null && command -v bsdtar >/dev/null || { skipped "no gpg or bsdtar"; echo "ok ci-rings (skipped: no gpg or bsdtar)"; exit 0; }
export GNUPGHOME=$t/gnupg
mkdir -m700 "$GNUPGHOME"
gpg --batch --quiet --passphrase '' --quick-gen-key 'AgrOS test <test@agros.invalid>' default sign never >/dev/null 2>&1
gpg --batch --quiet --armor --export >"$t/key.asc"
export AGROS_PUBKEY=$t/key.asc
# (curl: -o's file from $t/site, its HTTP code with -w; 404 when missing, 503 for an address with $DOWN in it. Only
# the current copy asked for, a ?t= query past the CDN's)
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub curl 'o=/dev/stdout w=; while (($#)); do case $1 in -o) o=$2; shift ;; -w) w=1; shift ;; --retry|--retry-delay|--connect-timeout|-m) shift ;; https://*) u=$1 ;; esac; shift; done
[[ $u == *"?t="[0-9]* ]] || { [[ -z $w ]] || printf 000; exit 7; }
u=${u%%\?*}
if [[ -n ${DOWN:-} && $u == *"$DOWN"* ]]; then [[ -z $w ]] || printf 503; exit 0; fi
f='"$t"'/site/${u#https://site/}
if [[ -f $f ]]; then cp "$f" "$o"; [[ -z $w ]] || printf 200; elif [[ -n $w ]]; then printf 404; else exit 22; fi'
export PATH=$t/bin:$PATH
sign() { rm -f "$1.sig"; gpg --batch --quiet --detach-sign "$1"; }
# set <dir> <commit> [<since>]: a signed set built from that commit (agros-system r1.<commit>), in testing since <since>
set_() {
    local d=$1 s; s=$(mktemp -d)
    rm -rf "$d" && mkdir -p "$d"
    for p in "agros-system-r1.$2-1-any.pkg.tar.zst" app-1-1-x86_64.pkg.tar.zst; do echo "$p" >"$d/$p" && sign "$d/$p"; done
    mkdir "$s/a" "$s/b"
    printf '%%FILENAME%%\nagros-system-r1.%s-1-any.pkg.tar.zst\n\n%%NAME%%\nagros-system\n\n%%VERSION%%\nr1.%s-1\n\n' "$2" "$2" >"$s/a/desc"
    printf '%%FILENAME%%\napp-1-1-x86_64.pkg.tar.zst\n\n%%NAME%%\napp\n\n%%VERSION%%\n1-1\n\n' >"$s/b/desc"
    (cd "$s" && tar -czf "$d/agros.db" .) && sign "$d/agros.db"
    rm -rf "$s"
    echo "hyprland 0.58.0" >"$d/agros-approved" && sign "$d/agros-approved"
    echo "$2" >"$d/agros-arch-ok" && sign "$d/agros-arch-ok"
    echo "${3:-$(date +%s)} fp-$2" >"$d/agros-testing-since" && sign "$d/agros-testing-since"
}
rings() { "$here/ci/rings.sh" "$@" 2>&1; }
old=$(($(date +%s) - 25 * 3600)) young=$(($(date +%s) - 3600))

# latest: testing while it's there, the stable ring before; an answer that's neither fails
set_ "$t/site/x86_64" aaaaaaa
[[ $(rings latest https://site) == https://site/x86_64 ]] || fail "latest without a testing ring: not the stable one"
set_ "$t/site/x86_64-testing" bbbbbbb
[[ $(rings latest https://site) == https://site/x86_64-testing ]] || fail "latest: not the testing ring"
DOWN=x86_64-testing rings latest https://site >/dev/null && fail "latest: Pages answering 503 read as an answer"

# since: a new set now; the same set (its packages, its approved list) keeps the published time; another starts again
mkdir -p "$t/rel" && set_ "$t/rel" ccccccc
echo "123 x" >"$t/pub"
rings since "$t/rel" "$t/pub" >/dev/null
read -r e fp <"$t/rel/agros-testing-since"
(($(date +%s) - e < 60)) && [[ $fp =~ ^[0-9a-f]{64}$ ]] || fail "since: a new set not now: $e $fp"
echo "1000 $fp" >"$t/pub"
rings since "$t/rel" "$t/pub" >/dev/null && [[ $(cat "$t/rel/agros-testing-since") == "1000 $fp" ]] || fail "since: the same set's time not kept"
echo "hyprland 0.59.0" >>"$t/rel/agros-approved"
rings since "$t/rel" "$t/pub" >/dev/null && [[ $(cut -d' ' -f1 "$t/rel/agros-testing-since") != 1000 ]] || fail "since: a new approval kept the old time"

# publish: this run's set the testing ring; the stable ring as published, testing's day Arch passed over its own
set_ "$t/out/x86_64" ddddddd
out=$(rings publish https://site "$t/out") || fail "publish failed: $out"
[[ -f $t/out/x86_64-testing/agros-system-r1.ddddddd-1-any.pkg.tar.zst && -f $t/out/x86_64/agros-system-r1.aaaaaaa-1-any.pkg.tar.zst &&
    ! -e $t/out/x86_64/agros-system-r1.ddddddd-1-any.pkg.tar.zst ]] || fail "publish: not this run's set as testing, the published one as stable: $out"
[[ $(cat "$t/out/x86_64/agros-arch-ok") == ddddddd ]] && cmp -s "$t/out/x86_64/agros-arch-ok.sig" "$t/out/x86_64-testing/agros-arch-ok.sig" ||
    fail "publish: testing's agros-arch-ok not the stable ring's"
[[ $(cut -d' ' -f2 "$t/out/x86_64/agros-testing-since") == fp-aaaaaaa ]] || fail "publish: the stable ring's own files not kept"
[[ -z $(find "$t/out" -maxdepth 1 -type f) ]] || fail "publish: files beside the rings: $(ls "$t/out")"
# (none published yet: the testing set the stable one too)
rm -rf "$t/out" "$t/site/x86_64" && set_ "$t/out/x86_64" ddddddd
rings publish https://site "$t/out" >/dev/null && cmp -s "$t/out/x86_64/agros.db" "$t/out/x86_64-testing/agros.db" ||
    fail "publish with no stable ring: not the testing set"
# (a stable ring whose signature isn't AgrOS's: nothing put out)
set_ "$t/site/x86_64" aaaaaaa && echo x >>"$t/site/x86_64/app-1-1-x86_64.pkg.tar.zst"
rm -rf "$t/out" && set_ "$t/out/x86_64" ddddddd
rings publish https://site "$t/out" >/dev/null && fail "publish: a stable ring with a bad signature put out"
set_ "$t/site/x86_64" aaaaaaa

# due and promote: young, not yet; 24 hours, promoted; the stable ring's pause kept, testing's records with it
due() { rm -f "$t/gho"; GITHUB_OUTPUT=$t/gho rings due https://site "$@" >/dev/null && cat "$t/gho"; }
promote() { rm -rf "$t/out" "$t/gho"; GITHUB_OUTPUT=$t/gho rings promote https://site "$t/out" "$@"; }
set_ "$t/site/x86_64-testing" bbbbbbb "$young"
[[ $(due) == due=false ]] || fail "due: a young set"
out=$(promote) && grep -qx promoted=false "$t/gho" && grep -qx commit=bbbbbbb "$t/gho" && [[ ! -e $t/out ]] ||
    fail "promote: a set an hour in testing promoted: $out $(cat "$t/gho")"
[[ $(due bbbbbbb) == due=true ]] || fail "due: by hand, not due"
set_ "$t/site/x86_64-testing" bbbbbbb "$old"
[[ $(due) == due=true ]] || fail "due: 25 hours, not due"
printf '%s\n' "$(($(date +%s) + 86400))" "A bad update" >"$t/site/x86_64/agros-pause" && sign "$t/site/x86_64/agros-pause"
echo "# checked 2026-11-20" >"$t/site/x86_64-testing/agros-cpu-repos"
out=$(promote) && grep -qx promoted=true "$t/gho" || fail "promote: 25 hours, not promoted: $out"
for f in agros.db agros-approved agros-testing-since agros-system-r1.bbbbbbb-1-any.pkg.tar.zst.sig; do
    cmp -s "$t/site/x86_64-testing/$f" "$t/out/x86_64/$f" && cmp -s "$t/site/x86_64-testing/$f" "$t/out/x86_64-testing/$f" ||
        fail "promote: $f not testing's in both rings"
done
cmp -s "$t/site/x86_64/agros-pause.sig" "$t/out/x86_64/agros-pause.sig" && [[ ! -e $t/out/x86_64-testing/agros-pause ]] ||
    fail "promote: the stable ring's pause not kept, or put in testing"
[[ -f $t/out/x86_64-testing/agros-cpu-repos && ! -e $t/out/x86_64/agros-cpu-repos ]] || fail "promote: CI's records not kept in testing alone"
# (already the stable ring's: nothing to do)
cp "$t/site/x86_64-testing/agros-testing-since"* "$t/site/x86_64/"
[[ $(due) == due=false ]] || fail "due: a set the stable ring has"
out=$(promote) && grep -qx promoted=false "$t/gho" || fail "promote: a set the stable ring has promoted again: $out"
set_ "$t/site/x86_64" aaaaaaa
# By hand: the commit named, however young; another commit's, refused
set_ "$t/site/x86_64-testing" bbbbbbb "$young"
out=$(promote bbbbbbbcafe) && grep -qx promoted=true "$t/gho" || fail "promote by hand, testing's commit: not promoted: $out"
promote ccccccc >/dev/null && fail "promote by hand: another commit's set promoted"
promote bbb >/dev/null && fail "promote by hand: a commit of 3 characters taken"
# Testing's time unsigned, or its set's signatures bad: nothing promoted
set_ "$t/site/x86_64-testing" bbbbbbb "$old" && rm "$t/site/x86_64-testing/agros-testing-since.sig"
promote >/dev/null && fail "promote: testing's time not signed, promoted"
set_ "$t/site/x86_64-testing" bbbbbbb "$old" && echo "1 x" >"$t/site/x86_64-testing/agros-testing-since"
promote >/dev/null && fail "promote: testing's time changed after signing, promoted"

# site: both rings as published, testing's records with it
set_ "$t/site/x86_64-testing" bbbbbbb "$old" && echo "# checked 2026-11-20" >"$t/site/x86_64-testing/agros-cpu-repos"
rm -rf "$t/out" && rings site https://site "$t/out" >/dev/null && cmp -s "$t/site/x86_64/agros.db" "$t/out/x86_64/agros.db" &&
    cmp -s "$t/site/x86_64-testing/agros.db" "$t/out/x86_64-testing/agros.db" && [[ -f $t/out/x86_64-testing/agros-cpu-repos ]] ||
    fail "site: not both rings as published"

# The workflows: CI's records read back from the newest ring (ci/rings.sh latest, *ring) in every job that reads them;
# its publish fetches the stable ring and deploys in the group "pages", as the rings workflow's deploys do; the mirror
# copies both rings
python3 - "$here/.github/workflows" <<'PY' || fail "the workflows' rings: see above"
import json, re, sys, yaml
d = sys.argv[1]
ci = yaml.safe_load(open(f"{d}/ci.yml"))["jobs"]
rg = yaml.safe_load(open(f"{d}/rings.yml"))["jobs"]
mi = json.dumps(yaml.safe_load(open(f"{d}/mirror.yml")))
bad = []
for j in ("test", "agros", "aur", "repo", "release", "install", "install_held"):
    st = ci[j]["steps"]
    r = [i for i, s in enumerate(st) if "ci/rings.sh latest" in s.get("run", "")]
    co = [i for i, s in enumerate(st) if s.get("uses", "").startswith("actions/checkout@")]
    if len(r) != 1 or not co or r[0] < co[0]:
        bad.append(f"ci.yml: the {j} job doesn't read the newest ring (ci/rings.sh latest) after its checkout")
txt = json.dumps(ci)
if re.search(r"github\.io/\S*/x86_64\b(?!-)", txt) or "AGROS_PUBLISHED: ${{ vars.AGROS_PUBLISHED ||" in txt:
    bad.append("ci.yml reads the stable ring (x86_64) where its records are the testing ring's")
pub = ci["publish"]
if "ci/rings.sh publish" not in json.dumps(pub) or not any("deploy-pages" in s.get("uses", "") for s in pub["steps"]):
    bad.append("ci.yml's publish job doesn't keep the stable ring beside the testing one (ci/rings.sh publish) and deploy")
for name, job in [("ci.yml publish", pub), ("rings.yml promote", rg["promote"]), ("rings.yml pause", rg["pause"])]:
    c = job.get("concurrency", {})
    if c.get("group") != "pages" or c.get("cancel-in-progress") is not False:
        bad.append(f"{name}: its deploy not one at a time in the group pages")
if "deploy-pages" in json.dumps(ci["sign"]) or "upload-pages-artifact" in json.dumps(ci["sign"]):
    bad.append("ci.yml's sign job deploys: the stable ring not kept")
pr = json.dumps(rg["promote"])
if "ci/rings.sh promote" not in pr or "ci/newer.sh" not in pr or "AGROS_COMMIT" not in pr:
    bad.append("rings.yml: promote not through ci/rings.sh promote and ci/newer.sh on testing's commit")
if "x86_64-testing" not in mi or "Rings" not in mi:
    bad.append("mirror.yml doesn't mirror both rings, after the rings workflow too")
if "ci/rings.sh latest" not in mi:
    bad.append("mirror.yml fetches the testing ring before it's published (ci/rings.sh latest)")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
echo "ok ci-rings"

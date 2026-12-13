#!/usr/bin/env bash
# Every workflow in .github/workflows: a permissions block of its own (the token read-only unless a job says otherwise),
# never pull_request_target (a fork's code run with the secrets and a token that writes), no ${{ }} in a run: script
# (a branch name or an issue's title pasted into bash: passed through env: instead, as each one does), each job a
# time limit (a hang stopped, not run on to GitHub's 6 hours), and each curl there tried again (--retry), as is
# each sync through CachyOS's mirror list, of the published [agros] from Pages, and each git fetch from GitHub. And
# ci.yml's per-package gating and its shellcheck at a fixed release (below)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 - "$here"/.github/workflows/*.yml <<'PY' || fail "the workflows: see above"
import re, sys, yaml
bad = []
for path in sys.argv[1:]:
    name = path.rsplit("/", 1)[-1]
    w = yaml.safe_load(open(path))
    on = w.get(True, w.get("on"))  # (YAML reads a bare on: as true)
    events = on if isinstance(on, (list, str)) else list(on or {})
    if "pull_request_target" in events:
        bad.append(f"{name}: pull_request_target")
    if "permissions" not in w:
        bad.append(f"{name}: no permissions block (the token's default may write)")
    for jn, job in w["jobs"].items():
        if "timeout-minutes" not in job:
            bad.append(f"{name}: job {jn} has no timeout-minutes")
        for s in job.get("steps", []):
            if "${{" in s.get("run", ""):
                bad.append(f"{name}: job {jn}, step {s.get('name')}: ${{{{ }}}} in its run: (pass it through env:)")
            # (each download tried again: a server's hiccup failed the run, and opened the held issue for nothing)
            for line in s.get("run", "").splitlines():
                if not line.lstrip().startswith("#") and line.count("curl ") > line.count("--retry "):
                    bad.append(f"{name}: job {jn}, step {s.get('name')}: a curl without --retry: {line.strip()}")
            # (and each sync through CachyOS's mirror list: a mirror mid-sync fails it, see ci.yml)
            run = s.get("run", "").splitlines()
            for i, line in enumerate(run):
                retried = any("pacman -Syy" in l and "&& break" in l for l in run[i:i + 6])
                if "cachyos-mirrorlist|" in line and not retried:
                    bad.append(f"{name}: job {jn}, step {s.get('name')}: CachyOS's mirror list synced, not tried again")
        # (and each later sync in a job with CachyOS's mirror list, each sync of the published [agros] from Pages (a 503
        # for minutes now and then) and each git fetch or clone from GitHub: tried again too, in a loop, "&& break")
        cachy = False
        for s in job.get("steps", []):
            run = s.get("run", "")
            for line in run.splitlines():
                if line.lstrip().startswith("#"):
                    continue
                sync = re.search(r"pacman -S[a-z]*y", line) and (cachy or "github.io/agros" in run)
                fetch = re.search(r"git( -C \S+)? (fetch|clone)\b.*https://", line)
                if (sync or fetch) and "&& break" not in line:
                    bad.append(f"{name}: job {jn}, step {s.get('name')}: a download not tried again: {line.strip()}")
                if "cachyos-mirrorlist|" in line:
                    cachy = True
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
# CI's per-package gating (ci.yml): the test job hands on the new build that broke the tests (ci/test-passes.sh's hold=),
# held alone by the release (AGROS_HOLD_ONLY); the install job makes the release as the release job does when the tests
# all pass (the database), beside the tests, and install_held once they hold something back (their hold, the
# database), each with CachyOS's repo above Arch's, installs it for real (ci/install-test.sh), and the release holds
# what the one for its result fails with, after the tests' hold, before the database; the report says what couldn't be
# held
python3 - "$here"/.github/workflows/ci.yml <<'PY' || fail "ci.yml's gating: see above"
import json, sys, yaml
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
bad = []
needs = lambda j: [jobs[j].get("needs")] if isinstance(jobs[j].get("needs"), str) else jobs[j].get("needs", [])
idx = lambda steps, w: [i for i, s in enumerate(steps) if w in s.get("run", "")]
if jobs["test"].get("outputs", {}).get("hold") != "${{ steps.tests.outputs.hold }}":
    bad.append("the test job doesn't hand on which new build broke the tests (hold)")
rs = jobs["release"]["steps"]
for jn, held_too in (("install", False), ("install_held", True)):
    ins = jobs.get(jn)
    if not ins:
        bad.append(f"no {jn} job")
        continue
    st = ins["steps"]
    # (install: beside the tests, the release as it is when they all pass; install_held: after them, only when they
    # held something back, their hold applied)
    if held_too and ("test" not in needs(jn) or "needs.test.outputs.result != 'ok'" not in str(ins.get("if", ""))):
        bad.append("install_held doesn't wait for the tests, or runs when they all passed")
    if not held_too and "test" in needs(jn):
        bad.append("the install job waits for the tests (it runs beside them)")
    hold, db, it = idx(st, "build-repo.sh out/x86_64 --hold-new"), idx(st, "ci/repo-db.sh out/x86_64"), idx(st, "ci/install-test.sh out/x86_64")
    cachy = idx(st, "cachyos-mirrorlist")
    if len(hold) != int(held_too) or len(db) != 1 or len(it) != 1 or not (hold or [-1])[0] < db[0] < it[0]:
        bad.append(f"the {jn} job doesn't install the release as the release job makes it (the hold{'' if held_too else ' none'}, the database, then ci/install-test.sh)")
    else:
        if held_too:
            same = [s for s in rs if s.get("name") == st[hold[0]].get("name")]
            if st[hold[0]].get("env", {}).get("AGROS_HOLD_ONLY") != "${{ needs.test.outputs.hold }}" or \
                    not same or st[hold[0]] != same[0]:
                bad.append("install_held's hold not the release job's")
        if not cachy or cachy[0] > it[0]:
            bad.append(f"the {jn} job doesn't set CachyOS's repo up above Arch's before the install")
        if st[it[0]].get("id") != "install" or \
                ins.get("outputs", {}) != {"hold": "${{ steps.install.outputs.hold }}", "note": "${{ steps.install.outputs.note }}",
                                           "fails": "${{ steps.install.outputs.fails }}"}:
            bad.append(f"the {jn} job doesn't hand on what to hold, what to say and whether it fails (hold, note, fails)")
    if "secrets." in json.dumps(ins):
        bad.append(f"a secret in the {jn} job (it runs the packages' install scripts as root)")
# (the same steps in both, but the hold)
if jobs.get("install") and jobs.get("install_held") and \
        [s for s in jobs["install_held"]["steps"] if "--hold-new" not in s.get("run", "")] != jobs["install"]["steps"]:
    bad.append("install_held's steps not the install job's with the tests' hold")
# (built and tested on CachyOS's v3 repos above Arch's, as most machines have: Quickshell built for the Qt they run)
for j, first in (("agros", "ci/build-repo.sh"), ("repo", "ci/build-repo.sh"), ("test", "test-passes")):
    v3, at = idx(jobs[j]["steps"], "[cachyos-v3]"), idx(jobs[j]["steps"], first)
    if not v3 or not at or v3[0] > at[0]:
        bad.append(f"the {j} job doesn't set CachyOS's v3 repos up before {first}")
# (the test job's tools installed once CachyOS's repos are set up, from its v3 builds: before, each was downloaded and
# installed again by that step's -Syyuu, 502 MiB, about 50 s of every run)
tt = [i for i, x in enumerate(jobs["test"]["steps"]) if "qt6-declarative" in x.get("run", "") and "pacman -S" in x.get("run", "")]
v3t = idx(jobs["test"]["steps"], "[cachyos-v3]")
if len(tt) != 1 or not v3t or tt[0] < v3t[0]:
    bad.append("the test job's tools installed before CachyOS's repos are set up (each one twice)")
pick = "needs.test.outputs.result == 'ok' && needs.install.outputs.%s || needs.install_held.outputs.%s"
rif = str(jobs["release"].get("if", ""))
if not {"install", "install_held"} <= set(needs("release")) or "needs.install.result == 'success'" not in rif or \
        "(needs.test.outputs.result == 'ok' || needs.install_held.result == 'success')" not in rif:
    bad.append("the release doesn't wait for the install test (install's, and install_held's when the tests held something)")
held = [i for i, s in enumerate(rs) if s.get("env", {}).get("AGROS_HOLD_ONLY") == "${{ %s }}" % (pick % ("hold", "hold"))]
th = [i for i, s in enumerate(rs) if s.get("env", {}).get("AGROS_HOLD_ONLY") == "${{ needs.test.outputs.hold }}"]
db = idx(rs, "ci/repo-db.sh")
if len(held) != 1 or "build-repo.sh out/x86_64 --hold-new" not in rs[held[0]].get("run", "") or \
        rs[held[0]].get("env", {}).get("AGROS_HELD") != "/tmp/held/held" or not th or not db or not th[0] < held[0] < db[0]:
    bad.append("the release doesn't hold what a new install fails with (after the tests' hold, before the database, said in the held list)")
# (what the agros job holds of AgrOS's own, built with AVX-512: in the held list the report says, not in its log alone;
# added by the release, after the repo job's list is in, before it's handed on)
ab = [s for s in jobs["agros"]["steps"] if "ci/build-repo.sh out/x86_64" in s.get("run", "")]
f = ab[0].get("env", {}).get("AGROS_HELD") if ab else None
out = jobs["agros"].get("outputs", {}).get("held", "")
src = [s for s in jobs["agros"]["steps"] if f and f in s.get("run", "") and s.get("id") and out == "${{ steps.%s.outputs.held }}" % s["id"]]
hb = [i for i, s in enumerate(rs) if s.get("with", {}).get("name") == "held-build"]
oh = [i for i, s in enumerate(rs) if "${{ needs.agros.outputs.held }}" in s.get("env", {}).values() and ">>/tmp/held/held" in s.get("run", "")]
hu = [i for i, s in enumerate(rs) if s.get("with", {}).get("name") == "held" and "upload-artifact" in s.get("uses", "")]
if not f or not src or len(oh) != 1 or not hb or not hu or not hb[0] < oh[0] < hu[0]:
    bad.append("what the agros job holds of AgrOS's own isn't in the held list (AGROS_HELD, its held output, the release's list)")
# The AUR packages' maintainers read in a job of their own (aur), the repo job waiting for it alone, not for the agros
# job's build (2 minutes): its outputs what the repo job holds and the release publishes. AgrOS's own packages, the
# agros job's artifact, put beside the repo job's in each job that takes the repo, before its database is made (the
# release: before own-check.sh checks them against the agros job's sums)
au = jobs.get("aur", {})
if needs("repo") != ["aur"] or "ci/aur-maintainers.sh" not in json.dumps(au) or \
        any("aur-maintainers" in json.dumps(st) for st in jobs["agros"]["steps"]):
    bad.append("the repo job doesn't wait for the aur job alone (ci/aur-maintainers.sh there, not in the agros job)")
if [st for st in jobs["repo"]["steps"] if st.get("with", {}).get("name") == "agros"]:
    bad.append("the repo job waits for the agros job's packages")
rb = [st for st in jobs["repo"]["steps"] if "ci/build-repo.sh out/x86_64" in st.get("run", "")]
if not rb or rb[0].get("env", {}).get("AGROS_AUR_HELD") != "${{ needs.aur.outputs.held }}" or \
        "${{ needs.aur.outputs.state }}" not in [st.get("env", {}).get("STATE") for st in rs] or \
        au.get("outputs", {}) != {"state": "${{ steps.aur.outputs.state }}", "held": "${{ steps.aur.outputs.held }}",
                                  "pins": "${{ steps.aur.outputs.pins }}"} or \
        rb[0].get("env", {}).get("AGROS_AUR_PINS") != "${{ needs.aur.outputs.pins }}" or \
        "aur" not in needs("release") or "needs.aur.result == 'success'" not in str(jobs["release"].get("if", "")):
    bad.append("the aur job's outputs not what the repo job holds and the release publishes")
for jn in ("install", "install_held", "release"):
    st = jobs[jn]["steps"]
    un = idx(st, "ci/artifact.sh unpack /tmp/built-tar/built.tar out")
    dl = [i for i, x in enumerate(st) if x.get("with", {}) == {"name": "agros", "path": "out/x86_64"}]
    first = (idx(st, "ci/own-check.sh") if jn == "release" else []) + idx(st, "ci/repo-db.sh") + idx(st, "--hold-new")
    if "agros" not in needs(jn) or not un or len(dl) != 1 or not first or not un[0] < dl[0] < min(first):
        bad.append(f"the {jn} job doesn't put the agros job's packages beside the repo job's before reading them")
ts = jobs["test"]["steps"]
tr = [x.get("run", "") for x in ts if x.get("id") == "tests"]
tr = tr[0] if tr else ""
tdl = [i for i, x in enumerate(ts) if x.get("with", {}).get("name") == "agros"]
tst = [i for i, x in enumerate(ts) if x.get("id") == "tests"]
if not tdl or not tst or tdl[0] > tst[0] or not all(w in tr for w in ("cp /tmp/agros-own/agros-* /tmp/built/x86_64/", "ci/repo-db.sh /tmp/built/x86_64", "test-passes")) or \
        not tr.index("ci/artifact.sh unpack") < tr.index("cp /tmp/agros-own/") < tr.index("ci/repo-db.sh /tmp/built/x86_64") < tr.index("test-passes"):
    bad.append("the test job doesn't test the agros job's packages with the repo job's (in the database it tests)")
rp = jobs["report"]
if not {"install", "install_held"} <= set(needs("report")) or \
        rp["steps"][-1].get("env", {}).get("INSTALL") != "${{ %s }}" % (pick % ("note", "note")):
    bad.append("the report job doesn't say what a new install fails with (install's, or install_held's)")
# (the alert job last, after every other one, a job added later too; what it leaves to the held issue, only jobs the
# report job waits for, never the ISO's or the report job's own)
al = jobs.get("alert", {})
cov = set(str(al.get("steps", [{}])[-1].get("env", {}).get("COVERED", "")).split())
if set(needs("alert")) != set(jobs) - {"alert"} or "!cancelled()" not in str(al.get("if", "")) or \
        "ci/alert.sh" not in al.get("steps", [{}])[-1].get("run", "") or "toJSON(needs)" not in json.dumps(al):
    bad.append("no alert job after every other job, running whatever they did (ci/alert.sh, the jobs' results)")
if not cov or not cov <= set(needs("report")) or cov & {"iso", "report", "alert"}:
    bad.append(f"the alert job leaves to the held issue what it doesn't say: {sorted(cov)}")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
# Caelestia's dots' pin moved by CI itself (ci/dots-next.sh): the commit read in the test job before anything built is
# there (its packages' code runs as root later in that job, and could make a later step say anything), the tests'
# word only confirming it; the pin job, the only one whose token writes to the repo, runs nothing but the checkout,
# the pin's sed and git, after the run went out
python3 - "$here"/.github/workflows/*.yml <<'PY' || fail "the dots' pin: see above"
import json, sys, yaml
bad = []
for path in sys.argv[1:]:
    for jn, job in yaml.safe_load(open(path))["jobs"].items():
        if "write" in json.dumps(job.get("permissions", {}).get("contents", "")) and not (path.endswith("/ci.yml") and jn == "pin"):
            bad.append(f"{path.rsplit('/', 1)[-1]}: job {jn} writes to the repo (contents: write)")
jobs = yaml.safe_load(open([p for p in sys.argv[1:] if p.endswith("/ci.yml")][0]))["jobs"]
st = jobs["test"]["steps"]
at = lambda pred: next((i for i, s in enumerate(st) if pred(s)), None)
dots, built = at(lambda s: s.get("id") == "dots"), at(lambda s: s.get("with", {}).get("name") == "built")
tests = at(lambda s: s.get("id") == "tests")
if dots is None or "ci/dots-next.sh find" not in st[dots].get("run", "") or built is None or not dots < built:
    bad.append("the dots' next commit not read in the test job before what was built is there")
if tests is None or st[tests].get("env", {}).get("DOTS_NEXT") != "${{ steps.dots.outputs.next }}":
    bad.append("the tests not given the dots' next commit (DOTS_NEXT)")
o = jobs["test"].get("outputs", {})
if o.get("dots_next") != "${{ steps.dots.outputs.next }}" or o.get("dots") != "${{ steps.tests.outputs.dots }}":
    bad.append("the test job doesn't hand on the dots' next commit (dots_next) and the tests' word on it (dots)")
pin = jobs.get("pin", {})
cond = pin.get("if", "")
if not {"test", "publish"} <= set(pin.get("needs", [])) or "needs.publish.result == 'success'" not in cond or \
        "needs.test.outputs.dots == needs.test.outputs.dots_next" not in cond:
    bad.append("the pin job doesn't wait for the run to go out, or for the tests to have passed with that very commit")
runs = [s for s in pin.get("steps", []) if "run" in s]
if any(s.get("uses", "").split("@")[0] not in ("", "actions/checkout") for s in pin.get("steps", [])) or len(runs) != 1 or \
        runs[0].get("env", {}).get("NEXT") != "${{ needs.test.outputs.dots_next }}" or "ci/dots-next.sh pin " not in runs[0]["run"]:
    bad.append("the pin job runs more than the checkout and the pin's change, or pins what the tests said, not dots_next")
if "github-actions[bot]" in json.dumps(jobs) or (runs and "users.noreply.github.com" not in runs[0]["run"]):
    bad.append("a commit as github-actions[bot] (it shows among the repo's contributors), not as the owner's noreply")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
# A green push to main, as GitHub runs it: install_held skipped (the tests all passed), every other job able to run
# (pin too, on a day the dots move). A job whose if: has no status function (!cancelled(), always(), failure()) gets
# GitHub's success(), false once any job it needs, however far back, was skipped: sign, publish and pin had none, so
# from 2026-11-30 every green run skipped them and nothing went out for three days
python3 - "$here"/.github/workflows/ci.yml <<'PY' || fail "ci.yml on a green run: see above"
import re, sys, yaml
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
skipped = {"install_held"}
def needs(j):
    n = jobs[j].get("needs", [])
    return [n] if isinstance(n, str) else n
def above(j, seen=None):
    seen = set() if seen is None else seen
    for n in needs(j):
        if n not in seen:
            seen.add(n)
            above(n, seen)
    return seen
bad = []
for j in jobs:
    if j in skipped:
        continue
    cond = str(jobs[j].get("if", ""))
    if re.search(r"\b(always|cancelled|failure)\(\)", cond):
        continue
    gone = sorted(above(j) & skipped)
    if gone:
        bad.append("%s: skipped on every green run (its if: has no status function, and %s is skipped)" % (j, ", ".join(gone)))
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
# Shellcheck at a fixed release, its sum checked, in lint and in the tests alike: Arch's newest (pacman -S shellcheck)
# moved to 0.12 on 2026-12-07 and failed lint on unchanged code, nothing published for two days
python3 - "$here"/.github/workflows/ci.yml <<'PY' || fail "ci.yml's shellcheck: see above"
import re, sys, yaml
jobs = yaml.safe_load(open(sys.argv[1]))["jobs"]
bad = []
for jn in ("lint", "test"):
    steps = jobs[jn]["steps"]
    pinned = [s for s in steps if "SC_SHA256" in (s.get("env") or {})]
    if not pinned:
        bad.append(f"{jn}: no shellcheck at a fixed release")
    for s in pinned:
        if not re.fullmatch(r"v[0-9.]+", str(s["env"].get("SC_VERSION", ""))) or \
                not re.fullmatch(r"[0-9a-f]{64}", s["env"]["SC_SHA256"]) or "sha256sum -c" not in s["run"]:
            bad.append(f"{jn}: shellcheck's release or its sum not checked")
    for s in steps:
        for line in s.get("run", "").splitlines():
            if re.search(r"pacman .*-S", line) and re.search(r"\bshellcheck\b", line) or \
                    re.search(r"pkgs=\(.*\bshellcheck\b", line):
                bad.append(f"{jn}: shellcheck from pacman, Arch's newest: {line.strip()}")
for b in bad:
    print(b)
sys.exit(1 if bad else 0)
PY
echo "ok ci-workflows"

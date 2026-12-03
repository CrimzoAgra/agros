#!/usr/bin/env bash
# ci/alert.sh: a job on main that failed and that the held issue doesn't speak for (the ISO's start, the report job
# itself, a job added later) said in an issue of its own, the owner mentioned as it starts and then once a day at most
# while it lasts; closed once a run has none; what the held issue speaks for (the build, the tests, the release) left to
# it while the report job went through. gh is a stand-in
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v jq >/dev/null || fail "no jq"
mkdir -p "$t/bin"
# (the open issues in $t/open, the open one's title and body in $t/title and $t/viewbody; a written body kept in $t/body)
sed "s|@T@|$t|g" >"$t/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >>@T@/gh.log
case "$1 $2" in
  "issue list") cat @T@/open 2>/dev/null; true ;;
  "issue view") cat @T@/title @T@/viewbody 2>/dev/null; true ;;
  "issue create"|"issue edit") for a; do [[ $p == --body-file ]] && cp "$a" @T@/body; p=$a; done ;;
esac
GH
chmod +x "$t/bin/gh"
covered="lint agros repo test install install_held release sign publish"
# needs <job>=<result>...: the jobs' results as toJSON(needs) gives them, every other one a success
needs() {
    local j r out='{' kv
    for j in lint agros repo test install install_held release sign publish report iso; do
        r=success
        for kv; do [[ ${kv%%=*} != "$j" ]] || r=${kv#*=}; done
        out+="\"$j\": {\"result\": \"$r\", \"outputs\": {}},"
    done
    for kv; do [[ " $covered report iso " == *" ${kv%%=*} "* ]] || out+="\"${kv%%=*}\": {\"result\": \"${kv#*=}\"},"; done
    echo "${out%,}}"
}
# go <job>=<result>...: what was written to GitHub (not the lookups)
go() {
    rm -f "$t/gh.log" "$t/body"
    PATH=$t/bin:$PATH NEEDS=$(needs "$@") COVERED=$covered OWNER=owner AGROS_NOW=@1000000 RUN_URL=https://run AGROS_RETRY_WAIT=0 \
        "$here/ci/alert.sh" >/dev/null 2>&1 || echo "rc=$?"
    grep -v '^gh issue list\|^gh issue view\|^gh label' "$t/gh.log" 2>/dev/null || true
}
[[ -z $(go) ]] || fail "all through, none open: something written: $(go)"
# (the ISO's start failing: everything went out, the held issue closed; said here, the owner told)
[[ $(go iso=failure) == "gh issue create --label ci-failed --title CI failed: iso --body-file "* ]] ||
    fail "the ISO's start failing not said: $(go iso=failure)"
[[ $(head -n1 "$t/body") == "@owner **CI on main: iso failed**" ]] && grep -q "^- iso: agros-iso's ISO build wasn't started" "$t/body" &&
    grep -qx '<!-- agros-told:1000000 -->' "$t/body" || fail "the ISO's start failing: not said why, or the owner not told: $(cat "$t/body")"
# (what the held issue speaks for, the report job through: left to it)
[[ -z $(go test=failure) && -z $(go repo=failure publish=failure) ]] || fail "a failure the held issue says, said here too: $(go test=failure)"
# (the report job failed, or never ran: every failure said here)
[[ $(go test=failure report=failure) == "gh issue create --label ci-failed --title CI failed: report, test --body-file "* ]] &&
    grep -q '^- report: CI.s held issue wasn.t brought up to date' "$t/body" || fail "the report job failing not said, with the rest: $(go test=failure report=failure)"
[[ $(go repo=failure report=skipped) == *"--title CI failed: repo "* ]] || fail "a failure with the report job not run not said: $(go repo=failure report=skipped)"
# (a job added later, one the held issue knows nothing of: said)
[[ $(go newjob=failure) == *"--title CI failed: newjob "* ]] || fail "a new job's failure not said: $(go newjob=failure)"
# Open: brought up to date; the same failure within a day not told again, after a day told again; another failure
# said in a comment; once a run has none, closed
echo 7 >"$t/open"; echo "CI failed: iso" >"$t/title"; echo '<!-- agros-told:990000 -->' >"$t/viewbody"
out=$(go iso=failure)
[[ $out == "gh issue edit 7 --title CI failed: iso --body-file "* && $out != *comment* ]] && ! grep -q '@owner' "$t/body" &&
    grep -qx '<!-- agros-told:990000 -->' "$t/body" || fail "the same failure within a day: told again, or when not kept: $out $(cat "$t/body")"
echo '<!-- agros-told:913000 -->' >"$t/viewbody"
[[ $(go iso=failure) == *"gh issue comment 7 --body @owner Now **iso failed**: https://run" ]] || fail "a failure lasting a day: the owner not told again: $(go iso=failure)"
echo '<!-- agros-told:990000 -->' >"$t/viewbody"
[[ $(go iso=failure report=failure) == *"gh issue comment 7 --body Now **iso, report failed**: https://run" ]] ||
    fail "another failure not said in a comment: $(go iso=failure report=failure)"
[[ $(go) == "gh issue close 7 --comment CI's jobs went through again: https://run" ]] || fail "not closed once a run has none: $(go)"
# (a re-run of an older run: nothing said; the results unreadable: the job fails, nothing written)
rm -f "$t/gh.log"
PATH=$t/bin:$PATH NEWER=true NEEDS=$(needs iso=failure) "$here/ci/alert.sh" >/dev/null 2>&1 || fail "a re-run of an older run failed the job"
[[ ! -e $t/gh.log ]] || fail "a re-run of an older run said something: $(cat "$t/gh.log")"
PATH=$t/bin:$PATH NEEDS='not json' "$here/ci/alert.sh" >/dev/null 2>&1 && fail "unreadable results read as none failed"
[[ ! -e $t/gh.log ]] || fail "unreadable results: something written: $(cat "$t/gh.log")"
echo "ok ci-alert"

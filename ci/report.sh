#!/usr/bin/env bash
# CI's word on a run, as one GitHub issue (label "held"): opened, or brought up to date, when something was held back
# or nothing went out, or upstream's next release no longer fits AgrOS's changes (the report's AHEAD lines: nothing held,
# but a change to make before that release); closed, said why, once a run puts everything out with none of these. GitHub
# notifies of each (the repo's watchers: its owner; a new state of the open one in a comment, as an edit notifies no
# one), and the Friday status lists it while it's open. From the report
# job, gh with GH_TOKEN (issues: write). Environment:
#   RESULT   the tests' (ci/test-passes.sh): ok, hold-agros, hold-upstream, fail; empty: they didn't run
#   BUILD    the build job's result (success, failure...); RELEASE the release job's, the sign job's after it, or
#            Pages' deploy's after that
#   HELD     a file: what was held back, "<name>: <why>" each (build-repo.sh's AGROS_HELD: what didn't build, the new
#            build that broke the tests, one a new install fails with)
#   INSTALL  what the install test (ci/install-test.sh) found that holding couldn't help, or that it couldn't run: lines
#   REPORT   a file: the tests' report (test-passes.sh's AGROS_TEST_REPORT)
#   RUN_URL  this run's page
#   NEWER    true: the published repo was already a newer commit's (ci/newer.sh: this run a re-run of an older one),
#            nothing put out. Nothing said: the issue stays as the newer commit's run left it
#   LINT     the lint job's result (ci/lint.sh): failure, nothing tested, said as that
#   OWNER    who's told, mentioned (GitHub notifies a mention whatever their watch settings), when nothing went out:
#            once as it starts, then once a day at most while it lasts (main stayed red on 2026-11-29 and 30, said
#            only in an edit and one comment on a Heads-up issue open for days, and nobody noticed)
set -uo pipefail
shopt -s extglob
[[ ${NEWER:-} != true ]] || { echo "A newer commit's repo is already published: this run put nothing out, nothing said"; exit 0; }
# (both artifacts the report job downloads, a failed download let through, as a job that didn't run makes none: a
# release that went through made both, and one missing then read as nothing held, the issue closed as all out. The
# job fails instead, the issue as it was; the next run says it)
[[ ${RELEASE:-} != success ]] || { [[ -r ${HELD:-} && -r ${REPORT:-} ]] ||
    { echo "::error::the held list or the tests' report couldn't be read: CI's held issue left as it was"; exit 1; }; }
held=$(cat "${HELD:-/dev/null}" 2>/dev/null)
report=$(cat "${REPORT:-/dev/null}" 2>/dev/null)
ahead=$(grep '^    AHEAD ' <<<"$report")
install=${INSTALL:-}
# (GitHub refuses an issue's text over 65536 characters, every try, and the issue then went on saying an earlier run's:
# the tests' report that long, every test failing in all three passes with its why, cut short, said, its first lines
# kept. The whole of it is the run's report artifact)
if ((${#report} > ${AGROS_REPORT_MAX:-50000})); then
    report=$(awk -v max="${AGROS_REPORT_MAX:-50000}" '{ n += length($0) + 1 } n <= max { print; next } { cut++ }
        END { print "    ... cut short here, " cut " more lines: the run\047s report artifact has them all" }' <<<"$report")
fi
case ${BUILD:-}/${RESULT:-} in
    success/ok) state=ok ;;
    success/hold-agros) state="a new AUR build broke AgrOS's tests: held back (below), the published one kept" ;;
    success/hold-upstream) state="an Arch or CachyOS update broke AgrOS's tests: its Hyprland not approved, the new AUR builds held back, no new ISO" ;;
    success/fail) state="AgrOS's own code fails its tests: nothing published"
        # (a pass that couldn't run, ci/test-passes.sh's stopped: which side broke them isn't known)
        ! grep -q '^    !! ' <<<"$report" || state="the tests couldn't be run through (said below): nothing published" ;;
    success/) state="the tests didn't run to the end (a step before them failed): nothing published"
        [[ ${LINT:-} != failure ]] || state="shellcheck failed (ci/lint.sh, the lint job's log): nothing tested or published" ;;
    *) state="the repo didn't build (${BUILD:-not run}): nothing published" ;;
esac
# (tested, but not put out)
[[ ${BUILD:-}/${RESULT:-} != success/@(ok|hold-agros|hold-upstream) || ${RELEASE:-} == success ]] ||
    state="the release didn't go through (${RELEASE:-not run}): nothing published"
# again <command>...: tried up to three times (GitHub's API drops a call now and then). One that still fails fails the
# report job, so the run shows it and the Friday status says CI's last run failed; the next run tries again. (Never
# read as no issue open: that opened a second one beside it, or left one open with the run saying all went out)
again() {
    local i
    for i in 1 2 3; do
        "$@" && return 0
        ((i == 3)) || sleep "${AGROS_RETRY_WAIT:-20}"
    done
    echo "::error::gh ${2:-} ${3:-} failed three times: CI's held issue not brought up to date" >&2
    return 1
}
# (every open one: a second one, from a create GitHub made but answered as failed, closed beside the first)
open=$(again gh issue list --label held --state open --json number -q '.[].number') || exit 1
read -r first others <<<"$(paste -sd' ' <<<"$open")"
# A check against upstream's next release that couldn't fetch it says nothing either way: it keeps an open issue open
# (closed, it said all was well, unchecked) but opens none (a fetch's hiccup opened one, the next run closed it, a
# notification each, nothing to do)
unfetched=$(grep "couldn't be fetched" <<<"$ahead")
ahead=$(grep -v "couldn't be fetched" <<<"$ahead")
[[ -z $first || -z $unfetched ]] || ahead+=${ahead:+$'\n'}$unfetched
# What only the daily run tries (Arch's own builds ahead of CachyOS's, Caelestia's dots' next commit: its lines end
# "(the daily run's)") a push's run doesn't: what the open issue has of it kept, not read as gone (closed by each push,
# opened again each night, a notification each)
if [[ -n $first && ${GITHUB_EVENT_NAME:-schedule} != schedule ]]; then
    daily=$(again gh issue view "$first" --json body -q .body) || exit 1
    daily=$(grep "^    AHEAD .* (the daily run's)$" <<<"$daily" | awk '!seen[$0]++')
    if [[ -n $daily ]]; then
        ahead+=${ahead:+$'\n'}$daily
        report+=${report:+$'\n'}"- Kept from the last daily run (a push's run doesn't try these):"$'\n'"$daily"
    fi
fi
if [[ $state == ok && -z $held && -z $ahead && -z $install ]]; then
    for n in $open; do
        again gh issue close "$n" --comment "Everything built and passed again: $RUN_URL" || exit 1
    done
    echo "All out"
    exit 0
fi
title="Held back"
if [[ $state == ok && -n $held ]]; then
    state="built and tested, but some packages were held back (below): the published ones kept"
elif [[ $state == ok && -n $install ]]; then
    state="a new install of the release didn't go through (below), and holding a package couldn't help: it went out" title=Heads-up
elif [[ $state == ok ]]; then
    state="upstream's next release no longer fits AgrOS's changes: everything went out, nothing held" title=Heads-up
fi
# Nothing out (main red): the owner mentioned as it starts, and again once a day at most while it lasts (when last, a
# comment in the body, unseen: the body is written again each run, so one there says the last run put nothing out too)
now=$(date -u -d "${AGROS_NOW:-now}" +%s)
view='' told='' tell=''
# (the open one's title and body, read once; not read: its title taken as new, said in a comment, the owner told)
[[ -z $first ]] || view=$(gh issue view "$first" --json title,body -q '.title + "\n" + .body' 2>/dev/null) || view=
was=${view%%$'\n'*}
if [[ $state == *": nothing "*published ]]; then
    told=$(sed -n 's/.*<!-- agros-told:\([0-9]*\) -->.*/\1/p' <<<"$view" | tail -n1)
    owner=${OWNER:-${GITHUB_REPOSITORY_OWNER:-}}
    if [[ -n $owner ]] && { [[ -z $told ]] || ((now - told >= 86400)); }; then tell="@$owner " told=$now; fi
else
    told=
fi
body=$(mktemp)
{
    echo "$tell**$state**"
    echo
    echo "Run: $RUN_URL"
    if [[ -n $held ]]; then
        echo
        echo "**Held back** (the published version kept, the rest went out):"
        sed 's/^/- /' <<<"$held"
    fi
    if [[ -n $install ]]; then
        echo
        echo "**A new install** (ci/install-test.sh; the release went out as it is):"
        sed 's/^/- /' <<<"$install"
    fi
    if [[ -n $report ]]; then
        echo
        echo "**Tests:**"
        echo "$report"
    fi
    echo
    echo "This issue is updated by each run, and closes itself once one puts everything out again, with nothing of upstream's next release to adapt."
    [[ -z $told ]] || echo "<!-- agros-told:$told -->"
} >"$body"
gh label create held --color D93F0B --description "CI held something back" --force >/dev/null 2>&1 || true
title="$title: ${state%%:*}"
rc=0
if [[ -n $first ]]; then
    # (an edit notifies no one: a new state, a Heads-up turned into nothing published, also said in a comment, which
    # GitHub notifies of, as is the owner's mention. Its title not read: said, as a new one)
    again gh issue edit "$first" --title "$title" --body-file "$body" || rc=1
    ((rc)) || [[ $was == "$title" && -z $tell ]] || again gh issue comment "$first" --body "${tell}Now **$state**: $RUN_URL" || rc=1
    for n in $others; do again gh issue close "$n" --comment "A second copy of #$first: said there" || rc=1; done
else
    again gh issue create --label held --title "$title" --body-file "$body" || rc=1
fi
rm -f "$body"
exit "$rc"

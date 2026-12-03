#!/usr/bin/env bash
# CI's last word on a run on main (ci.yml's alert job, after every other): a job that failed and that the held issue
# (ci/report.sh) doesn't speak for, said in an issue of its own (label "ci-failed"), the owner mentioned as it starts
# and then once a day at most while it lasts (ci/told.sh); closed by itself once a run has none. The held issue speaks for
# a failed build, tests or release (it says nothing went out, and tells the owner), but not for the ISO's start failing
# (the AGROS_ISO_TOKEN secret expired: everything went out, and only the Friday status said the ISO wasn't started),
# nor for the report job's own failure (the held issue then not brought up to date), nor for a job added later. gh with
# GH_TOKEN (issues: write). Environment:
#   NEEDS    the jobs' results, ${{ toJSON(needs) }}: {"<job>": {"result": "success|failure|cancelled|skipped", ...}}
#   COVERED  the jobs the held issue speaks for when the report job went through (space between)
#   NEWER    true: a re-run of an older run (ci/newer.sh): nothing said, the issue as the newer runs left it
#   RUN_URL  this run's page; OWNER who's told
set -uo pipefail
[[ ${NEWER:-} != true ]] || { echo "A newer commit's repo is already published: nothing said"; exit 0; }
# shellcheck disable=SC2034  # (told.sh's again says it)
issue="CI's failed-job issue"
# shellcheck source=told.sh
. "$(dirname "$0")/told.sh"
needs=${NEEDS:-}
failed=$(jq -r '[to_entries[] | select(.value.result == "failure") | .key] | sort | .[]' <<<"$needs") &&
    report=$(jq -er '.report.result // "none"' <<<"$needs") ||
    { echo "::error::the jobs' results couldn't be read (NEEDS)"; exit 1; }
# (sorted: the same failures, the same title, whatever order GitHub gives the jobs in. The report job through: what it
# speaks for left to it; failed itself, or not run: every failed job said here)
if [[ $report == success ]]; then
    failed=$(grep -vxF -f <(tr ' ' '\n' <<<"${COVERED:-}" | sed '/^$/d') <<<"$failed")
fi
lines=()
for j in $failed; do
    case $j in
        iso) lines+=("iso: agros-iso's ISO build wasn't started, the packages went out (the AGROS_ISO_TOKEN secret expired or lost its access, or Pages slow to serve the database? Its log says)") ;;
        report) lines+=("report: CI's held issue wasn't brought up to date (GitHub's API?): what went out or was held not said there") ;;
        *) lines+=("$j: failed (its log says why)") ;;
    esac
done
open=$(again gh issue list --label ci-failed --state open --json number -q '.[].number') || exit 1
read -r first others <<<"$(paste -sd' ' <<<"$open")"
if ((${#lines[@]} == 0)); then
    for n in $open; do again gh issue close "$n" --comment "CI's jobs went through again: $RUN_URL" || exit 1; done
    exit 0
fi
names=$(paste -sd' ' <<<"$failed")
title="CI failed: ${names// /, }"
view='' told='' tell=''
[[ -z $first ]] || view=$(gh issue view "$first" --json title,body -q '.title + "\n" + .body' 2>/dev/null) || view=
told "$view"
body=$(mktemp)
trap 'rm -f "$body"' EXIT
{
    echo "$tell**CI on main: ${names// /, } failed**"
    echo
    echo "Run: $RUN_URL"
    echo
    printf -- '- %s\n' "${lines[@]}"
    echo
    echo "This issue is updated by each run on main, and closes itself once one has none of these failing."
    echo "<!-- agros-told:$told -->"
} >"$body"
gh label create ci-failed --color B60205 --description "A CI job failed that the held issue doesn't say" --force >/dev/null 2>&1 || true
rc=0
if [[ -n $first ]]; then
    again gh issue edit "$first" --title "$title" --body-file "$body" || rc=1
    ((rc)) || [[ ${view%%$'\n'*} == "$title" && -z $tell ]] ||
        again gh issue comment "$first" --body "${tell}Now **${names// /, } failed**: $RUN_URL" || rc=1
    for n in $others; do again gh issue close "$n" --comment "A second copy of #$first: said there" || rc=1; done
else
    again gh issue create --label ci-failed --title "$title" --body-file "$body" || rc=1
fi
exit "$rc"

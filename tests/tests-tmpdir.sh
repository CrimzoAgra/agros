#!/usr/bin/env bash
# The tests leave nothing in the machine's /tmp: a test's mktemp outside $t (a stand-in's, a helper's) made a folder
# there each run, never removed (63 after a day of runs). Each test run with TMPDIR a folder of its own: empty after
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
left=()
for name in ci-repo-db ci-own-check; do
    mkdir "$t/tmp-$name"
    TMPDIR=$t/tmp-$name bash "$here/tests/$name.sh" >"$t/$name.out" 2>&1 </dev/null || fail "$name failed: $(tail -3 "$t/$name.out")"
    [[ -z $(ls -A "$t/tmp-$name") ]] || left+=("$name: $(ls -A "$t/tmp-$name" | paste -sd' ')")
done
((${#left[@]} == 0)) || fail "left in /tmp: $(printf '%s; ' "${left[@]}")"
echo "ok tests-tmpdir"

#!/usr/bin/env bash
# ci/news.sh (CI's release job: what's new, for Settings' Updates page): the commits that change something on a machine,
# by release (r<commits>, as agros-system's version counts them), newest first, their subjects plain text; one that
# changes only CI, the tests, the docs or the manual left out. In a throwaway repo of the test's own
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
r=$t/repo
mkdir -p "$r/ci" "$r/tests" "$r/docs" "$r/manual" "$r/.local/bin"
cp "$here/ci/news.sh" "$r/ci/"
g() { git -C "$r" -c user.name=t -c user.email=t@t -c commit.gpgsign=false "$@"; }
g init -q
commit() { echo "$RANDOM" >>"$r/$1" && g add -A && g commit -qm "$2"; }
commit ci/x 'CI only'
commit .local/bin/a 'Updates: a fix'
commit tests/x.sh 'A test only'
commit docs/how-it-works.md 'Docs only'
commit manual/12-updates.md 'Manual only'
commit .local/bin/b 'Login <b>screen</b> & more'
"$r/ci/news.sh" "$t/news" || fail "news.sh failed"
[[ $(cat "$t/news") == $'r6\tLogin bscreen/b  more\nr2\tUpdates: a fix' ]] || fail "not the machine's changes by release: $(cat -A "$t/news")"
echo "ok ci-news"

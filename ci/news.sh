#!/usr/bin/env bash
# news.sh <file>: what's new in AgrOS, for Settings' Updates page (agros-news): the last 200 commits on main that change
# something on a machine (not only CI, the tests, the docs or the manual), "<release><TAB><subject>" lines, newest
# first, <release> the r<commits> of that commit (agros-system's version counts them the same way). CI's release job
# writes it beside the database; the sign job signs it with the rest (ci/sign-repo.sh), and machines take it only with
# that signature. Needs main's history (the release job's checkout, fetch-depth 0)
set -euo pipefail
out=$(realpath -m "${1:?usage: news.sh <file>}")
cd "$(dirname "$0")/.."
# (subjects plain text alone, no markup: the page shows them as they are)
git log -n 200 --format='%H %s' HEAD -- . ':(exclude)ci' ':(exclude)tests' ':(exclude).github' ':(exclude)docs' \
    ':(exclude)manual' ':(exclude).agent' ':(exclude,glob)**/*.md' |
    while read -r hash subject; do
        printf 'r%s\t%s\n' "$(git rev-list --count "$hash")" "$(tr -cd "A-Za-z0-9 @._+=:,;/()'!?%#*-" <<<"$subject")"
    done >"$out"

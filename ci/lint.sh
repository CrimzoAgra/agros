#!/usr/bin/env bash
# Shellcheck over AgrOS's shell scripts: CI's lint job, and the pre-push hook (.githooks/pre-push, set up with
# `git config core.hooksPath .githooks`), so a warning stops the push instead of failing CI's next run (main stayed red
# on 2026-11-29 and 30 over three warnings). The files split over the CPUs, a shellcheck for each 16
set -uo pipefail
cd "$(dirname "$0")/.." || exit
sc() { xargs -0 -P"$(nproc)" -n16 shellcheck "$@"; }
rc=0
# Every shell script in .local, the packages, system/ and ci/ (by its shebang, so a new one is never left out; a sourced
# .sh has none), and the session's environment files (sh, sourced by uwsm)
scripts=() shebang='^#!.*(/|env )(ba|da)?sh( |$)'
while IFS= read -r -d '' f; do
    first=
    [[ $f == *.sh ]] || IFS= read -r first <"$f" 2>/dev/null || true
    [[ $f == *.sh || $first =~ $shebang ]] && scripts+=("$f")
done < <(find .local/bin .local/share packages system ci .githooks -type f -print0)
printf '%s\0' "${scripts[@]}" .config/uwsm/env.d/*.sh | sc -S warning || rc=1
# The tests (their own .shellcheckrc: what they source followed)
printf '%s\0' tests/*.sh tests/fixtures/*.sh | sc -S warning || rc=1
# (pacman's install scriptlets, mkinitcpio's install hook and drop-in: bash, with no shebang to go by)
printf '%s\0' packages/*/*.install packages/agros-boot/{plymouth-title-font,mkinitcpio-plymouth.conf,mkinitcpio-snapshot-overlay.conf} |
    sc -S warning -s bash || rc=1
# The PKGBUILDs (bash, sourced by makepkg: its variables set or read by it, its functions run in $srcdir)
printf '%s\0' packages/*/PKGBUILD | sc -S warning -s bash -e SC2034,SC2154,SC2164 || rc=1
# auto-update at every level, as tests/auto-update-install.sh checks the script it makes from it (found here, not a
# quarter of an hour into the test job)
shellcheck -s bash packages/agros-system/auto-update || rc=1
# The tests' own lint of pipelines into grep -q under pipefail (tests/no-pipefail-grep-q.sh, a quarter of a second):
# here too, not only in the test job half an hour in (main red on 2026-11-30 for one of lint.sh's own lines). Where
# there's a Python to run it (Git Bash on Windows may have none: left to CI)
if python3 -c '' 2>/dev/null; then
    tests/no-pipefail-grep-q.sh || rc=1
fi
exit "$rc"

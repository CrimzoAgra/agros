#!/usr/bin/env bash
# ci/dots-next.sh: the commit of Caelestia's dots CI tries the pin on, main's newest one 3 days old or more, newer than
# the pin and after it in main's history; none when the pin is that one, when the pin isn't in main's history, or when
# the dots can't be fetched; and the pin moved to it, that line alone, refused when it moved meanwhile. A made-up dots
# repo with dated commits
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/repo/ci" "$t/repo/packages/agros-hyprland-settings"
cp "$here/ci/dots-next.sh" "$t/repo/ci/"
d=$t/dots
git init -q -b main "$d"
# commit <day>: one more commit on main, committed that day; its id
commit() {
    echo "$1" >>"$d/f"
    git -C "$d" add f
    GIT_COMMITTER_DATE="$1T12:00:00Z" GIT_AUTHOR_DATE="$1T12:00:00Z" git -C "$d" -c user.name=t -c user.email=t@t \
        -c commit.gpgsign=false commit -qm "$1"
    git -C "$d" rev-parse HEAD
}
commit 2026-11-20 >/dev/null
a=$(commit 2026-11-01) c=$(commit 2026-11-25) e=$(commit 2026-11-29)
pinned() { printf '%s\n' "pkgname=agros-hyprland-settings" "_dots=$1" 'source=("x#commit=${_dots}")' \
    >"$t/repo/packages/agros-hyprland-settings/PKGBUILD"; }
next_of() { AGROS_DOTS_REPO=$d AGROS_NOW=2026-11-30T12:00:00Z AGROS_RETRY_WAIT=0 "$t/repo/ci/dots-next.sh" find 2>"$t/err"; }
pinned "$a"
# (the 29th's 1 day old, the 25th's 5: the 25th's)
[[ $(next_of) == "$c" ]] || fail "not main's newest commit 3 days old: $(next_of) ($(cat "$t/err"))"
pinned "$c"
[[ -z $(next_of) ]] && grep -q "is main's newest commit 3 days old" "$t/err" || fail "the pin, already that one, moved: $(cat "$t/err")"
# (the pin newer than that one: never moved back)
pinned "$e"
[[ -z $(next_of) ]] || fail "the pin moved back to an older commit"
# (a pin not in main's history: off main on purpose, or main rewritten)
git -C "$d" checkout -q -b side "$a"
x=$(commit 2026-11-02)
git -C "$d" checkout -q main
pinned "$x"
[[ -z $(next_of) ]] && grep -q "isn't in main's history" "$t/err" || fail "a pin off main moved, or not said: $(cat "$t/err")"
# (not fetched: nothing, said, not a failure)
pinned "$a"
out=$(AGROS_DOTS_REPO=$t/nowhere AGROS_RETRY_WAIT=0 "$t/repo/ci/dots-next.sh" find 2>"$t/err") ||
    fail "dots not fetched: a failure"
[[ -z $out ]] && grep -q "couldn't be fetched" "$t/err" || fail "dots not fetched: not said, or something tried: $out"
# pin: that line moved, the rest as it was; refused when it's no longer the one tried from, or not a commit
cp "$t/repo/packages/agros-hyprland-settings/PKGBUILD" "$t/before"
"$t/repo/ci/dots-next.sh" pin "$c" "$a" || fail "pin refused"
diff <(sed "s/^_dots=$a\$/_dots=$c/" "$t/before") "$t/repo/packages/agros-hyprland-settings/PKGBUILD" >/dev/null ||
    fail "pin changed more than its line: $(cat "$t/repo/packages/agros-hyprland-settings/PKGBUILD")"
"$t/repo/ci/dots-next.sh" pin "$e" "$a" 2>/dev/null && fail "the pin moved meanwhile, yet moved again"
grep -qx "_dots=$c" "$t/repo/packages/agros-hyprland-settings/PKGBUILD" || fail "a refused pin changed the file"
"$t/repo/ci/dots-next.sh" pin 'x; rm -rf /' 2>/dev/null && fail "a pin that isn't a commit taken"
echo "ok ci-dots-next"

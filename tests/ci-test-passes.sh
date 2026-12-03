#!/usr/bin/env bash
# ci/test-passes.sh: which side broke the tests. All pass on this run's [agros]: ok; those that failed pass with the
# published [agros]: hold-agros, and which new build broke them (each tried alone, those tests alone run again), held
# with what needs it; then on Arch as of the last good day: hold-upstream; else fail. Each pass runs those that failed
# first, then every test (what it ran: "all"). pacman and the tests are stand-ins, which fail as $BROKEN says (built, published, today, a new build)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/repo/ci" "$t/repo/tests" "$t/bin" "$t/repo/packages/agros-hyprland-settings"
cp "$here/ci/test-passes.sh" "$here/ci/dots-next.sh" "$t/repo/ci/"
echo "_dots=$(printf 'a%.0s' {1..40})" >"$t/repo/packages/agros-hyprland-settings/PKGBUILD"
printf '[core]\nInclude = x\n[agros]\nServer = https://example.invalid/old\n' >"$t/pacman.conf"
: >"$t/mirrorlist"
# mkdb <db> <name>-<version>[:<needs>,...[:<provides>,...]]...: a sync database
mkdb() {
    local db=$1 d p n v; shift
    d=$(mktemp -d "$t/db.XXXX")
    for p; do
        n=${p%%:*} v=${p%%:*} && v=${v##*-} n=${n%-*}
        p+=::
        mkdir "$d/$n-$v-1"
        printf '%%FILENAME%%\n%s-%s-1-x86_64.pkg.tar.zst\n\n%%NAME%%\n%s\n\n%%DEPENDS%%\n%s\n\n%%PROVIDES%%\n%s\n\n' "$n" "$v" \
            "$n" "$(cut -d: -f2 <<<"$p" | tr ',' '\n')" "$(cut -d: -f3 <<<"$p" | tr ',' '\n')" >"$d/$n-$v-1/desc"
    done
    (cd "$d" && bsdtar -czf "$db" -- *)
}
# (this run's [agros]: new Caelestia, Quickshell (which Caelestia needs, by what it provides), CLI and a meta package
# that needs Caelestia, not installed here; the published one's; what's installed here)
mkdir -p "$t/dbs"
mkdb "$t/dbs/built.db" 'caelestia-shell-2:quickshell>=2,glibc' 'quickshell-git-2::quickshell=2' caelestia-cli-2 \
    'caelestia-meta-2:caelestia-shell' spicetify-1 agros-system-9
mkdb "$t/dbs/published.db" 'caelestia-shell-1:quickshell' 'quickshell-git-1::quickshell=1' caelestia-cli-1 \
    'caelestia-meta-1:caelestia-shell' spicetify-1 agros-system-8
printf '%s\n' caelestia-cli caelestia-shell glibc quickshell-git spicetify-not >"$t/here"
# (pacman: the [agros] it syncs, the database its Server names; fails while that's the one $PACFAIL names, a download
# that failed. -U puts this run's builds in ($t/installed), -Suu takes them out, -Q what's installed here)
sed "s|@T@|$t|g" >"$t/bin/pacman" <<'S'
#!/bin/bash
srv=$(sed -n 's|^Server = ||p' @T@/pacman.conf) && srv=${srv##*/}
case $1 in
    -Sy*) [[ ! -s @T@/mirrorlist ]] || srv=archive
        echo "$srv $*" >>@T@/syncs
        if [[ -n $PACFAIL && $srv == "${PACFAIL%:once}" ]]; then
            [[ $PACFAIL == *:once && -e @T@/failed-once ]] || { touch @T@/failed-once; exit 1; }
        fi
        [[ ! -e @T@/dbs/$srv.db ]] || cp @T@/dbs/$srv.db @T@/sync/agros.db ;;
    -U) for f in "${@:2}"; do [[ $f == -* ]] || { f=${f##*/}; echo "${f%-*-*-*}" >>@T@/installed; }; done ;;
    -Suu) : >@T@/installed ;;
    -Q) grep -qx "$2" @T@/here ;;
    -Qq) sort -u @T@/here @T@/installed ;;
esac
S
printf '#!/bin/sh\nshift 2\nexec "$@"\n' >"$t/bin/runuser"
# (the stand-in tests: hypr-api and lutris; they fail where $BROKEN names the [agros] or the Arch they run on, or a new
# build installed (all those installed here with this run's [agros], a trial's alone: "lutris@a+b", only both), and pass
# saying upstream's next release doesn't fit where it names main: the line a test makes for it, lib.sh's ok_line;
# "crash": run.sh itself fails, naming none. $t/flaky: a trial's failure once only)
ahead "no longer fits main"; ahead x
ok_line test "2 left out" >"$t/main-line"
sed "s|@T@|$t|g" >"$t/repo/tests/run.sh" <<'S'
#!/bin/bash
echo "${*:-all}" >>@T@/ran
trap -p INT >>@T@/int
[[ -z ${tree+x} ]] || echo "$tree" >>@T@/tree-seen
[[ " $BROKEN " != *" crash "* ]] || exit 3
agros=$(sed -n "s/^Server = //p" @T@/pacman.conf) arch=$(cat @T@/mirrorlist)
agros=${agros##*/}
if [[ $agros == built ]]; then inst=$(printf '%s\n' caelestia-cli caelestia-shell quickshell-git); else inst=$(cat @T@/installed 2>/dev/null); fi
for n in ${*:-hypr-api lutris}; do
    br=
    case " $BROKEN " in *" $n@$agros "* | *" $n@today "*) [[ -n $arch && " $BROKEN " != *" $n@always "* ]] || br=1 ;; esac
    # (archnew: Arch's own builds, CachyOS's v3 repos not above them)
    [[ " $BROKEN " != *" $n@archnew "* ]] || grep -q '^\[cachyos-v3\]' @T@/pacman.conf || br=1
    # (dots: the tree this runs from has the pin moved to Caelestia's dots' next commit, DOTS_NEXT; what the ci user's
    # variables.lua said then kept)
    if [[ -n $DOTS_NEXT ]] && grep -qx "_dots=$DOTS_NEXT" "$(dirname "$0")/../packages/agros-hyprland-settings/PKGBUILD"; then
        cat "$CI_HOME/.config/hypr/variables.lua" "$DOTS_DIR/hypr/variables.lua" >@T@/dots-seen 2>&1
        [[ " $BROKEN " != *" $n@dots "* ]] || br=1
    fi
    for w in $BROKEN; do
        [[ $w == "$n@"* ]] || continue
        all=1
        for p in ${w#*@}; do grep -qx "$p" <<<"$inst" || all=; done
        [[ ${w#*@} != *+* ]] || { all=1; IFS=+ read -ra ps <<<"${w#*@}"; for p in "${ps[@]}"; do grep -qx "$p" <<<"$inst" || all=; done; }
        [[ -z $all ]] || br=1
    done
    if [[ -n $br && $agros != built && -e @T@/flaky ]]; then
        if [[ -e @T@/flaky-seen ]]; then br=; else touch @T@/flaky-seen; fi
    fi
    if [[ -n $br ]]; then echo "FAIL $n: broken"
    elif [[ " $BROKEN " == *" $n@main "* ]]; then sed "s/^ok test /ok $n /" @T@/main-line
    else echo "ok $n"; fi
done
S
chmod +x "$t/bin/"* "$t/repo/tests/run.sh"
# (the daily run's, not the push's CI itself runs this test in)
export GITHUB_EVENT_NAME=schedule
# (no next commit of Caelestia's dots but the one below: CI's test step has its own DOTS_NEXT, and with it each run
# here tried that commit on CI's real /tmp/dots and GitHub, 2.5 times as long)
export DOTS_NEXT=
# go <BROKEN> [<day>]: the result line, what ran (a line per pass, or trial: the tests it ran)
go() {
    rm -f "$t/ran" "$t/out" "$t/flaky-seen" "$t/failed-once" "$t/syncs"; : >"$t/mirrorlist"; : >"$t/installed"
    sed -i 's|^Server = .*|Server = https://example.invalid/old|' "$t/pacman.conf"
    # (the published repo's database signatures, as an earlier sync leaves them)
    mkdir -p "$t/sync"; touch "$t/sync/agros.db.sig" "$t/sync/agros.files.sig" "$t/sync/core.db"
    BROKEN=$1 AGROS_RETRY_WAIT=0 PATH=$t/bin:$PATH PACMAN_CONF=$t/pacman.conf PACMAN_SYNC=$t/sync MIRRORLIST=$t/mirrorlist GITHUB_OUTPUT=$t/out \
        AGROS_TEST_REPORT=$t/report "$t/repo/ci/test-passes.sh" file:///built https://example.invalid/published "${2:-}" \
        >/dev/null 2>&1 || true
    echo "$(grep '^result=' "$t/out") | $(paste -sd'|' "$t/ran")"
}
# holds: the hold= lines of the last go
holds() { sed -n '/^hold<<EOF$/,/^EOF$/p' "$t/out" | sed '1d;$d'; }
[[ $(go "") == "result=ok | all" ]] || fail "all passing: not ok: $(go "")"
! grep -q "Caelestia's dots' next commit" "$t/report" || fail "a next commit of Caelestia's dots tried, none given: $(cat "$t/report")"
# (no stale database signature left for the unsigned built repo: pacman refused its new database with the old .sig)
go "" >/dev/null
[[ ! -e $t/sync/agros.db.sig && ! -e $t/sync/agros.files.sig && -e $t/sync/core.db ]] ||
    fail "[agros]'s old database signatures left, or another repo's file taken: $(ls "$t/sync")"
# (the published [agros] fixes lutris: this run's AUR builds broke it; every test run again. Each new build installed
# here then tried alone, lutris alone run: none fails it, so not found which, every new build held (no hold= line))
[[ $(go "lutris@built") == "result=hold-agros | all|lutris|all|lutris|lutris|lutris" ]] || fail "broken by this run's [agros]: $(go "lutris@built")"
grep -q 'FAIL lutris' "$t/report" || fail "the report doesn't say what failed: $(cat "$t/report")"
[[ -z $(holds) ]] && grep -q '^    not found which one (each passes alone: .*): every new AUR build held$' "$t/report" ||
    fail "none found to have broken them, and not all held, said: $(holds) $(cat "$t/report")"
# Which one: Caelestia's new build breaks lutris (tried with Quickshell's, which it needs; twice), the others pass alone,
# then every test with them together: Caelestia held, with the meta package that needs it (not installed here); the CLI
# and Quickshell go out. Not the spicetify build the published one has, nor AgrOS's own
[[ $(go "lutris@caelestia-shell") == "result=hold-agros | all|lutris|all|lutris|lutris|lutris|lutris|all" ]] ||
    fail "the new build that broke them not looked for: $(go "lutris@caelestia-shell")"
[[ $(holds) == "caelestia-meta: it needs caelestia-shell's new build, held"$'\n'"caelestia-shell: its new build fails AgrOS's tests lutris (they pass with the published one)" ]] ||
    fail "not the new build that broke them held, with what needs it: $(holds)"
grep -q '^    caelestia-shell: fails lutris, twice$' "$t/report" && grep -q '^    held: caelestia-meta, caelestia-shell; the other new builds go out (every test passes with caelestia-cli quickshell-git)$' "$t/report" ||
    fail "which one broke them not in the report: $(cat "$t/report")"
# (Quickshell's broke it: Caelestia, tried with it, fails too: held as needing it)
go "lutris@quickshell-git" >/dev/null
[[ $(holds) == "caelestia-meta: it needs caelestia-shell's new build, held"$'\n'"caelestia-shell: it needs quickshell-git's new build, held"$'\n'"quickshell-git: its new build fails AgrOS's tests lutris (they pass with the published one)" ]] ||
    fail "a dependency that broke them: not held with what needs it: $(holds)"
# (only two together fail it, a failure that doesn't come again, too many to try, the others together failing: not
# found, every new build held)
for c in "lutris@caelestia-cli+quickshell-git|each passes alone" "flaky lutris@caelestia-shell|caelestia-shell's failed lutris, then passed: by chance" \
    "many lutris@caelestia-shell|3 new builds, more than AGROS_TRIALS=3 tries" \
    "lutris@caelestia-shell hypr-api@caelestia-cli+quickshell-git|the others together fail hypr-api"; do
    b=${c%%|*}; rm -f "$t/flaky"
    [[ $b != flaky\ * ]] || { touch "$t/flaky"; b=${b#flaky }; }
    if [[ $b == many\ * ]]; then r=$(AGROS_TRIALS=3 go "${b#many }"); else r=$(go "$b"); fi
    [[ $r == result=hold-agros\ * && -z $(holds) ]] && grep -qF "    not found which one (${c#*|}" "$t/report" ||
        fail "not found which one ($b), not said, or some held: $r $(holds) $(cat "$t/report")"
done
rm -f "$t/flaky"
# (one that passed on this run's [agros] fails on the published one, which a hold would put out beside this commit's
# own packages: an overlay changed for the new Caelestia, on the old one): not a hold
[[ $(go "hypr-api@built lutris@published") == "result=fail | all|hypr-api|all" ]] ||
    fail "a test failing only on the published [agros] not run before holding it: $(go "hypr-api@built lutris@published")"
# (broken on today's Arch, whatever [agros]; fine on the last good day's Arch)
[[ $(go "hypr-api@today" 2026/11/14) == "result=hold-upstream | all|hypr-api|hypr-api|all" ]] || fail "broken by an Arch update: $(go "hypr-api@today" 2026/11/14)"
grep -qx 'Server = https://archive.archlinux.org/repos/2026/11/14/$repo/os/$arch' "$t/mirrorlist" || fail "not on Arch's snapshot of that day: $(cat "$t/mirrorlist")"
# (those that failed still failing in a pass: that pass fails, the other tests not run again, said: a run where AgrOS's
# own code failed ran every test three times, 17 minutes)
[[ $(go "hypr-api@today hypr-api@always" 2026/11/14) == "result=fail | all|hypr-api|hypr-api" ]] || fail "AgrOS's own break not a failure, or every test run again: $(go "hypr-api@today hypr-api@always" 2026/11/14)"
grep -qx '    (the other tests not run again: these still fail)' "$t/report" || fail "the other tests not run again: not said: $(cat "$t/report")"
[[ $(go "hypr-api@today") == "result=fail | all|hypr-api" ]] || fail "no last good day: not a failure"
grep -q '^    !! no day Arch last passed on .*: not known which side' "$t/report" || fail "no last good day not said: $(cat "$t/report")"
# (run.sh failing with no test named (runuser refused, run.sh cut off): not "all passed", which approves Hyprland)
[[ $(go crash) == "result=fail | all" ]] || fail "the tests not run read as all passed: $(go crash)"
# (upstream's next release not fitting: no failure, said in the report once, after what failed, whatever the result)
[[ $(go "lutris@main") == "result=ok | all" ]] || fail "upstream's main not fitting: not ok: $(go "lutris@main")"
grep -qx '    AHEAD lutris: no longer fits main; x' "$t/report" || fail "upstream's main not fitting not in the report: $(cat "$t/report")"
[[ $(go "lutris@main hypr-api@built") == "result=hold-agros | all|hypr-api|all|hypr-api|hypr-api|hypr-api" ]] || fail "with upstream's main not fitting: $(go "lutris@main hypr-api@built")"
[[ $(grep -c AHEAD "$t/report") == 1 && $(tail -n1 "$t/report") == "    AHEAD lutris: no longer fits main; x" ]] ||
    fail "upstream's main not said once, at the end: $(cat "$t/report")"
[[ $(go "lutris@main hypr-api@today hypr-api@always" 2026/11/14) == "result=fail | all|hypr-api|hypr-api" ]] ||
    fail "AgrOS's own break not a failure with a test saying upstream's main doesn't fit"
# (a pass that couldn't install, a download failed: nothing out, and said in the report, not read as AgrOS's code)
[[ $(PACFAIL=published go "lutris@built") == "result=fail | all" ]] ||
    fail "the published [agros] not installing: not a failure: $(PACFAIL=published go "lutris@built")"
grep -q "^    !! the published \[agros\] didn't install: not known which side" "$t/report" ||
    fail "an install that failed not in the report: $(cat "$t/report")"
# (a download that failed once, the archive's or the published [agros]'s: tried again, the pass run; the archive's
# without pacman's download timeout, which its slow answers tripped. Failing every time: tried three times, stopped)
[[ $(PACFAIL=published:once go "lutris@built") == "result=hold-agros | all|lutris|all|lutris|lutris|lutris" ]] ||
    fail "the published [agros] failing once: not tried again: $(PACFAIL=published:once go "lutris@built")"
[[ $(PACFAIL=archive:once go "hypr-api@today" 2026/11/14) == "result=hold-upstream | all|hypr-api|hypr-api|all" ]] ||
    fail "Arch's archive failing once: not tried again: $(PACFAIL=archive:once go "hypr-api@today" 2026/11/14)"
grep -q '^archive .*--disable-download-timeout' "$t/syncs" || fail "the archive's sync with pacman's download timeout: $(cat "$t/syncs")"
[[ $(PACFAIL=archive go "hypr-api@today" 2026/11/14) == "result=fail | all|hypr-api" && $(grep -c '^archive ' "$t/syncs") == 3 ]] ||
    fail "Arch's archive failing each time: not tried three times, then stopped: $(cat "$t/syncs")"
# On CachyOS's v3 repos above Arch's (as CI's build tools set them up): all passing, the tests once more on Arch's own
# builds (the v3 repos out): what fails there an AHEAD line, still ok, CachyOS's put back after (the gate approves what's
# installed); nothing failing there, nothing said. On Arch as of the last good day: the v3 repos out (no dated snapshots)
cp "$t/pacman.conf" "$t/pacman.conf.plain"
v3conf() {
    { printf '%s\n' '[options]' 'Architecture = x86_64 x86_64_v3' '[cachyos-v3]' 'Include = v3' '[cachyos-core-v3]' 'Include = v3'
        cat "$t/pacman.conf.plain"; } >"$t/pacman.conf"
}
v3conf
[[ $(go "lutris@archnew") == "result=ok | all|all" ]] || fail "failing on Arch's own builds only: not ok, or not tried there: $(go "lutris@archnew")"
grep -qx "    AHEAD lutris: fails on Arch's own builds, ahead of CachyOS's v3 rebuilds of them: broken (the daily run's)" "$t/report" ||
    fail "failing on Arch's own builds not said: $(cat "$t/report")"
grep -qx '\[cachyos-v3\]' "$t/pacman.conf" && grep -qx 'Architecture = x86_64 x86_64_v3' "$t/pacman.conf" && [[ $(tail -n1 "$t/syncs") == *-Syyuu* ]] ||
    fail "CachyOS's v3 repos not put back after: $(cat "$t/pacman.conf") $(cat "$t/syncs")"
v3conf
[[ $(go "") == "result=ok | all|all" ]] && ! grep -q AHEAD "$t/report" || fail "nothing failing on Arch's own builds, yet said: $(cat "$t/report")"
# A push's run (not the daily one): that advisory pass left to the daily run, said so
v3conf
[[ $(GITHUB_EVENT_NAME=push go "lutris@archnew") == "result=ok | all" ]] && ! grep -q AHEAD "$t/report" &&
    grep -qx "    (on Arch's own builds: tried in the daily run)" "$t/report" ||
    fail "a push's run tried Arch's own builds, or didn't say it left them: $(GITHUB_EVENT_NAME=push go "lutris@archnew") $(cat "$t/report")"
v3conf
[[ $(go "hypr-api@today" 2026/11/14) == "result=hold-upstream | all|hypr-api|hypr-api|all" ]] && ! grep -q 'cachyos-v3' "$t/pacman.conf" &&
    grep -qx 'Architecture = auto' "$t/pacman.conf" || fail "Arch as of the last good day with CachyOS's v3 repos still above: $(cat "$t/pacman.conf")"
cp "$t/pacman.conf.plain" "$t/pacman.conf"
# Caelestia's dots' next commit (DOTS_NEXT): every test once more with the pin moved there, in a copy (the checkout's
# pin as it was), that commit in CI's copy of the dots and its variables.lua in the ci user's home for the run, both put
# back after; all passing: dots=<commit>, else an AHEAD line saying it's the daily run's; a push's run leaves it
mkdir -p "$t/nd/hypr" "$t/cidots" "$t/cihome/.config/hypr"
git init -q -b main "$t/nd" && echo next-vars >"$t/nd/hypr/variables.lua" && git -C "$t/nd" add -A &&
    git -C "$t/nd" -c user.name=t -c user.email=t@t -c commit.gpgsign=false commit -qm next
echo pinned >"$t/cidots/marker"; echo pinned-vars >"$t/cihome/.config/hypr/variables.lua"
mkdir "$t/tmpd"
export DOTS_NEXT DOTS_DIR=$t/cidots CI_HOME=$t/cihome AGROS_DOTS_REPO=$t/nd TMPDIR=$t/tmpd
DOTS_NEXT=$(git -C "$t/nd" rev-parse HEAD)
pin_before=$(cat "$t/repo/packages/agros-hyprland-settings/PKGBUILD")
rm -f "$t/dots-seen"
[[ $(go "") == "result=ok | all|all" ]] && grep -qx "dots=$DOTS_NEXT" "$t/out" ||
    fail "Caelestia's dots' next commit, every test passing with it: not tried, or not handed on: $(go "") $(cat "$t/out")"
[[ $(cat "$t/dots-seen" 2>/dev/null) == next-vars$'\n'next-vars ]] ||
    fail "the trial didn't have that commit's dots and variables.lua: $(cat "$t/dots-seen" 2>/dev/null)"
[[ $(cat "$t/cidots/marker" 2>/dev/null) == pinned && ! -e $t/cidots/hypr && $(cat "$t/cihome/.config/hypr/variables.lua") == pinned-vars &&
    $(cat "$t/repo/packages/agros-hyprland-settings/PKGBUILD") == "$pin_before" ]] ||
    fail "the pinned dots, variables.lua or the checkout's pin not as they were after: $(ls "$t/cidots") $(cat "$t/cihome/.config/hypr/variables.lua")"
[[ -z $(ls -A "$TMPDIR") ]] || fail "the trial's copy of the checkout left behind: $(ls -A "$TMPDIR")"
[[ $(go "lutris@dots") == "result=ok | all|all" ]] && ! grep -q '^dots=' "$t/out" &&
    grep -qx "    AHEAD dots: Caelestia's dots' next commit, ${DOTS_NEXT:0:7}, fails lutris: the pin stays at aaaaaaa (the daily run's)" "$t/report" ||
    fail "Caelestia's dots' next commit failing a test: handed on, or not said: $(cat "$t/out") $(cat "$t/report")"
[[ $(GITHUB_EVENT_NAME=push go "lutris@dots") == "result=ok | all" ]] && ! grep -q 'AHEAD\|^dots=' "$t/report" "$t/out" &&
    grep -qx "    (Caelestia's dots' next commit, ${DOTS_NEXT:0:7}: tried in the daily run)" "$t/report" ||
    fail "a push's run tried the dots' next commit, or didn't say it left it: $(cat "$t/report")"
[[ $(AGROS_DOTS_REPO=$t/nowhere go "") == "result=ok | all" ]] && ! grep -q '^dots=' "$t/out" &&
    grep -q "^    (Caelestia's dots' next commit, .*: not tried, it couldn't be fetched)$" "$t/report" &&
    [[ $(cat "$t/cidots/marker") == pinned && $(cat "$t/cihome/.config/hypr/variables.lua") == pinned-vars ]] ||
    fail "the dots' next commit not fetched: handed on, not said, or the pinned ones not put back: $(cat "$t/report")"
DOTS_NEXT=
unset TMPDIR
# (not in a background job, which starts with Ctrl+C ignored: dotfiles-sync-edge's Ctrl+C then never reached the sync)
[[ ! -s $t/int ]] || fail "the tests ran with Ctrl+C ignored: $(sort -u "$t/int")"
# (the copy they ran from never in the tests' environment: this test's own test-passes.sh, in CI, then ran the whole
# suite in place of its stand-in, itself in it again, to the time limit)
[[ ! -e $t/tree-seen ]] || fail "the tests ran with \$tree in their environment: $(sort -u "$t/tree-seen")"
echo "ok ci-test-passes"

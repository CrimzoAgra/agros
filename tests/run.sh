#!/usr/bin/env bash
# Every test, in a throwaway home each (nothing of yours is touched): tests/run.sh, or tests/run.sh <name>...
# Run after changing a script, and after Caelestia, Lutris or Hyprland updates (the overlays and patch must still fit)
# Several at once (one per CPU; AGROS_TEST_JOBS=1: one at a time). One that fails among the others runs again alone:
# only a failure there counts (two tests at once sharing something, /tmp or the user manager, isn't the code's fault)
# Each one done when its script ends: what it left running in its session killed then, not waited for
# The slowest tests' times said at the end, on stderr (CI's log): the suite takes as long as its slowest one at least
# (AGROS_SLOWEST of them, 10; 0: none)
here=$(cd "$(dirname "$0")" && pwd)
failed=0
tests=("$@")
if ((!${#tests[@]})); then
    for f in "$here"/*.sh; do f=${f##*/}; [[ $f == run.sh || $f == lib.sh ]] || tests+=("${f%.sh}"); done
    tests+=(boot-video-mode)
fi
# one <test>: its line, "ok <test>" or "FAIL <test>: <why>"
one() {
    local t=$1 out f last raw='' start=$EPOCHREALTIME rc=0 sid
    case $t in
        boot-video-mode) out=$(python3 "$here/../system/boot-video-mode" --test 2>&1 </dev/null) && out="ok boot-video-mode" || rc=$? ;;
        # (no test can wait on the terminal: no stdin, and in a session of its own, without it, as sudo asks there)
        # (and none runs on forever: stopped at its time limit, AGROS_TEST_TIMEOUT seconds, with what it started in its
        # session, timeout's process group. A hang otherwise ran CI's job until GitHub stopped it hours later, with no
        # word of which test)
        # (its output in a file, read once it ends, and what it left running in its session killed then: a pipe waited
        # for every process holding it, a stand-in's "sleep 30" outliving its bash 30 s for nothing, in several tests)
        *) setsid -w bash -c 'echo "$$" >"$1"; exec timeout -k 10 "$2" "$3"' _ "$ONE_LOGS/$t.sid" "$limit" "$here/$t.sh" \
               >"$ONE_LOGS/$t.out" 2>&1 </dev/null || rc=$?
           sid=$(cat "$ONE_LOGS/$t.sid" 2>/dev/null)
           [[ ! $sid =~ ^[1-9][0-9]*$ ]] || pkill -KILL -s "$sid" 2>/dev/null
           out=$(cat "$ONE_LOGS/$t.out")
           rm -f "$ONE_LOGS/$t.out" "$ONE_LOGS/$t.sid" ;;
    esac
    ((rc == 0)) || {
        raw=$out
        f=$(grep -m1 "^FAIL: " <<<"$out") || f=${out##*$'\n'}
        ((rc != 124 && rc != 137)) || f="stopped at its time limit (${limit}s; its last line: ${f:-none})"
        out="FAIL $t: ${f#FAIL: }"
    }
    raw=${raw:-$out}
    # (a pass ends on its own "ok <test>" or "skip <test>" line: one that stopped early with exit 0, an exit meant for a
    # stand-in it writes or a script it sources, never reached its last checks)
    last=${out##*$'\n'}
    case $last in
        "FAIL $t: "* | "ok $t" | "ok $t "* | "skip $t" | "skip $t "*) ;;
        *) out="FAIL $t: it ended without its \"ok $t\" line: ${last:-no output}" ;;
    esac
    # (on CI a pass approves that Hyprland for AgrOS's machines (the upstream gate), and CI has all the tests need: a
    # test skipped there, in part or whole (offline, a check that couldn't run), isn't a pass)
    last=${out##*$'\n'}
    if [[ -n ${CI:-} && ( $last == skip\ * || $last == *SKIPPED* ) ]]; then
        out="FAIL $t: skipped on CI, where a pass approves Hyprland: ${last}"
    fi
    # (a failure's whole output kept beside its line: said if it then passes alone, its last lines if it fails)
    [[ $out != "FAIL $t: "* || -z ${ONE_LOGS:-} ]] || printf '%s\n' "$raw" >"$ONE_LOGS/$t.log"
    # (its time, in milliseconds: one run again alone has two lines, both kept)
    [[ -z ${ONE_LOGS:-} ]] || echo "$t $(((${EPOCHREALTIME//[!0-9]/} - ${start//[!0-9]/}) / 1000))" >>"$ONE_LOGS/times"
    echo "$out" | tail -1
}
jobs=${AGROS_TEST_JOBS:-$(nproc 2>/dev/null || echo 1)}
limit=${AGROS_TEST_TIMEOUT:-600}
res=$(mktemp -d) && trap 'rm -rf "$res"' EXIT
export ONE_LOGS=$res
if ((jobs > 1 && ${#tests[@]} > 1)); then
    export -f one && export here limit
    # shellcheck disable=SC2016  # (expanded by that bash)
    printf '%s\0' "${tests[@]}" | xargs -0 -P "$jobs" -I{} bash -c 'one "$1" >"$2/$1"' _ {} "$res"
fi
# (in order, as one at a time printed them)
for t in "${tests[@]}"; do
    first=$(cat "$res/$t" 2>/dev/null) line=$first
    [[ -n $line && $line != FAIL\ * ]] || line=$(one "$t")
    # (one that failed among the others and passed alone said on stderr, out of the results: a flaky test showed nowhere)
    # (with the last of what it printed then: its line alone gave no why, "lutris-library failed")
    if [[ $first == FAIL\ * && $line != FAIL\ * ]]; then
        echo "!! $t failed among the others, passed alone: ${first#"FAIL $t: "}" >&2
        # (and its name in $AGROS_FLAKY: CI's record of them, the Friday status's, which counts them over the week)
        [[ -z ${AGROS_FLAKY:-} ]] || echo "$t" >>"$AGROS_FLAKY"
        [[ ! -s $res/$t.log ]] || tail -n 15 "$res/$t.log" | sed 's/^/!!   /' >&2
    fi
    [[ $line != FAIL\ * ]] || failed=1
    echo "$line"
    # (and a failure's last lines of output on stderr, CI's log: its line has only the first line of a why that runs on
    # (fail "...: $out"), and the rest was nowhere)
    if [[ $line == FAIL\ * && -s $res/$t.log ]]; then
        echo "!! $t's output, its last ${AGROS_FAIL_LINES:-40} lines:" >&2
        tail -n "${AGROS_FAIL_LINES:-40}" "$res/$t.log" | sed 's/^/!!   /' >&2
    fi
done
if ((${#tests[@]} > 1 && ${AGROS_SLOWEST:-10} > 0)) && [[ -s $res/times ]]; then
    echo "-- the slowest tests (seconds):" >&2
    sort -k2,2nr "$res/times" | head -n "${AGROS_SLOWEST:-10}" | awk '{ printf "--   %6.1f %s\n", $2 / 1000, $1 }' >&2
fi
exit $failed

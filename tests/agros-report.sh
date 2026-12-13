#!/usr/bin/env bash
# agros-report (Settings' "Report a problem"): one file in your home, ~/agros-report-<date>.tar.gz, with agros-check's
# findings, the automatic update's last 2 runs (only those), the last 2 updates run from Settings, the updates' ring and
# pause, this start's and the last one's warnings, the shell's start log, Hyprland's version, AgrOS's packages; none of
# your other files; what it holds said, its last line the file. The update's log unreadable (not an administrator):
# said in its place. Stand-ins for the system's tools
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/lib" "$t/home/.local/state/agros" "$t/home/Documents"
cp "$here/.local/bin/agros-report" "$t/lib/"
stub agros-check 'echo "Not running: qs -c widgets"; exit 1'
mv "$t/bin/agros-check" "$t/lib/"
stub agros-ring '[[ $1 == get ]] && echo true; [[ $1 == paused ]] && echo "2026-12-20 15:00: A bad update"; true'
mv "$t/bin/agros-ring" "$t/lib/"
# shellcheck disable=SC2016  # (expanded by the stand-ins)
stub journalctl 'echo "journal $*"'
stub hyprctl 'echo "Hyprland 0.57.2"'
stub lspci 'echo "00:0f.0 VGA compatible controller [0300]: VMware SVGA II Adapter"'
stub pacman '[[ "$*" == "-Sl agros" ]] && printf "%s\n" "agros agros-system r1250.abc-1 [installed]" "agros agros-boot r1250.abc-1 [installed: r1249.def-1]" "agros agros-wine 1-1"'
echo "shell started" >"$t/home/.local/state/agros/caelestia-start.log"
echo "my secret" >"$t/home/Documents/private.txt"
printf '%s\n' "===== Mon run1 =====" one "===== done =====" "===== Tue run2 --install =====" two "===== Wed run3 =====" three >"$t/log"
# (the updates run from Settings: update-apps' lasting log, and how the last one ended)
printf '%s\n' "===== Mon =====" a "===== done Mon: exit 0 =====" "===== Tue =====" b "===== done Tue: exit 0 =====" \
    "===== Wed =====" c "===== done Wed: exit 1 =====" >"$t/home/.local/state/agros/update-apps.log"
echo "1 2026-12-13 10:00" >"$t/home/.local/state/agros/update-apps.last-status"
report() { HOME=$t/home AUTO_UPDATE_LOG=$1 PATH=$t/bin:$PATH "$t/lib/agros-report" 2>&1; }
out=$(report "$t/log") || fail "agros-report failed: $out"
f=$(tail -1 <<<"$out" | sed -n 's/^Report saved: //p')
[[ $f == "$t/home/agros-report-"*.tar.gz && -f $f ]] || fail "no report in the home, or its path not the last line: $out"
[[ $out == *"agros-check.txt"*"auto-update.log"*"journal-this-start.txt"*"None of your files"* ]] || fail "what it holds not said: $out"
mkdir "$t/x" && tar -xzf "$f" -C "$t/x"
r=$(echo "$t/x"/agros-report-*)
[[ $(cd "$r" && LC_ALL=C ls | paste -sd' ') == "README.txt agros-check.txt auto-update.log caelestia-start.log journal-last-start.txt journal-this-start.txt system.txt update-apps.log" ]] ||
    fail "not what the report holds: $(ls "$r")"
grep -rq "my secret" "$t/x" && fail "a file of the home's own in the report"
[[ $(cat "$r/auto-update.log") == $'===== Tue run2 --install =====\ntwo\n===== Wed run3 =====\nthree' ]] ||
    fail "not the update log's last 2 runs: $(cat "$r/auto-update.log")"
[[ $(cat "$r/update-apps.log") == $'===== Tue =====\nb\n===== done Tue: exit 0 =====\n===== Wed =====\nc\n===== done Wed: exit 1 =====' ]] ||
    fail "not the last 2 updates from Settings: $(cat "$r/update-apps.log")"
grep -qx "early (testing ring): true" "$r/system.txt" && grep -qx "paused by AgrOS: 2026-12-20 15:00: A bad update" "$r/system.txt" &&
    grep -qx "last from Settings: 1 2026-12-13 10:00 (exit status, when)" "$r/system.txt" || fail "the updates' ring, pause and last run not said: $(cat "$r/system.txt")"
grep -qx "journal -b 0 -p warning --no-pager -o short-iso -n 5000" "$r/journal-this-start.txt" &&
    grep -qx "journal -b -1 -p warning --no-pager -o short-iso -n 5000" "$r/journal-last-start.txt" || fail "the starts' warnings not in it"
grep -qx "Not running: qs -c widgets" "$r/agros-check.txt" && grep -qx "shell started" "$r/caelestia-start.log" ||
    fail "agros-check's findings or the shell's start log not in it"
grep -qx "Hyprland 0.57.2" "$r/system.txt" && grep -qx "agros-system r1250.abc-1" "$r/system.txt" &&
    grep -qx "agros-boot r1249.def-1" "$r/system.txt" && ! grep -q agros-wine "$r/system.txt" && grep -q "VMware SVGA" "$r/system.txt" ||
    fail "Hyprland, the installed AgrOS packages or the graphics card not in it: $(cat "$r/system.txt")"
rm -rf "$t/x" "$t/home"/agros-report-*
chmod 000 "$t/log"
out=$(report "$t/log") || fail "agros-report failed with the log unreadable: $out"
mkdir "$t/x" && tar -xzf "$(tail -1 <<<"$out" | sed -n 's/^Report saved: //p')" -C "$t/x"
# (root reads it anyway: CI's tests run as a user, a machine's as one)
[[ $EUID == 0 ]] || grep -q "can't be read by this account" "$t"/x/*/auto-update.log || fail "an unreadable update log not said"
echo "ok agros-report"

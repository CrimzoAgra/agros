#!/usr/bin/env bash
# update-gate: an approved Hyprland let through when the dry run fails on something outside the gated set (a package
# that isn't gated breaking one that isn't held): not taken for "waits for a rebuild" (the whole set held back for a
# breakage that isn't its own), the dry run's failure said instead. Only a gated package's breakage makes the set wait
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
echo 'IgnorePkg = hyprland hyprutils' >"$AGROS_GATE"
printf '%s\n' '[options]' 'Architecture = auto' "Include = $AGROS_GATE" '' '[agros]' 'Server = https://agros.invalid/x86_64' >"$t/pacman.conf"
# (the approved list kept from before: Hyprland 0.58.0 approved; --offline reads only that)
echo 'hyprland 0.58.0' >"$AGROS_GATE_CACHE"
# pacman: Hyprland 0.57.2 installed, 0.58.0 coming; the dry run fails on $BREAK's line while the gate isn't Included
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub pacman 'args=" $* "; name=${*: -1}
case $1 in
    -Q) [[ $name != hyprland ]] || echo "hyprland 0.57.2-1" ;;
    -Si) [[ $name != hyprland ]] || printf "Name            : hyprland\nVersion         : 0.58.0-1\n\n" ;;
    -Sup) conf=$(sed -n "s/.*--config \([^ ]*\) .*/\1/p" <<<"$args")
          grep -q "^Include = .*agros-gate" "$conf" && exit 0
          echo "error: failed to prepare transaction (could not satisfy dependencies)"
          echo "$BREAK"; exit 1 ;;
esac
exit 0'
stub soname-hold 'exit 0'
gate() { SONAME_HOLD=$t/bin/soname-hold PATH=$t/bin:$PATH "$here/.local/bin/update-gate" "$t/pacman.conf" "$t/out.conf" --offline; }

# Outside the set: mesa breaking an app that isn't held. Hyprland let through, the failure said, nothing waits
out=$(BREAK=":: installing mesa (2-1) breaks dependency 'mesa=1' required by someapp" gate 2>"$t/err") || fail "failed: $out"
[[ $out != *waits* ]] || fail "a breakage outside the gated set made the set wait: $out"
! grep -q agros-gate "$t/out.conf" || fail "the approved set held back for mesa's breakage: $(cat "$t/out.conf")"
grep -q "dry run failed" "$t/err" || fail "the dry run's failure not said: $(cat "$t/err")"

# The gated one itself breaking one not held (its own rebuild not out yet): the set waits, as it should
out=$(BREAK=":: installing hyprland (0.58.0-1) breaks dependency 'hyprland<0.58' required by agros-hyprbars" gate 2>"$t/err") ||
    fail "failed: $out"
[[ $out == *"hyprland (waits for agros-hyprbars's rebuild"* ]] && grep -q agros-gate "$t/out.conf" ||
    fail "Hyprland breaking agros-hyprbars didn't wait: $out / $(cat "$t/err")"
echo "ok update-gate-unrelated"

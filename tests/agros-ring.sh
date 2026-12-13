#!/usr/bin/env bash
# agros-ring: the ring is [agros]'s Server lines (get reads them; set moves Pages' and R2's to $arch-testing and back,
# a server of yours left as it is, the rest of pacman.conf untouched, root only). The fleet's pause honoured only with a
# good signature by AgrOS's key and until its end (a forged, unsigned, expired or garbled one passed over); a server's
# 404 takes the kept copy away, one not answering keeps it, --offline reads only it (another account: the system's).
# The upstream gate holds every [agros] package and the gated ones while it's paused, said; update-first doesn't run.
# Keys of the test's own; pacman-conf, curl and pacman stand-ins
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v gpg >/dev/null || { skipped "no gpg"; echo "ok agros-ring (skipped: no gpg)"; exit 0; }
ring=$here/.local/bin/agros-ring
export GNUPGHOME=$t/gnupg
mkdir -m700 "$GNUPGHOME" "$t/other"
gpg --batch --quiet --passphrase '' --quick-gen-key 'AgrOS test <test@agros.invalid>' default sign never >/dev/null 2>&1
gpg --batch --quiet --export >"$t/agros.gpg"
GNUPGHOME=$t/other gpg --batch --quiet --passphrase '' --quick-gen-key 'Other <o@agros.invalid>' default sign never >/dev/null 2>&1
conf=$t/pacman.conf
printf '%s\n' '[options]' 'Architecture = auto' '' '[core]' 'Server = https://core.invalid/$arch' '' '[agros]' \
    'SigLevel = Required DatabaseRequired' 'Server = https://crimzoagra.github.io/agros/$arch' \
    'Server = https://pub-x.r2.dev/repo/$arch' 'Server = file:///srv/mine' '' '[extra]' 'Server = https://extra.invalid/$arch' >"$conf"
cp "$conf" "$t/before.conf"
export AGROS_PACMAN_CONF=$conf AGROS_GATE_KEYRING=$t/agros.gpg AGROS_PAUSE_CACHE=$t/cache/agros-pause AGROS_PAUSE_SYSTEM=$t/system-pause
export PATH=$t/bin:$PATH

# get, and set as root (a stand-in for pacman-conf: the [agros] Server lines, $arch made x86_64)
stub pacman-conf 'sed -n "/^\[agros\]/,/^\[/{s/^Server = //p}" "$2" | sed "s/\$arch/x86_64/"'
[[ $("$ring") == false && $("$ring" get) == false ]] || fail "get: the stable ring read as testing"
# (as root: here, or in a user namespace of its own where this machine allows one)
asroot() { if ((EUID == 0)); then "$@"; else unshare -r "$@"; fi; }
if ((EUID == 0)) || unshare -r true 2>/dev/null; then
    asroot "$ring" set true >/dev/null || fail "set true failed"
    [[ $(sed -n '/^\[agros\]/,/^$/p' "$conf") == $'[agros]\nSigLevel = Required DatabaseRequired\nServer = https://crimzoagra.github.io/agros/$arch-testing\nServer = https://pub-x.r2.dev/repo/$arch-testing\nServer = file:///srv/mine' ]] ||
        fail "set true: not Pages' and R2's moved to the testing ring alone: $(cat "$conf")"
    [[ $(grep -c -- '-testing' "$conf") == 2 ]] || fail "set true: another repo's servers moved"
    [[ $("$ring" get) == true ]] || fail "get: the testing ring not read"
    asroot "$ring" set true >/dev/null && [[ $(grep -c -- '-testing' "$conf") == 2 ]] || fail "set true twice: moved twice"
    asroot "$ring" set false >/dev/null && cmp -s "$conf" "$t/before.conf" || fail "set false: pacman.conf not as before: $(cat "$conf")"
    asroot "$ring" set maybe >/dev/null 2>&1 && fail "set: a value but true or false taken"
else
    skipped "agros-ring set: not root here, and no user namespace"
fi
if ((EUID)); then
    "$ring" set true >/dev/null 2>&1 && fail "set ran as a normal user"
    cmp -s "$conf" "$t/before.conf" || fail "set as a normal user changed pacman.conf"
fi

# The pause, from the servers ([agros]'s, as pacman-conf names them): curl serves $t/site/<host>/<path>, 404 when
# missing, nothing at all from a host $DOWN matches (a regex)
# shellcheck disable=SC2016  # (expanded by the stand-in)
stub curl 'o=/dev/stdout w=; while (($#)); do case $1 in -o) o=$2; shift ;; -w) w=1; shift ;; --connect-timeout|-m) shift ;; https://*|file://*) u=$1 ;; esac; shift; done
u=${u%%\?*} h=${u#*://}
[[ -n ${DOWN:-} && $h =~ ^($DOWN) ]] && { [[ -z $w ]] || printf 000; exit 7; }
f='"$t"'/site/$h
if [[ -f $f ]]; then cp "$f" "$o"; [[ -z $w ]] || printf 200; elif [[ -n $w ]]; then printf 404; else exit 22; fi'
pages=$t/site/crimzoagra.github.io/agros/x86_64 r2=$t/site/pub-x.r2.dev/repo/x86_64
mkdir -p "$pages" "$r2"
# pause <dir> <until> <why> [<gpg home>]: an agros-pause there, signed by that key (AgrOS's)
pause() { printf '%s\n%s\n' "$2" "$3" >"$1/agros-pause" && rm -f "$1/agros-pause.sig" && GNUPGHOME=${4:-$GNUPGHOME} gpg --batch --quiet --detach-sign "$1/agros-pause"; }
later=$(($(date +%s) + 3 * 86400))
paused() { "$ring" paused "$@" 2>"$t/err"; }
paused && fail "paused with no pause published"
pause "$pages" "$later" "A bad Caelestia update"
[[ $(paused) == "$(date -d "@$later" '+%F %R'): A bad Caelestia update" ]] || fail "a signed pause not honoured: $(paused)"
[[ $(paused --offline) == *"A bad Caelestia update" ]] || fail "--offline: the kept pause not read"
# (Pages with none: not paused, the copy taken away; Pages down: R2's word; both down: the copy kept)
rm "$pages/agros-pause"*
paused && fail "a pause taken away still honoured"
[[ ! -e $AGROS_PAUSE_CACHE ]] || fail "a pause taken away: its copy kept"
pause "$r2" "$later" "From R2"
[[ $(DOWN=crimzoagra paused) == *": From R2" ]] || fail "Pages down: R2's pause not honoured"
rm "$r2/agros-pause"*
[[ $(DOWN="crimzoagra|pub-x|/srv" paused) == *": From R2" ]] || fail "nothing answering: the copy not kept"
# Not honoured, said: another key's, unsigned, past its end (a copy replayed later), garbled
for bad in other unsigned expired garbled; do
    rm -f "$AGROS_PAUSE_CACHE"
    case $bad in
        other) pause "$pages" "$later" "Forged" "$t/other" ;;
        unsigned) pause "$pages" "$later" "Unsigned" && rm "$pages/agros-pause.sig" ;;
        expired) pause "$pages" "$(($(date +%s) - 60))" "Old" ;;
        garbled) pause "$pages" "soon" "Garbled" ;;
    esac
    out=$(DOWN=pub-x paused) && fail "$bad: a pause honoured: $out"
    [[ $bad != other && $bad != unsigned ]] || grep -q "no good signature by AgrOS's key" "$t/err" || fail "$bad: not said: $(cat "$t/err")"
done
rm -f "$pages/agros-pause"*
# --offline: the copy alone, no server asked; another account's with none of its own: the system's copy
pause "$pages" "$later" "Kept" && paused >/dev/null && rm "$pages/agros-pause"*
[[ $(paused --offline) == *": Kept" ]] || fail "--offline: a server asked, or the copy not read"
if ((EUID)); then
    rm -f "$AGROS_PAUSE_CACHE" && printf '%s\n%s\n' "$later" "The system's" >"$AGROS_PAUSE_SYSTEM"
    [[ $(paused --offline) == *": The system's" ]] || fail "--offline with no copy of this account's: the system's not read"
fi
# The upstream gate's side is tests/update-gate.sh's; update-first doesn't run while paused
stub pacman 'echo "pacman $*" >>'"$t"'/pacman-calls; [[ $1 == -Qu ]] && echo "agros-scripts 1-1 -> 2-1"; exit 0'
printf '%s\n%s\n' "$later" "Paused" >"$AGROS_PAUSE_CACHE"
out=$("$here/.local/bin/update-first" 2>&1) && [[ -z $(grep -v '^AgrOS' <<<"$out") && $out == *"AgrOS paused its own updates"* ]] ||
    fail "update-first ran while paused: $out"
rm -f "$AGROS_PAUSE_CACHE" "$AGROS_PAUSE_SYSTEM"
[[ $("$here/.local/bin/update-first" 2>/dev/null) == agros/agros-scripts ]] || fail "update-first not run with no pause"
echo "ok agros-ring"

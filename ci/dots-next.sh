#!/usr/bin/env bash
# Caelestia's dots (caelestia-dots/caelestia), which agros-hyprland-settings pins by commit (_dots), followed by CI
# itself, no pin moved by hand:
#   ci/dots-next.sh find                the commit to try, on stdout (nothing: none to try): main's newest one at least
#                                       AGROS_DOTS_WAIT days old (3: time for upstream to undo a bad one of its own),
#                                       when it's newer than the pin (the pin in its history: one that isn't, a commit
#                                       off main pinned on purpose or main rewritten, stays where it is, said)
#   ci/dots-next.sh pin <commit> [<from>]   the pin moved to it (only that line of the PKGBUILD), refused when it's no
#                                       longer <from> (moved meanwhile, by hand)
# CI: find in the test job before anything built is there (a job output nothing later in the job can change); the
# daily run's tests then run once more with the pin moved there (ci/test-passes.sh's dots_next), and the pin job moves
# it, a commit of its own on main, only when every one passed. Not fetched: said on stderr, nothing to try (the next
# run tries again). (AGROS_DOTS_REPO: another repo; AGROS_NOW: another day)
set -euo pipefail
root=$(cd "$(dirname "$0")/.." && pwd)
pkgbuild=$root/packages/agros-hyprland-settings/PKGBUILD
pin=$(sed -n 's/^_dots=\([0-9a-f]\{40\}\)$/\1/p' "$pkgbuild")
[[ -n $pin ]] || { echo "!! no _dots=<commit> line in $pkgbuild" >&2; exit 1; }
case ${1:-} in
    find)
        repo=${AGROS_DOTS_REPO:-https://github.com/caelestia-dots/caelestia}
        days=${AGROS_DOTS_WAIT:-3}
        now=$(date -u -d "${AGROS_NOW:-now}" +%s)
        before=$(date -u -d "@$((now - days * 86400))" '+%Y-%m-%d %H:%M:%S +0000')
        g=$(mktemp -d)
        trap 'rm -rf "$g"' EXIT
        # (its commits alone, no files: what the dates and the history need)
        for i in 1 2 3; do
            git clone -q --bare --filter=tree:0 "$repo" "$g/d" 2>/dev/null && break
            rm -rf "$g/d"
            ((i < 3)) || { echo "!! Caelestia's dots couldn't be fetched: nothing tried" >&2; exit 0; }
            sleep "${AGROS_RETRY_WAIT:-60}"
        done
        next=$(git -C "$g/d" rev-list --first-parent -1 --before="$before" HEAD)  # (main's own tips: not a merged branch's commit)
        if [[ -z $next || $next == "$pin" ]]; then
            echo "-- Caelestia's dots: the pin (${pin:0:7}) is main's newest commit $days days old or more" >&2
        elif ! git -C "$g/d" merge-base --is-ancestor "$pin" "$next" 2>/dev/null; then
            echo "!! Caelestia's dots: the pin (${pin:0:7}) isn't in main's history: left where it is" >&2
        else
            echo "$next"
        fi
        ;;
    pin)
        to=${2:-} from=${3:-$pin}
        [[ $to =~ ^[0-9a-f]{40}$ ]] || { echo "!! not a commit: '$to'" >&2; exit 1; }
        [[ $pin == "$from" ]] || { echo "!! the pin is ${pin:0:7} now, not ${from:0:7}: moved meanwhile, left as it is" >&2; exit 1; }
        sed -i "s/^_dots=$pin\$/_dots=$to/" "$pkgbuild"
        ;;
    *) echo "usage: dots-next.sh find | pin <commit> [<from>]" >&2; exit 2 ;;
esac

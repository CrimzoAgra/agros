#!/usr/bin/env bash
# paru-sudo's pacman keeps the caller's message language: update-apps runs the update with LC_MESSAGES=C so that
# conflict-hold can read pacman's "are in conflict" / "exists in filesystem" lines, but systemd-run starts the unit in a
# clean environment (the system manager's: /etc/locale.conf's LANG), so on a German or Portuguese system pacman spoke
# that language and no conflict was ever held back
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# (sudo as itself; systemd-run as it really runs a unit: the environment the manager's, LANG=de_DE.UTF-8, plus each -E
# / --setenv it's given; systemd-inhibit runs what it holds for)
# shellcheck disable=SC2016  # (expanded by the stand-ins)
stub sudo 'while [[ $1 == -* ]]; do shift; done; exec "$@"'
# shellcheck disable=SC2016
stub systemd-run 'env=(PATH="$PATH" LANG=de_DE.UTF-8)
while [[ $1 == -* ]]; do
    case $1 in
        -E | --setenv) v=$2; [[ $v == *=* ]] || v="$v=${!v-}"; env+=("$v"); shift ;;
        -E* ) v=${1#-E}; [[ $v == *=* ]] || v="$v=${!v-}"; env+=("$v") ;;
        --setenv=*) v=${1#--setenv=}; [[ $v == *=* ]] || v="$v=${!v-}"; env+=("$v") ;;
    esac
    shift
done
exec env -i "${env[@]}" "$@"'
stub systemd-inhibit 'while [[ $1 == -* ]]; do shift; done; exec "$@"'
# (pacman says which language it would speak in)
# shellcheck disable=SC2016
stub pacman 'echo "${LC_ALL:-${LC_MESSAGES:-${LANG:-}}}"'
out=$(LC_ALL='' LC_MESSAGES=C PATH=$t/bin:$PATH "$here/.local/bin/paru-sudo" -A pacman -Su --noconfirm)
[[ $out == C ]] || fail "pacman under paru-sudo speaks the system's language ($out), not the caller's LC_MESSAGES=C: conflict-hold reads nothing"
echo "ok paru-sudo-locale"

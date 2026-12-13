#!/usr/bin/env bash
# The notification a user gets when the shell starts without AgrOS's changes (manual: "The bar came back without the
# dock") says it in plain words: the changes are AgrOS's (not "your changes": the user made none), no Quickshell, no
# qs command, and its title says what they see, not "Caelestia changed"
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
r=$here/.local/bin/caelestia-restart o=$here/.local/bin/caelestia-overlay
unloaded=$(sed -n 's/^unloaded="\(.*\)"$/\1/p' "$r")
[[ -n $unloaded ]] || fail "caelestia-restart's message not found"
grep -qiE "qs log|quickshell|your changes" <<<"$unloaded" && fail "the fallback notice's text: $unloaded"
# (its title, as both send it: the next line after dots-warn in caelestia-overlay)
titles=$(grep -hA1 'dots-warn' "$r" "$o" | grep -oE '"[A-Z][^"$]*"' | grep -v '^"dots-warn' | sort -u)
[[ -n $titles ]] || fail "no warning titles found"
grep -qiE "your changes|^.Caelestia changed" <<<"$titles" && fail "the fallback notice's title: $(paste -sd';' <<<"$titles")"
echo "ok shell-fallback-notice"

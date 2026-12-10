#!/usr/bin/env bash
# agros-welcome adds Claude Code's plugin marketplaces pinned to a commit (owner/repo#<full sha>), as _dots= pins
# Caelestia: never a marketplace's head, whatever its owner pushed last, in every new account
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home; mkdir -p "$h/.local/bin"
printf '#!/bin/sh\necho "$*" >>%q\nexit 0\n' "$t/calls" >"$h/.local/bin/claude"; chmod +x "$h/.local/bin/claude"
mapfile -t added < <(HOME=$h bash -c 'source "$1"; claude_notify_hook() { :; }; claude_plugins >/dev/null; cat "$2"' _ \
    "$here/.local/bin/agros-welcome" "$t/calls" | sed -n 's/^plugin marketplace add //p')
((${#added[@]})) || fail "no marketplace added"
for m in "${added[@]}"; do
    [[ $m =~ ^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+#[0-9a-f]{40}$ ]] || fail "a marketplace not pinned to a commit: $m"
done
echo "ok welcome-claude-plugins"

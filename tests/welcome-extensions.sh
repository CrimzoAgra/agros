#!/usr/bin/env bash
# agros-welcome installs the repo's curated VSCodium extension list (.config/VSCodium/extensions.txt) for a new account:
# each id in it, its # comment lines not taken for extensions
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
h=$t/home; mkdir -p "$h/.config/VSCodium" "$t/bin"
cp "$here/.config/VSCodium/extensions.txt" "$h/.config/VSCodium/"
printf '#!/bin/sh\n[ "$1" = --install-extension ] && echo "$2" >>%q\nexit 0\n' "$t/installed" >"$t/bin/codium"; chmod +x "$t/bin/codium"
out=$(HOME=$h PATH=$t/bin:$PATH bash -c 'source "$1"; vscode_extensions' _ "$here/.local/bin/agros-welcome" 2>&1) ||
    fail "the extensions' step failed: $out"
want=$(grep -v '^#' "$here/.config/VSCodium/extensions.txt" | grep .)
[[ -n $want ]] || fail "the curated list is empty"
[[ $(cat "$t/installed") == "$want" ]] || fail "installed: $(cat "$t/installed"), not the list: $want"
echo "ok welcome-extensions"

#!/usr/bin/env bash
# pacman-rotated (the boot's, the update check's and Updates' second try after a sync or download whose signature
# failed) must rotate a repo whose servers are listed in pacman.conf itself too: AgrOS's [agros] (GitHub Pages, then R2).
# Pages' CDN caches agros.db and agros.db.sig apart (max-age=600 each), so for minutes after a publish the two can
# disagree; pacman won't go on to R2 for a bad signature, and the second try asked Pages again
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/etc" "$t/out"
printf '%s\n' 'Server = https://a/$repo' 'Server = https://b/$repo' >"$t/etc/mirrorlist"
# (as agros-system's agros_repo writes it: SigLevel, Pages, then the R2 mirror)
printf '%s\n' '[options]' '[core]' "Include = $t/etc/mirrorlist" '[agros]' 'SigLevel = Required DatabaseRequired' \
    'Server = https://crimzoagra.github.io/agros/$arch' \
    'Server = https://pub-f1a3a482900748e8b69cd81361ab96e1.r2.dev/repo/$arch' >"$t/etc/pacman.conf"
"$here/.local/bin/pacman-rotated" "$t/etc/pacman.conf" "$t/out/pacman.conf"
first=$(sed -n '/^\[agros\]/,/^\[/{/^Server/{p;q}}' "$t/out/pacman.conf")
[[ $first == *r2.dev* ]] ||
    fail "[agros]'s first server still GitHub Pages in the rotated pacman.conf (its inline Servers never rotated): $first"
echo "ok pacman-rotated-agros"

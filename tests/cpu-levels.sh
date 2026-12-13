#!/usr/bin/env bash
# CachyOS's installer (detect-architecture, in cachyos-calamares, which [agros] rebuilds unchanged) puts one of three
# CPU levels' repos above [cachyos]: znver4 (Zen 4/5), v4 (other AVX-512 CPUs: Intel's) or v3. CI's install check
# (ci/cpu-repos.sh, the sign job) must resolve agros-desktop on each, or a level's machines break unseen
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# (the levels CachyOS's detect-architecture sets, cachyos-calamares 3.4.2-10: cachyos-znver4, cachyos-v4, cachyos-v3)
for level in v3 v4 znver4; do
    grep -qE "^[[:space:]]*$level\)" "$here/ci/cpu-repos.sh" ||
        fail "ci/cpu-repos.sh has no case for CachyOS's $level repos (the installer sets them on such CPUs)"
    grep -qE "ci/cpu-repos\.sh( [a-z0-9]+)* $level( |$)" "$here/.github/workflows/ci.yml" ||
        fail "ci.yml's install check doesn't resolve agros-desktop with CachyOS's $level repos"
done
echo "ok cpu-levels"

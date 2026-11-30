#!/usr/bin/env bash
# ci/lint.sh (CI's lint job, the pre-push hook): shellcheck over the scripts, and the tests' pipefail lint
# (tests/no-pipefail-grep-q.sh) with it, so a pipeline into grep -q under pipefail stops the push or fails the lint job
# in a minute, not the test job half an hour in (main red on 2026-11-30 for one in lint.sh itself). Run on a copy of
# the repo's lint with a script of each kind; shellcheck a stand-in that passes everything
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v python3 >/dev/null || fail "no python3: the pipefail lint can't run"
r=$t/repo
mkdir -p "$r/ci" "$r/tests" "$r/.local/bin" "$r/.local/share" "$r/packages/agros-system" "$r/system" "$r/.config/uwsm/env.d" \
    "$t/bin"
cp "$here/ci/lint.sh" "$r/ci/"
cp "$here/tests/lib.sh" "$here/tests/no-pipefail-grep-q.sh" "$r/tests/"
: >"$r/packages/agros-system/auto-update"
printf '#!/bin/sh\nexit 0\n' >"$t/bin/shellcheck" && chmod +x "$t/bin/shellcheck"
printf '#!/usr/bin/env bash\nset -euo pipefail\necho ok\n' >"$r/ci/fine.sh"
PATH=$t/bin:$PATH "$r/ci/lint.sh" >/dev/null 2>&1 || fail "lint.sh failed with nothing wrong"
printf '#!/usr/bin/env bash\nset -euo pipefail\nif ps -e | grep -q proton; then echo running; fi\n' >"$r/ci/bad.sh"
o=$(PATH=$t/bin:$PATH "$r/ci/lint.sh" 2>&1) && fail "lint.sh passed a pipeline into grep -q under pipefail"
[[ $o == *"ci/bad.sh:3: a pipeline into grep -q under pipefail"* ]] || fail "lint.sh's pipefail lint: not said where: $o"
echo "ok ci-lint"

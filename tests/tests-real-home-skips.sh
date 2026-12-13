#!/usr/bin/env bash
# Tests that looked for their input in the runner's home (Caelestia's ~/.config/hypr/variables.lua, which CI installs for
# the ci user) still run their checks now that lib.sh gives each test a throwaway HOME: dots-settings-keys skipped,
# which on CI fails the run ("skipped on CI"), and nothing of its checks ran anywhere
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# (as on CI: the variables in the runner's home, the one lib.sh replaces)
mkdir -p "$t/runner/.config/hypr"
printf -- '-- Caelestia\n' >"$t/runner/.config/hypr/variables.lua"
out=$(HOME=$t/runner bash "$here/tests/dots-settings-keys.sh" 2>&1 </dev/null) || true
[[ ${out##*$'\n'} != skip* ]] || fail "dots-settings-keys skips with Caelestia's variables in the runner's home (CI: a failure): ${out##*$'\n'}"
echo "ok tests-real-home-skips"

#!/usr/bin/env bash
# The job that deploys [agros] to Pages checks for itself that the published repo isn't a newer commit's (ci/newer.sh).
# The release job's newer output alone is stale on a re-run of failed jobs: GitHub re-runs the failed sign or publish
# job and keeps the release job's old outputs, so an older run's repo went out over a newer one
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 - "$here/.github/workflows/ci.yml" <<'PY' || fail "a Pages deploy without its own newer check: see above"
import sys, yaml
bad, deploys = [], 0
for path in sys.argv[1:]:
    w = yaml.safe_load(open(path))
    for jn, job in (w.get("jobs") or {}).items():
        steps = job.get("steps", [])
        if not any(str(s.get("uses", "")).startswith("actions/deploy-pages") for s in steps):
            continue
        deploys += 1
        if not any("ci/newer.sh" in s.get("run", "") for s in steps):
            bad.append(f"{path.rsplit('/', 1)[-1]}: job {jn} deploys Pages on the release job's newer output alone")
for b in bad:
    print(b)
sys.exit(1 if bad or not deploys else 0)
PY
echo "ok ci-newer-at-deploy"

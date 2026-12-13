# tests/: how a test is written

- One bash file per test, `tests/<name>.sh`, usually named after the script or package it checks. `tests/run.sh` runs
  them all in parallel (`tests/run.sh <name>` for one), each in a throwaway home. Linux only (on Windows, name the
  tests instead); CI runs them all on every push, as an ordinary user (`ci`).
- Shape (copy `tests/user-units.sh` or `tests/qs-colours.sh`, the shortest):

  ```bash
  #!/usr/bin/env bash
  # <what it checks, one plain sentence; why it matters>
  set -euo pipefail
  # shellcheck source=lib.sh source-path=SCRIPTDIR
  . "$(dirname "$0")/lib.sh"
  ...checks...
  echo "ok <name>"
  ```

- `lib.sh` gives `$here` (the repo), `$t` (a throwaway folder, the test's HOME), `fail "<why>"`,
  `stub <prog> '<bash>'` (a stand-in program in `$t/bin`, first on PATH), `on_exit '<cmd>'` (cleanup; never your own
  trap), `skipped "<why>"` (a part this machine can't run; a failure on CI), `ahead "<note>"` (upstream's next release
  doesn't fit: reported, never a failure), `caelestia_dots` (Caelestia's dots at the pinned commit into `$t/dots`).
- A test must end on its own `ok <name>` line: one that exits early with 0 counts as failed.
- Never touch the real home, session bus, Hyprland or user manager: stub them. Never depend on the runner's account
  (CI is root). No network unless the test already fetches (and caches) something.
- Tests are linted too (`bash ci/lint.sh`).

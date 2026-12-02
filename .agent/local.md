# .local/: rules for the programs and the overlays

- `.local/bin/<name>`: one program each, bash or Python 3, no extension. Shipped by `agros-scripts` to
  `/usr/lib/agros/bin` and linked into each home; on PATH for the desktop and user services.
- Header first: bash = comment lines after the shebang; Python = module docstring. The first sentence says what it
  does (the repo map uses it), then usage lines (`  name --flag   what it does`).
- Bash: `#!/usr/bin/env bash` then usually `set -uo pipefail` (no `-e` unless the script already uses it). Quote
  everything; `[[ ]]`; no `| grep -q` under pipefail (use `grep -q x <<<"$(cmd)"`). Must pass `bash ci/lint.sh`.
- Python: `#!/usr/bin/env python3` or `#!/usr/bin/python3 -I`; standard library only unless the package already
  depends on the module.
- Each program has a test `tests/<name>.sh` (some cover several). Change behaviour, change or add the test.
- Settings: a new user setting = an entry in `share/dots-settings/schema.json` (kind, default, how it applies), read
  with `dots-settings get KEY` in scripts or `dots.setting(key)` in Lua. No new settings file.
- `share/caelestia-overlay/patch.py` (~3,800 lines) changes Caelestia's QML: each change is a function in the `FEATURES`
  tuple (near the end) that edits files through `swap` / `insert` / `swap_block` with exact text anchors. A missing
  anchor skips the whole feature (all or nothing), never half-applies. New QML files of AgrOS's own sit beside it.
  Grep the function name of the feature you change; don't read the file whole.
- `share/lutris-overlay/` does the same for Lutris; `share/hyprbars/hyprbars.patch` patches the title bar plugin.
- QML: no ES2019+ JavaScript (`flatMap`, `flat`, `Object.fromEntries`).

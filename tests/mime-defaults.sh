#!/usr/bin/env bash
# Settings' Default apps rows: each one's default (what its reset button puts back, and what marks it "changed") is the
# app a new account's mimeapps.list names for that kind, not a package's entry the update retires (vlc.desktop: VLC is a
# Flatpak now, org.videolan.VLC.desktop)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
out=$(python3 -I - "$here/.local/share/dots-settings/schema.json" "$here/.config/mimeapps.list" "$here/.local/bin/dots-settings" <<'PY'
import ast, json, sys
schema, mimeapps, prog = sys.argv[1:]
src = open(prog).read()
start = src.index("MIME_KINDS = {")
kinds = ast.literal_eval(src[start + len("MIME_KINDS = "):src.index("}\n", start) + 1])
defaults, section = {}, ""
for line in open(mimeapps).read().splitlines():
    if line.startswith("["):
        section = line
    elif section == "[Default Applications]" and "=" in line:
        k, _, v = line.partition("=")
        defaults[k] = v.split(";")[0]
for page in json.load(open(schema))["pages"]:
    for g in page.get("groups", []):
        for s in g.get("settings", []):
            if "mime" in s:
                shipped = defaults.get(kinds[s["mime"]][0], "")
                if shipped and s.get("default") != shipped:
                    print(f'{s["key"]}: default {s.get("default")}, a new account has {shipped}')
PY
)
[[ -z $out ]] || fail "Default apps rows' defaults aren't what a new account gets: $out"
echo "ok mime-defaults"

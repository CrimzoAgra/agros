#!/usr/bin/env bash
# The Look page's "Light or dark from the wallpaper" and "Colour style from the wallpaper" (look.smart-mode and
# look.smart-flavour): read from and written to ~/.config/caelestia/config.json's scheme.smart by the schema's own
# jq commands. An explicit false must read false (jq's `// true` made false read true), a missing config.json true,
# and a set must keep the rest of the file (the record and post-hook keys Caelestia and Settings share it with)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v jq >/dev/null || { skipped "no jq: the smart scheme switches not read"; exit 0; }
home=$t/home; cfg=$home/.config/caelestia; mkdir -p "$cfg"
python3 - "$here/.local/share/dots-settings/schema.json" <<'P' >"$t/cmds"
import json, sys
d = json.load(open(sys.argv[1]))
for page in d["pages"]:
    for g in page["groups"]:
        for s in g.get("settings", []):
            if s["key"] in ("look.smart-mode", "look.smart-flavour"):
                print(s["key"] + "\tget\t" + s["get"])
                print(s["key"] + "\tset\t" + s["set"])
P
[[ $(wc -l <"$t/cmds") == 4 ]] || fail "the smart settings not in the schema"
get_cmd() { awk -F'\t' -v k="$1" '$1 == k && $2 == "get" { print $3 }' "$t/cmds"; }
set_cmd() { awk -F'\t' -v k="$1" '$1 == k && $2 == "set" { print $3 }' "$t/cmds"; }
read_get() { HOME=$home sh -c "$(get_cmd "$1")"; }
set_val() { HOME=$home VALUE=$2 sh -c "$(set_cmd "$1")"; }
# (no config.json at all: on, for both)
rm -f "$cfg/config.json"
[[ $(read_get look.smart-mode) == true && $(read_get look.smart-flavour) == true ]] ||
    fail "no config.json: the smart switches not both on"
# (explicit false reads false, true reads true, the other switch untouched)
printf '{"scheme": {"smart": {"mode": false, "flavour": true}},\n "theme": {"postHook": "~/.local/bin/amoled-apps"},\n "record": {"extraArgs": ["-fallback-cpu-encoding", "yes"]}}\n' >"$cfg/config.json"
[[ $(read_get look.smart-mode) == false ]] || fail "smart.mode false reads $(read_get look.smart-mode)"
[[ $(read_get look.smart-flavour) == true ]] || fail "smart.flavour true reads $(read_get look.smart-flavour)"
# (set one way and back: the file's other keys and the other switch kept)
set_val look.smart-mode true
# shellcheck disable=SC2088  # (the text as the file has it, not a path)
[[ $(jq -c .scheme.smart "$cfg/config.json") == '{"mode":true,"flavour":true}' &&
   $(jq -r .theme.postHook "$cfg/config.json") == '~/.local/bin/amoled-apps' &&
   $(jq -c .record.extraArgs "$cfg/config.json") == '["-fallback-cpu-encoding","yes"]' ]] ||
    fail "setting smart.mode true changed the rest of config.json: $(cat "$cfg/config.json")"
set_val look.smart-flavour false
[[ $(read_get look.smart-flavour) == false && $(read_get look.smart-mode) == true ]] ||
    fail "setting smart.flavour false not read back"
# (no config.json: a set makes one, with just the switch)
rm -f "$cfg/config.json"
set_val look.smart-mode false
[[ $(jq -c . "$cfg/config.json") == '{"scheme":{"smart":{"mode":false}}}' ]] ||
    fail "setting smart.mode with no config.json made: $(cat "$cfg/config.json")"
echo "ok dots-settings-smart"

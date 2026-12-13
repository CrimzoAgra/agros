#!/usr/bin/env bash
# Every Settings path the manual names ("Settings → Panels → Lock screen", "**Mouse & keyboard > Accessibility**") is
# one the Settings app shows: a page of its nav list (AgrOS's, from patch.py, or Caelestia's own), then a section,
# setting or page on it. A renamed page left the manual sending people to a place that isn't there
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
nexus=/etc/xdg/quickshell/caelestia/modules/nexus
if [[ ! -d $nexus ]]; then
    skipped "Caelestia not installed: its own page names unknown"
    ok_line manual-settings-paths
    exit 0
fi
python3 -I - "$here" "$nexus" <<'EOF'
import glob, json, re, sys
here, nexus = sys.argv[1:]
patch = open(f"{here}/.local/share/caelestia-overlay/patch.py").read()
# The nav list: AgrOS's pages, Caelestia's own (not the commented-out ones), the groups' titles
pages = set(re.findall(r'\("([^"]+)", "[a-z_]+", "[^"]*", "(?:home|connectivity|system|shell)"', patch))
reg = "\n".join(l for l in open(f"{nexus}/PageRegistry.qml").read().splitlines() if not l.strip().startswith("//"))
pages |= set(re.findall(r'label: Tr\.tr\("([^"]+)"\)', reg))
cats = set(re.findall(r'\("[a-z]+", "([^"]+)", \[', patch))
# What a page shows: the schema's groups and settings, dots-settings' own rows, Caelestia's texts, the overlay's
schema = json.load(open(f"{here}/.local/share/dots-settings/schema.json"))
names = set(pages)
for p in schema["pages"]:
    for g in p.get("groups", []):
        names.add(g.get("title", ""))
        names |= {s.get("label", "") for s in g.get("settings", [])}
names |= set(re.findall(r'"label": f?"([^"{]+)"', open(f"{here}/.local/bin/dots-settings").read()))
for f in glob.glob(f"{nexus}/**/*.qml", recursive=True):
    names |= set(re.findall(r'Tr\.tr(?:Ctx)?\("([^"]+)"', open(f).read()))
for f in glob.glob(f"{here}/.local/share/caelestia-overlay/*.qml"):
    names |= set(re.findall(r'(?:text|title|button): *"([^"]+)"', open(f).read()))
names.discard("")


def head(text, among):
    """The longest name among those that text starts with (a whole word), or None"""
    best = None
    for n in among:
        if text.startswith(n) and not text[len(n):len(n) + 1].isalnum() and (best is None or len(n) > len(best)):
            best = n
    return best


bad = []
# (a schema page's title Settings never shows, its groups folded into another page: "Lock and power menu")
unshown = {p["title"] for p in schema["pages"]} - names
for f in sorted(glob.glob(f"{here}/manual/*.md")):
    # (over the whole chapter: a bold name can wrap onto the next line)
    text = open(f).read()
    for u in unshown:
        for m in re.finditer(r"\*\*" + r"\s+".join(map(re.escape, u.split())) + r"\*\*", text):
            bad.append(f"{f.rsplit('/', 1)[1]}:{text.count(chr(10), 0, m.start()) + 1}: {u!r} isn't a page Settings shows")
    for i, line in enumerate(open(f), 1):
        plain = line.replace("**", "")
        # "Settings → A → B", and "A > B" in bold (the Settings chapter's way)
        paths = [(m.end(), True) for m in re.finditer(r"Settings → ", plain)]
        paths += [(plain.find(m.group(1)), False) for m in re.finditer(r"\*\*([^*]+ > [^*]+)\*\*", line)]
        for at, from_settings in paths:
            rest, first = plain[at:], True
            while True:
                n = head(rest, (pages | cats) if first and from_settings else names)
                if n is None:
                    bad.append(f"{f.rsplit('/', 1)[1]}:{i}: no such page or section in Settings: {rest[:40].rstrip()!r}")
                    break
                rest, first = rest[len(n):], False
                m = re.match(r" (?:→|>) ", rest)
                if not m:
                    break
                rest = rest[m.end():]
if bad:
    print("\n".join(bad))
    sys.exit(1)
EOF
ok_line manual-settings-paths

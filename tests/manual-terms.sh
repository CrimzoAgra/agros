#!/usr/bin/env bash
# The manual in AgrOS's plain words and Settings' own names: no "pen drive" (a USB stick), no Settings row by the name
# patch.py's plain_terms swapped out of it (Panels → Taskbar is Bar now), and no app-menu entry that's hidden (the
# retired Updates entry: "Open Updates from the app menu" found nothing)
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 -I - "$here" <<'EOF' || fail "the manual names old or missing places"
import glob, os, re, sys
here = sys.argv[1]
bad = []
chapters = {os.path.basename(f): open(f, encoding="utf-8").read() for f in sorted(glob.glob(f"{here}/manual/*.md"))}
# (over the whole chapter, line breaks as spaces: "a pen\ndrive")
for name, text in chapters.items():
    flat = re.sub(r"\s+", " ", text)
    for m in re.finditer(r"pen ?drive", flat, re.I):
        bad.append(f"{name}: {flat[max(0, m.start() - 30):m.end()]!r}: a USB stick")
# Settings' rows renamed by plain_terms: Tr.tr("Taskbar") -> Tr.tr("Bar"), the old word no step of a Settings path
patch = open(f"{here}/.local/share/caelestia-overlay/patch.py", encoding="utf-8").read()
body = patch[patch.index("def plain_terms"):patch.index("def nexus_title")]
renamed = {o: n for o, n in re.findall(r"\('(?:text: |title: )?Tr\.tr\(\"([^\"]+)\"\)', '(?:text: |title: )?Tr\.tr\(\"([^\"]+)\"\)'\)", body)}
assert "Taskbar" in renamed, f"plain_terms not read: {renamed}"
for name, text in chapters.items():
    for i, line in enumerate(text.splitlines(), 1):
        for m in re.finditer(r"Settings → [^.;,()]*", line.replace("**", "")):
            for step in m.group(0).split(" → ")[1:]:
                for o, n in renamed.items():
                    if re.match(re.escape(o) + r"(?!\w)", step):
                        bad.append(f"{name}:{i}: Settings path step {o!r} is {n!r} now")
# An app-menu name the manual sends you to ("Open **X** from the app menu", "**X** (..., in the app menu)") isn't a
# hidden entry of AgrOS's own
hidden = set()
for f in glob.glob(f"{here}/.local/share/applications/*.desktop"):
    t = open(f, encoding="utf-8").read()
    n = re.search(r"^Name=(.+)$", t, re.M)
    if n and re.search(r"^(Hidden|NoDisplay)=true$", t, re.M):
        hidden.add(n.group(1).strip())
for name, text in chapters.items():
    flat = re.sub(r"\s+", " ", text)
    for m in re.finditer(r"\*\*([^*]+)\*\* (?:\([^)]*\) )?from the app menu|\*\*([^*]+)\*\* \((?:[^)]*, )?in the app menu\)", flat):
        app = m.group(1) or m.group(2)
        if app in hidden:
            bad.append(f"{name}: {m.group(0)!r}: {app} is a hidden entry, not in the app menu")
if bad:
    print("\n".join(bad))
    sys.exit(1)
EOF
echo "ok manual-terms"

#!/usr/bin/env bash
# Every link in the manual works where people read it, Settings' Manual page (AgrosManual.qml): a web address, or
# another chapter (NN-name.md, its #section a heading there), or a #section of the same one. The page opens anything
# else as a URL, so a link into docs/ went nowhere
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 -I - "$here" <<'EOF'
import glob, os, re, sys
here = sys.argv[1]
qml = open(f"{here}/.local/share/caelestia-overlay/AgrosManual.qml").read()
m = re.search(r"link\.match\(/(.+)/\);", qml)
if not m:
    sys.exit("AgrosManual.qml's chapter link pattern not found")
chapter = re.compile(m.group(1).replace("\\/", "/"))


def slug(heading):
    return re.sub(r"[^\w\- ]", "", heading.strip().lower()).replace(" ", "-")


bad = []
for f in sorted(glob.glob(f"{here}/manual/*.md")):
    text = open(f).read()
    for link in re.findall(r"\]\(([^)\s]+)\)", text):
        if re.match(r"https?://", link):
            continue
        name = os.path.basename(f)
        c = chapter.match(link)
        if not c:
            bad.append(f"{name}: {link} doesn't open from Settings' Manual page")
            continue
        if not (c.group(1) or c.group(2)):
            bad.append(f"{name}: {link} doesn't open from Settings' Manual page")
            continue
        target = f"{here}/manual/{c.group(1) or name}"
        section = (c.group(2) or "").lstrip("#")
        if not os.path.exists(target):
            bad.append(f"{name}: {link}: no such chapter")
        elif section and section not in {slug(h) for h in re.findall(r"^#+ (.+)$", open(target).read(), re.M)}:
            bad.append(f"{name}: {link}: no such section")
if bad:
    print("\n".join(bad))
    sys.exit(1)
EOF
ok_line manual-links

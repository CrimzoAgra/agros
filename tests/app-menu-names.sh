#!/usr/bin/env bash
# Every plainer name app-names gives an app AgrOS installs ("Files", "Game Library") is one the manual uses, unless
# the app menu hides it: someone looking up the name they see in the menu finds it in the manual
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
python3 -I - "$here" <<'EOF'
import glob, json, re, sys
here = sys.argv[1]
known = re.findall(r'^\s+"([^"]+)": \("([^"]+)", "[^"]+", "[^"]+"\)', open(f"{here}/.local/bin/app-names").read(), re.M)
if not known:
    sys.exit("app-names' list not found")
hidden = json.load(open(f"{here}/.config/caelestia/shell.json"))["launcher"]["hiddenApps"]
# What AgrOS installs: flatpak-apps' list, the packages' PKGBUILDs, its own menu entries
installs = open(f"{here}/.local/bin/flatpak-apps").read() + "".join(open(f, errors="ignore").read() for f in glob.glob(f"{here}/packages/*/PKGBUILD"))
installs += " ".join(glob.glob(f"{here}/.local/share/applications/*"))
manual = " ".join(re.sub(r"\s+", " ", open(f).read()) for f in glob.glob(f"{here}/manual/*.md"))
bad = []
for app, name in known:
    if any(h == app or h.startswith("^") and re.search(h, app) for h in hidden):
        continue
    if app not in installs and app.rsplit(".", 1)[-1] not in installs:
        continue
    if name not in manual:
        bad.append(f"{name!r} ({app}) is in the app menu, but the manual never names it")
if bad:
    print("\n".join(bad))
    sys.exit(1)
EOF
ok_line app-menu-names

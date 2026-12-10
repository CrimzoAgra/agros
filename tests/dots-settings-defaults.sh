#!/usr/bin/env bash
# Settings' Default apps (Nexus's Apps page): each kind's default read from mimeapps.list as xdg-open finds it (yours
# over the system's, an app not installed skipped); offered: the installed apps that open that kind; a pick set through
# xdg-mime for the kind's first type and each other one the app opens (it was only Caelestia's general.apps, what the
# shell opens); an app that doesn't open them refused; nothing kept in settings.json or settings.lua
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
mkdir -p "$t/apps/user" "$t/apps/system" "$t/dots"
app() {  # app <folder> <name> <Name> <MimeType> [<more lines>]
    printf '[Desktop Entry]\nType=Application\nName=%s\nExec=%s\nMimeType=%s\n%s' "$3" "${2%.desktop}" "$4" "${5:-}" \
        >"$t/apps/$1/$2"
}
app system vlc.desktop VLC 'video/mp4;video/webm;audio/mpeg;audio/flac;'
app system mpv.desktop mpv 'video/mp4;video/x-matroska;'
app system librewolf.desktop LibreWolf 'text/html;x-scheme-handler/http;x-scheme-handler/https;application/pdf;'
app system hidden.desktop Hidden 'video/mp4;' 'Hidden=true'
app system editor.desktop Editor 'text/plain;'
# (yours: the same app, your copy winning)
app user mpv.desktop 'My mpv' 'video/mp4;video/x-matroska;'
printf '[Default Applications]\nvideo/mp4=gone.desktop;mpv.desktop;\n' >"$t/user-mimeapps.list"
printf '[Added Associations]\nvideo/mp4=vlc.desktop;\n[Default Applications]\nvideo/mp4=vlc.desktop;\ntext/plain=editor.desktop\n' \
    >"$t/system-mimeapps.list"
stub xdg-mime "echo \"\$*\" >>$t/xdg-calls"
PATH=$t/bin:$PATH python3 -I - "$here" "$t" <<'P'
import contextlib, importlib.machinery, importlib.util, io, json, os, sys
here, t = sys.argv[1:]
loader = importlib.machinery.SourceFileLoader("ds", f"{here}/.local/bin/dots-settings")
ds = importlib.util.module_from_spec(importlib.util.spec_from_loader("ds", loader))
loader.exec_module(ds)
ds.SCHEMA, ds.CONFIG, ds.SETTINGS = f"{here}/.local/share/dots-settings/schema.json", f"{t}/dots", f"{t}/dots/settings.json"
ds.CAELESTIA_DIR, ds.SHIPPED_DIR, ds.HERE = f"{t}/caelestia", f"{t}/skel", f"{here}/.local/bin"
ds.AUTOSTART, ds.PATCHES = [], {}
ds.APPLICATIONS = [f"{t}/apps/user", f"{t}/apps/system"]
ds.MIMEAPPS = [f"{t}/user-mimeapps.list", f"{t}/missing.list", f"{t}/system-mimeapps.list"]
ds.caelestia_options = lambda: {"caelestia-shell": [], "caelestia-tokens": []}
ds.caelestia_vars = lambda: {}
ds.hyprctl = lambda *a: []


def run(*args):
    out = io.StringIO()
    try:
        with contextlib.redirect_stdout(out):
            ds.main(list(args))
    except SystemExit as e:
        return f"error: {e.code}"
    return out.getvalue()


def calls():
    if not os.path.exists(f"{t}/xdg-calls"):
        return []
    with open(f"{t}/xdg-calls") as f:
        out = f.read().splitlines()
    os.remove(f"{t}/xdg-calls")
    return out


rows = {k: s for k, s in ds.all_settings(ds.schema(lists=False)).items() if k.startswith("defaults.")}
# The seven kinds, on their own page (folded into Nexus's Apps page)
assert sorted(rows) == [f"defaults.{k}" for k in sorted(["browser", "mail", "videos", "music", "pictures", "pdf", "text"])], rows
# Read: yours first, an app that isn't installed skipped; the system's where you set none; none at all: ""
assert json.loads(run("get", "defaults.videos")) == "mpv.desktop", run("get", "defaults.videos")
assert json.loads(run("get", "defaults.text")) == "editor.desktop"
assert json.loads(run("get", "defaults.mail")) == ""
# ...none set anywhere: the first app the apps' mimeinfo.cache lists, as xdg-mime falls back to (it showed "None set")
open(f"{t}/apps/system/mimeinfo.cache", "w").write("[MIME Cache]\naudio/mpeg=gone.desktop;vlc.desktop;\n")
assert json.loads(run("get", "defaults.music")) == "vlc.desktop", run("get", "defaults.music")
# Offered: the installed apps that open one of its types, by name, your copy's name; not a hidden one, nor others
assert ds.mime_apps("videos") == [{"value": "mpv.desktop", "label": "My mpv"},
                                  {"value": "vlc.desktop", "label": "VLC"}], ds.mime_apps("videos")
assert [o["value"] for o in ds.mime_apps("music")] == ["vlc.desktop"] and ds.mime_apps("mail") == []
# Set: through xdg-mime, the first type and the others this app opens (VLC opens mp4 and webm, not matroska)
assert run("set", "defaults.videos", '"vlc.desktop"') == "", "a default app's change applied as a setting"
assert calls() == ["default vlc.desktop video/mp4 video/webm"], "xdg-mime not run as meant"
run("set", "defaults.browser", '"librewolf.desktop"')
assert calls() == ["default librewolf.desktop x-scheme-handler/https x-scheme-handler/http text/html"]
# ...an app that doesn't open them, or isn't there: refused, xdg-mime not run
assert run("set", "defaults.videos", '"editor.desktop"').startswith("error"), "an app that can't open videos taken"
assert run("set", "defaults.pdf", '"nothere.desktop"').startswith("error")
assert calls() == []
# Nothing of it in settings.json or settings.lua
assert not os.path.exists(ds.SETTINGS) or not any(k.startswith("defaults.") for k in json.load(open(ds.SETTINGS)))
run("lua")
assert "defaults." not in open(f"{t}/dots/settings.lua").read()
P
echo "ok dots-settings-defaults"

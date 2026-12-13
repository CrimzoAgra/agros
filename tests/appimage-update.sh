#!/usr/bin/env bash
# appimage-update: an AppImage appimage-open installed, updated from its GitHub repo's latest release: left alone when
# it's that release already (its checksum), only said with --check, else downloaded, checked against the release's
# SHA256SUMS and installed through appimage-open; a download whose checksum doesn't match never installed; entries
# appimage-open didn't make left alone. It runs at every boot for each account, with nobody watching
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# (its copy beside the release library and a stand-in appimage-open, which it runs from its own folder)
mkdir -p "$t/lib/bin" "$t/lib/share/github-release" "$t/rel"
cp "$here/.local/bin/appimage-update" "$t/lib/bin/"
ln -s "$here/.local/share/github-release/lib.sh" "$t/lib/share/github-release/lib.sh"
# shellcheck disable=SC2016  # (expanded by the stand-in)
printf '#!/bin/sh\necho "appimage-open $* site=$APPIMAGE_WEBSITE $(cat "$2")" >>%s/calls\n' "$t" >"$t/lib/bin/appimage-open"
chmod +x "$t/lib/bin/appimage-open"
# The release: App-x86_64.AppImage ("v2") and its arm64 build, SHA256SUMS ($BADSUM: of another file); curl serves them
echo v2 >"$t/rel/App-x86_64.AppImage"
sums() { { echo "${BADSUM:-$(sha256sum <"$t/rel/App-x86_64.AppImage" | cut -d' ' -f1)}  App-x86_64.AppImage"
           echo "0000  App-arm64.AppImage"; } >"$t/rel/SHA256SUMS"; }
sums
cat >"$t/rel/latest" <<'J'
{"tag_name": "v2", "assets": [
 {"name": "App-arm64.AppImage", "size": 3, "browser_download_url": "https://github.com/o/app/releases/download/v2/App-arm64.AppImage"},
 {"name": "App-x86_64.AppImage", "size": 3, "browser_download_url": "https://github.com/o/app/releases/download/v2/App-x86_64.AppImage"},
 {"name": "SHA256SUMS", "size": 99, "browser_download_url": "https://github.com/o/app/releases/download/v2/SHA256SUMS"}]}
J
# shellcheck disable=SC2016
stub curl 'out=; url=${*: -1}; while (($#)); do [[ $1 == -o ]] && out=$2; shift; done
echo "curl $url" >>"'"$t"'/calls"
case $url in
    https://api.github.com/repos/o/app/releases/latest) f=latest ;;
    */v2/*) f=${url##*/} ;;
    *) exit 22 ;;
esac
if [[ -n $out ]]; then cp "'"$t"'/rel/$f" "$out"; else cat "'"$t"'/rel/$f"; fi'
# The installed app: appimage-open's entry naming its repo and file (v1, an older one); one of your own beside it
h=$t/home apps=$t/home/.local/share/applications
mkdir -p "$apps" "$h/Applications"
echo v1 >"$h/Applications/app.AppImage"
printf '%s\n' '[Desktop Entry]' '# Made by ~/.local/bin/appimage-open' 'Name=App' "Exec=$h/Applications/app.AppImage %U" \
    'X-AppImage-Website=https://github.com/o/app' "X-AppImage-Path=$h/Applications/app.AppImage" >"$apps/app.desktop"
printf '%s\n' '[Desktop Entry]' 'Name=Mine' 'X-AppImage-Website=https://github.com/o/mine' >"$apps/mine.desktop"
upd() { rm -f "$t/calls"; HOME=$h PATH=$t/bin:$PATH "$t/lib/bin/appimage-update" "$@" 2>&1; }

# --check: the newer release said, nothing downloaded or installed; your own entry's repo never asked about
out=$(upd --check) || fail "--check failed: $out"
[[ $out == "o/app: update available (App-x86_64.AppImage)" ]] || fail "--check didn't say the update: $out"
! grep -q "appimage-open\|curl .*App-x86_64.AppImage$" "$t/calls" || fail "--check downloaded or installed: $(cat "$t/calls")"
! grep -q "o/mine" "$t/calls" || fail "an entry appimage-open didn't make looked up: $(cat "$t/calls")"

# An update: the x86_64 build downloaded and installed through appimage-open, as from its repo
out=$(upd) || fail "the update failed: $out"
grep -qx "appimage-open --install .*/App-x86_64.AppImage site=https://github.com/o/app v2" "$t/calls" ||
    fail "the release's x86_64 AppImage not installed through appimage-open: $out / $(cat "$t/calls")"
[[ $out == *"o/app: installed App-x86_64.AppImage"* ]] || fail "the install not said: $out"

# On that release already (its checksum): left alone
echo v2 >"$h/Applications/app.AppImage"
out=$(upd) || fail "up to date, yet it failed: $out"
[[ $out == "o/app: up to date (App-x86_64.AppImage)" ]] && ! grep -q appimage-open "$t/calls" ||
    fail "an app on the latest release downloaded or installed again: $out / $(cat "$t/calls")"

# A download whose checksum doesn't match the release's: never installed, failed
echo v1 >"$h/Applications/app.AppImage"
BADSUM=$(sha256sum <<<"tampered" | cut -d' ' -f1) sums
if out=$(upd); then fail "a download with the wrong checksum succeeded: $out"; fi
! grep -q appimage-open "$t/calls" || fail "a download with the wrong checksum installed: $(cat "$t/calls")"
[[ $out == *"checksum mismatch, not installed"* ]] || fail "the mismatch not said: $out"
echo "ok appimage-update"

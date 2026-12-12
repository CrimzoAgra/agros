#!/usr/bin/env bash
# flatpak-apps: the everyday apps installed as Flatpaks for you, each once (one removed later not again); the settings
# of the package each replaces copied to its Flatpak's folder right after it's installed, never over any it has; one
# you have already marked done untouched; Caelestia's GTK colours and theme given to Flatpaks; one that failed tried
# again at the next run, said, exit 1. agros-welcome runs it, and flatpak-apps.service at login; agros-desktop no longer
# brings the packages, and the update takes them away
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
grep -q '"$helpers/flatpak-apps"' "$here/.local/bin/agros-welcome" || fail "agros-welcome doesn't run flatpak-apps"
grep -q 'flatpak-apps.service' "$here/packages/agros-scripts/PKGBUILD" || fail "flatpak-apps.service not installed"
for p in libreoffice-fresh obsidian qbittorrent localsend gnome-calculator; do
    grep -qE "^\s+.*\b$p\b" <(grep -v '^\s*#' "$here/packages/agros-desktop/PKGBUILD") && fail "agros-desktop still brings $p"
    grep -qx "$p" "$here/packages/agros-system/agros-retired" || fail "$p not on the retired list (an update leaves the package)"
done
h=$t/home sb=$t/bin
mkdir -p "$sb" "$h/.config/libreoffice/4/user" "$h/.config/qBittorrent" "$h/.local/share/qBittorrent/BT_backup" "$h/.config/obsidian"
echo profile >"$h/.config/libreoffice/4/user/registrymodifications.xcu"
echo torrents >"$h/.local/share/qBittorrent/BT_backup/a.torrent"; echo conf >"$h/.config/qBittorrent/qBittorrent.conf"
echo mine >"$h/.config/obsidian/obsidian.json"
# (Obsidian's Flatpak has settings of its own already: kept)
mkdir -p "$h/.var/app/md.obsidian.Obsidian/config/obsidian" && echo flat >"$h/.var/app/md.obsidian.Obsidian/config/obsidian/obsidian.json"
# (flatpak: what's installed in $t/installed; FAIL_ID fails its install; every call noted)
cat >"$sb/flatpak" <<S
#!/bin/sh
echo "\$*" >>"$t/calls"
case "\$1" in
info) grep -qx "\$2" "$t/installed" 2>/dev/null ;;
install) id=\$(eval echo \\\${\$#}); [ "\$id" = "\${FAIL_ID:-}" ] && exit 1; echo "\$id" >>"$t/installed" ;;
esac
S
printf '#!/bin/sh\nprintf "%%s|" "$@" >>%q; echo >>%q\n' "$t/notes" "$t/notes" >"$sb/notify-send"
chmod +x "$sb"/*
echo org.gnome.Weather >"$t/installed"  # (one you have already)
fa() { HOME=$h XDG_CONFIG_HOME=$h/.config XDG_DATA_HOME=$h/.local/share XDG_STATE_HOME=$h/.local/state PATH=$sb:$PATH \
    FAIL_ID=${FAIL_ID:-} "$here/.local/bin/flatpak-apps"; }
FAIL_ID=org.gnome.Maps fa && fail "a failed install not said by its exit"
v=$h/.var/app
[[ $(cat "$v/org.libreoffice.LibreOffice/config/libreoffice/4/user/registrymodifications.xcu") == profile ]] ||
    fail "LibreOffice's profile not carried over"
[[ $(cat "$v/org.qbittorrent.qBittorrent/data/qBittorrent/BT_backup/a.torrent") == torrents &&
    $(cat "$v/org.qbittorrent.qBittorrent/config/qBittorrent/qBittorrent.conf") == conf ]] || fail "qBittorrent's torrents or settings not carried over"
[[ $(cat "$v/md.obsidian.Obsidian/config/obsidian/obsidian.json") == flat ]] || fail "a Flatpak's own settings replaced by the package's"
[[ $(cat "$h/.config/libreoffice/4/user/registrymodifications.xcu") == profile ]] || fail "the package's settings not left where they were"
done_file=$h/.local/state/agros/flatpak-apps
grep -qx org.libreoffice.LibreOffice "$done_file" && grep -qx org.gnome.Weather "$done_file" && ! grep -qx org.gnome.Maps "$done_file" ||
    fail "the apps done not noted, or a failed one noted: $(cat "$done_file")"
grep -c '^install .*org.gnome.Weather$' "$t/calls" >/dev/null && fail "one you had already installed again"
grep -q -- '--filesystem=xdg-config/gtk-3.0:ro --filesystem=xdg-config/gtk-4.0:ro' "$t/calls" && grep -q 'install .*org.gtk.Gtk3theme.adw-gtk3-dark' "$t/calls" ||
    fail "Flatpaks not given Caelestia's GTK colours and theme: $(cat "$t/calls")"
grep -q "Some apps didn't move to Flatpaks|Maps: tried again" "$t/notes" || fail "a failed one not said: $(cat "$t/notes")"
# Again: only the failed one; one you removed since (LibreOffice) not put back; then nothing at all, nothing said
sed -i '/^org.libreoffice.LibreOffice$/d' "$t/installed"; : >"$t/calls"; : >"$t/notes"
fa || fail "the second run failed"
[[ $(grep -c '^install .*flathub org\.' "$t/calls") == 1 ]] && grep -q 'flathub org.gnome.Maps$' "$t/calls" ||
    fail "not only the failed one installed again (one you removed put back?): $(grep '^install' "$t/calls")"
: >"$t/calls"; : >"$t/notes"; fa || fail "a run with nothing to do failed"
! grep -q '^install .*flathub org\.' "$t/calls" && [[ ! -s $t/notes ]] || fail "something installed or said with nothing to do"
echo "ok flatpak-apps"

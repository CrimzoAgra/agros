#!/usr/bin/env bash
# agros-system's install with Bluetooth masked (a desktop without it, CachyOS set up before AgrOS): the boot's update and
# the shutdown's install still enabled. One systemctl enable of all four fails whole on the masked one (systemd's own
# behaviour, run here offline on a throwaway root), and post_upgrade never enables them again: no updates, silently
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
r=$t/root
export AGROS_ROOT=$r
mkdir -p "$r/usr/lib/systemd/system" "$r/etc/systemd/system" "$r/etc/pam.d"
for u in bluetooth.service auto-update.service auto-update-install.service paccache.timer; do
    printf '[Unit]\nDescription=%s\n[Service]\nExecStart=/bin/true\n[Install]\nWantedBy=multi-user.target\n' "$u" \
        >"$r/usr/lib/systemd/system/$u"
done
[[ -n $(command -v systemctl) ]] || { skipped "no systemctl"; echo "ok agros-system-masked-unit"; exit 0; }
ln -s /dev/null "$r/etc/systemd/system/bluetooth.service"
# (enable and is-enabled: systemd's own, on the throwaway root; anything else a no-op)
real=$(command -v systemctl)
stub systemctl "case \$1 in enable | is-enabled) exec $(printf %q "$real") --root=$(printf %q "$r") \"\$@\" 2>>$(printf %q "$t/systemctl.err") ;; esac; exit 0"
stub ufw 'exit 1'
stub hwclock 'exit 0'
# shellcheck source=/dev/null
(set +e; PATH=$t/bin:$PATH; . "$here/packages/agros-system/agros-system.install"; post_install; post_upgrade) >/dev/null 2>&1
# (-L: the links point at /usr/lib as the installed machine sees it, not inside the throwaway root)
[[ -L $r/etc/systemd/system/multi-user.target.wants/auto-update.service &&
    -L $r/etc/systemd/system/multi-user.target.wants/auto-update-install.service ]] ||
    fail "with bluetooth.service masked, the automatic update's services were never enabled: $(ls -R "$r/etc/systemd/system"); systemctl said: $(cat "$t/systemctl.err" 2>/dev/null)"
echo "ok agros-system-masked-unit"

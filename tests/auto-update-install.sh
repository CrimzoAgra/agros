#!/usr/bin/env bash
# agros-system's auto-update (packages/agros-system/auto-update), with its paths moved into a
# throwaway folder and pacman/snapper (and the boot half's curl, flatpak, sudo) stand-ins. The install at shutdown
# (--install): the safety snapshot taken without DBus (at shutdown snapperd can't be started over it), a failed install
# puts pacman's package lists back, and how it went is written down for agros-check (ok, held for a new Qt, failed,
# nothing to install); nothing installed from a boot download that didn't finish or under another of pacman's users,
# counted without wiping a failed or held install, and said by agros-check; the boot's lists taken by content or the
# mirror's time (not the time a copy gave them); one cut off has pacman's lists put back at the next boot. The generated
# script is shellchecked, and shutdown's own time limit is longer than the install's; the boot's download's unit holds off
# neither shutdown nor sleep
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
# (the batteries battery-low reads: none, but where a test makes them; never this machine's own)
export AGROS_POWER_SUPPLY=$t/ps
mkdir -p "$t/bin" "$t/pac/sync" "$t/au/db/sync"
# The script as agros-system installs it (agros-scripts' helpers, pacman-lock-holder and wait-online, from here)
au=$here/packages/agros-system
# (the AgrOS users: just this one. --as: mktemp and rm run, update-kinds and flatpak-bundle-update noted, not run (they'd
# update this machine's own); update-kinds hands $KINDS_NOTE back on fd 3, flatpak-bundle-update --fetch finds
# something with $FETCHED. --notify and --notify-wait noted; --notify-wait tells someone, but with $NOBODY)
# shellcheck disable=SC2016  # (expanded by the stand-in)
printf '#!/bin/bash\ncalls=%s/calls\n%s\n' "$t" 'case $1 in
    --list) id -un; [ -z "${TWO_USERS:-}" ] || id -un ;;
    --as) shift 2; echo "as $*" >>"$calls"; while [ "$1" = --fd ]; do shift 2; done
        [ -z "${TWO_USERS:-}" ] || ! IFS= read -r -t 1 line || echo "stdin $line" >>"$calls"
        case "$*" in
            mktemp* | "rm -rf -- "*) exec "$@" ;;
            *update-kinds*) [ -z "${KINDS_NOTE:-}" ] || printf "%s\n" "$KINDS_NOTE" >&3 ;;
            *--fetch*) [ -z "${FETCHED:-}" ] || echo app >"${@: -1}/fetched" ;;
        esac ;;
    --notify) shift; echo "notify-later $*" >>"$calls"; [ -z "${TWO_USERS:-}" ] || ! IFS= read -r -t 1 line || echo "stdin $line" >>"$calls" ;;
    --notify-wait) shift; echo "notify $*" >>"$calls"; [ -z "${NOBODY:-}" ] ;;
esac' >"$t/bin/agros-each-user"
chmod +x "$t/bin/agros-each-user"
sed -e "s|/var/lib/auto-update|$t/au|g" -e "s|/var/lib/pacman|$t/pac|g" -e "s|/var/log/auto-update.log|$t/log|g" \
    -e "s|for m in /boot |for m in $t/boot |" -e "s|/etc/grub.d/41_snapshots-btrfs|$t/grub-btrfs|g" \
    -e "s|\${AGROS_EACH_USER:-/usr/lib/agros/bin/agros-each-user}|$t/bin/agros-each-user|" \
    -e "s|/usr/lib/agros/auto-update-aur|$t/auto-update-aur|g; s|/usr/lib/agros/auto-update |$t/auto-update |g" \
    -e "s|/usr/lib/agros/bin/|$here/.local/bin/|g" \
    -e "s|/var/lib/agros/|$t/agros/|g" -e "s|/usr/share/pacman/keyrings/agros.gpg|$t/agros.gpg|g" \
    -e "s|/usr/share/agros/retired|$t/retired|g" -e "s|/usr/lib/agros/boot-trial|$t/boot-trial|g" \
    "$au/auto-update" >"$t/auto-update"
# (agros-boot's boot-trial: noted; pending only with $TRIAL_PENDING, said; the snapshot armed $TRIAL_SNAP, none else)
printf '#!/bin/sh\nif [ "$1" = pending ]; then [ -n "$TRIAL_PENDING" ] && echo "not confirmed yet"; exit $?; fi\nif [ "$1" = snapshot ]; then [ -n "$TRIAL_SNAP" ] && echo "$TRIAL_SNAP"; exit $?; fi\necho "boot-trial $*" >>%s/calls\n' "$t" >"$t/boot-trial"; chmod +x "$t/boot-trial"
sed -e "s|/var/lib/auto-update|$t/au|g" -e "s|/usr/lib/agros/auto-update-aur|$t/auto-update-aur|g" \
    -e "s|/usr/lib/agros/bin/|$here/.local/bin/|g" "$au/auto-update-aur" >"$t/auto-update-aur"
grep -q -- '--install' "$t/auto-update" || fail "auto-update has no --install"
# (the script itself checked: nothing else reads it before it runs at boot and shutdown)
bash -n "$t/auto-update" || fail "the generated auto-update doesn't parse"
if command -v shellcheck >/dev/null; then
    out=$(shellcheck -s bash "$t/auto-update") || fail "shellcheck on the generated auto-update: $out"
fi
# The upstream gate failing, at boot as at shutdown: pacman.conf as it is (its Include holds Hyprland), never the copy an
# earlier run made for older lists (a newer Hyprland, not checked yet, let through)
gates=$(grep '/update-gate ' "$au/auto-update")
[[ $(wc -l <<<"$gates") == 2 && $(grep -c '|| cp /etc/pacman.conf "$gated"$' <<<"$gates") == 2 ]] ||
    fail "a run through the upstream gate without its fallback: $gates"
# The boot's download (only that: the install is at shutdown) holds off neither power off nor sleep
unit=$(cat "$au/auto-update.service")
[[ $(grep '^ExecStart=' <<<"$unit") == "ExecStart=/usr/lib/agros/auto-update" ]] ||
    fail "auto-update.service doesn't start the download by itself: $(grep '^ExecStart=' <<<"$unit")"
grep -q 'systemd-inhibit' <<<"$unit" && fail "the boot's download blocks shutdown and sleep (systemd-inhibit)"
# Flatpaks from a file at boot: downloaded with nothing held, then reinstalled with sleep and power off held by root
# (logind refuses the user that hold outside a session) around that step alone, under its own half hour; the
# system-wide ones once as root, each user's as them, through the same steps
# shellcheck disable=SC2016  # (the generated script's own text)
{ grep -q -- '"$@" '"$here"'/.local/bin/flatpak-bundle-update --fetch "$fetched" || apps_ok=0$' "$t/auto-update" &&
    ! grep -q systemd-inhibit <<<"$(grep -- '--fetch "$fetched"' "$t/auto-update")" &&
    grep -q '^ *timeout 30m systemd-inhibit --what=sleep:shutdown --mode=block ' <<<"$(grep -B2 -- '--install-fetched "$fetched"' "$t/auto-update")" &&
    grep -qx 'bundles' "$t/auto-update" && grep -qx '    bundles "$each_user" --as "$user"' "$t/auto-update" &&
    grep -qx '    "$@" rm -rf -- "$fetched"' "$t/auto-update" &&
    # (on disk: the file and the repo it's read into, in /tmp, took memory)
    grep -qx '    fetched=$("$@" mktemp -d -p /var/tmp agros-flatpak.XXXXXX) || return 0' "$t/auto-update" &&
    [[ $(grep -v '^ *#' "$t/auto-update" | grep -c 'flatpak-bundle-update') == 4 ]]; } ||
    fail "the boot's Flatpak reinstall not held by root around that step alone (root's and each user's): $(grep -n -A14 '^bundles() {' "$t/auto-update")"
# Shutdown's own limit (the targets' JobTimeoutSec) longer than the install's (TimeoutStopSec), so it can't cut it off
stop=$(sed -n 's/^TimeoutStopSec=\([0-9]*\)min$/\1/p' "$au/auto-update-install.service")
job=$(grep -o 'JobTimeoutSec=[0-9]*min' "$au/auto-update-timeout.conf" | grep -o '[0-9]*')
{ [[ -n $stop && -n $job ]] && ((job > stop)); } || fail "shutdown's limit ($job min) not longer than the install's ($stop min)"
# The install at shutdown after every user session (Hyprland, the shell, an Updates run's pacman): stopped in the
# reverse order, so before systemd-user-sessions (and the boot's download), after the network (still up for hooks)
unit=$(cat "$au/auto-update-install.service")
{ grep -qxE 'Before=.*\bsystemd-user-sessions\.service\b.*' <<<"$unit" && grep -qxE 'Before=.*\bauto-update\.service\b.*' <<<"$unit" &&
    grep -qxE 'After=.*\bnetwork\.target\b.*' <<<"$unit" &&
    # (nor on /boot's mount: before systemd-user-sessions, the login screen waited on a slow boot partition)
    ! grep -qE '/boot|boot\.mount' <<<"$(grep -E '^(RequiresMountsFor|After|Requires)=' <<<"$unit")"; } || fail "the install's unit not ordered after user sessions: $unit"
# ...and before udisks2 and the system bus stop (fwupd finds the EFI partition through udisks2)
{ grep -qxE 'After=.*\budisks2\.service\b.*' <<<"$unit" && grep -qxE 'After=.*\bdbus\.service\b.*' <<<"$unit" &&
    grep -qx 'Wants=udisks2.service' <<<"$unit"; } || fail "the install's unit not ordered before udisks2 stops: $unit"
# pacman: -Qu says what's waiting ($QU, exit $QU_RC; $QU_ERR on stderr); -Su installs (exit $PACMAN_RC; $PACMAN_HANG: hangs, to be cut off);
# -Sy the boot's lists ($SY_ERR: fails, saying it), -Suw its download ($SYUW_RC; $SUW_ERR: fails, saying it), -Sw the
# keyrings' download first and -S their install first (exit $KEYRING_RC); -Si the version a package would update to ($SI_NEW);
# -Qdttq the dependencies nothing needs ($ORPHANS, a space between two), -Qqd those in as a dependency ($DEPS), -Rns
# removes (exit $RNS_RC)
cat >"$t/bin/pacman" <<EOF
#!/bin/sh
case \$1 in
    -Qu) [ -z "\$QU" ] || printf '%s\n' "\$QU"; [ -z "\$QU_ERR" ] || echo "\$QU_ERR" >&2; exit \${QU_RC:-0} ;;
    -Q) [ -n "\$Q_HAVE" ] || exit 1
        case " \$* " in *" -- "*) for n in \$(echo "\$*" | sed 's/.* -- //'); do echo "\$n \$Q_HAVE"; done ;; *) echo "\$2 \$Q_HAVE" ;; esac ;;
    -Qdttq) [ -n "\$ORPHANS" ] || exit 1; printf '%s\n' \$ORPHANS ;;
    -Qqd) [ -z "\$DEPS" ] || printf '%s\n' \$DEPS ;;
    -Rns) echo "pacman \$* (SNAP_PAC_SKIP=\$SNAP_PAC_SKIP)" >>"$t/calls"; exit \${RNS_RC:-0} ;;
    -Su) echo "pacman \$* (SNAP_PAC_SKIP=\$SNAP_PAC_SKIP)" >>"$t/calls"; echo "installing foo"
        # (the boot partition kept open by the install all along)
        fds=\$(ls -l /proc/\$PPID/fd 2>/dev/null); case "\$fds" in *" $t/boot"*) echo "boot held" >>"$t/calls" ;; esac
        [ -z "\$PACMAN_HANG" ] || { echo \$\$ >"$t/hung"; exec sleep 60; }
        case " \$* " in *" agros-aur/"*) [ -z "\$PACMAN_AUR_RC" ] || { echo "error: failed to commit transaction (conflicting files)"; exit 1; } ;; esac
        # (\$CONFLICT: that package's update conflicts with bar, pacman's own words, until pacman.conf holds it;
        # \$CONFLICT_ALWAYS: still. Its question answered on stdin, as pacman reads it: yes, bar removed, but
        # \$CONFLICT_BREAKS: that breaks another package, refused)
        conf=\$(echo " \$* " | sed 's/.* --config \([^ ]*\) .*/\1/')
        if [ -n "\$CONFLICT" ] && { [ -n "\$CONFLICT_ALWAYS" ] || ! grep -q "^IgnorePkg = .*\$CONFLICT" "\$conf"; }; then
            printf ':: %s-2-1 and bar-1-1 are in conflict. Remove bar? [y/N] ' "\$CONFLICT" >&2
            read -r answer; echo "\$answer"
            if [ "\$answer" = y ]; then
                [ -z "\$CONFLICT_BREAKS" ] || { echo "error: failed to prepare transaction (could not satisfy dependencies)"; echo ":: removing bar breaks dependency 'bar' required by baz"; exit 1; }
                echo "removing bar" >>"$t/calls"
            else
                echo "error: unresolvable package conflicts detected"
                echo "error: failed to prepare transaction (conflicting dependencies)"; echo; echo ":: \$CONFLICT-2-1 and bar-1-1 are in conflict"; exit 1
            fi
        fi
        # (\$SU_HOOKS: its hooks after the packages, as pacman numbers them)
        [ -z "\$SU_HOOKS" ] || printf ':: Running post-transaction hooks...\\n( 1/2) a\\n( 2/2) b\\n'
        [ "\${PACMAN_RC:-0}" = 0 ] || echo "error: boom"; exit \${PACMAN_RC:-0} ;;
    -Sy) echo "sync \$*" >>"$t/syncs"
        case " \$* " in *" --config "*) ;; *) [ -z "\$SY_ERR_FIRST" ] || { echo "\$SY_ERR_FIRST" >&2; exit 1; } ;; esac
        [ -z "\$SY_ERR" ] || { echo "\$SY_ERR" >&2; exit 1; }; exit 0 ;;
    -Sw) echo "keyrings-download \$*" >>"$t/calls" ;;
    -S) echo "pacman \$* (SNAP_PAC_SKIP=\$SNAP_PAC_SKIP)" >>"$t/calls"; exit \${KEYRING_RC:-0} ;;
    # (every name after --, as pacman does)
    -Si) [ -z "\$SI_NEW" ] || for n in \$(echo "\$*" | sed 's/.* -- //'); do printf 'Name            : %s\\nVersion         : %s\\n\\n' "\$n" "\$SI_NEW"; done; exit 0 ;;
    -Suw) echo "download \$*" >>"$t/calls"; [ -e "$t/au/downloading" ] && echo "download marked" >>"$t/calls"
        [ -z "\$SUW_ERR" ] || { echo "\$SUW_ERR" >&2; exit 1; }
        exit \${SYUW_RC:-0} ;;
    # (\$SUW_BREAKS: a library's update breaking the held hyprland, until it's held too: pacman's dry run says so)
    -Sup) if [ -n "\$SUW_BREAKS" ] && ! grep -q "IgnorePkg = libfoo" "\$3"; then
            echo "error: failed to prepare transaction (could not satisfy dependencies)"
            echo ":: installing libfoo (2-1) breaks dependency 'libfoo.so=1-64' required by hyprland"; exit 1
        fi
        # (what it would install, conflict-hold's: foo, unless pacman.conf holds it)
        case "\$*" in *--print-format*) grep -q '^IgnorePkg = .*foo' "\$3" || echo "foo 2-1" ;; esac ;;
esac
EOF
# (the snapshots' folder: the one snapper's stand-in makes, 42, there)
export AGROS_SNAPSHOTS=$t/snaps; mkdir -p "$t/snaps/42"
# snapper at shutdown: over DBus it fails (snapperd can't start while the system goes down), and only what worked is noted
cat >"$t/bin/snapper" <<EOF
#!/bin/sh
# (its list of snapshots with --columns: \$SNAP_LIST; a modify noted apart, in snapmod)
case " \$* " in *" --no-dbus "*" --columns "*) printf '%s\\n' "\$SNAP_LIST"; exit 0 ;; *" --no-dbus "*" modify "*) echo "snapper \$*" >>"$t/snapmod"; exit 0 ;; esac
case " \$* " in *" --no-dbus "*) echo "snapper \$*" >>"$t/calls" ;; *) exit 1 ;; esac
# (the new snapshot's number, -p)
case " \$* " in *" create "*" -p "*) echo 42 ;; esac
EOF
for s in curl flatpak; do printf '#!/bin/sh\nexit 0\n' >"$t/bin/$s"; done
# (through PAM, never: a logind session for the user)
for s in sudo runuser su; do printf '#!/bin/sh\necho "PAM %s" >>%s/calls\nexit 1\n' "$s" "$t" >"$t/bin/$s"; done
# shellcheck disable=SC2016
printf '#!/bin/sh\nwhile [ "${1#--}" != "$1" ]; do shift; done\nexec "$@"\n' >"$t/bin/systemd-inhibit"
# fwupd: nothing waiting ($FW: get-updates' JSON); fwupdtool, the shutdown's, noted (exit $FWTOOL_RC; $FW_LEFT: what
# it still offers after, a device it skipped, saying why; $FW_NOROOM: the EFI partition too small); systemd-run noted
# shellcheck disable=SC2016  # (expanded by the stand-ins)
printf '#!/bin/sh\n[ "$1" = get-updates ] && [ -n "$FW" ] && { echo "$FW"; exit 0; }\nexit 2\n' >"$t/bin/fwupdmgr"
# shellcheck disable=SC2016
printf '#!/bin/sh\nif [ "$1" = get-updates ]; then [ -n "$FW_LEFT" ] && echo "$FW_LEFT"; exit 0; fi\necho "fwupdtool $*" >>%s/calls\necho "flashing"\n[ -z "$FW_LEFT" ] || echo "  ‣ Device requires AC power to be connected"\n[ -z "$FW_NOROOM" ] || echo "/boot does not have sufficient space, required 64.0 MB, need additional 30.0 MB"\nexit ${FWTOOL_RC:-0}\n' "$t" >"$t/bin/fwupdtool"
printf '#!/bin/sh\necho "systemd-run $*" >>%s/calls\n' "$t" >"$t/bin/systemd-run"
# modprobe: noted apart (the boot's modules, loaded before anything else; not in calls, which an install of nothing
# leaves empty)
printf '#!/bin/sh\necho "modprobe $*" >>%s/modprobe\n' "$t" >"$t/bin/modprobe"
# fstab and mounts (this machine's not read): $FSTAB_BOOT puts /boot in fstab, $BOOT_UNMOUNTED has it not mounted
# shellcheck disable=SC2016  # (expanded by the stand-ins)
# (and what's mounted there: $BOOT_FSTYPE, autofs an automount's placeholder; the boot folder a throwaway one)
mkdir -p "$t/boot"
cat >"$t/bin/findmnt" <<EOF
#!/bin/sh
case "\$*" in
    "--fstab -n -o TARGET $t/boot") [ -z "\$FSTAB_BOOT" ] || echo "$t/boot" ;;
    *FSTYPE*"--mountpoint $t/boot") echo "\${BOOT_FSTYPE:-vfat}" ;;
    # (the root's: \$ROOT_FSTYPE, overlay a booted snapshot's)
    "-no FSTYPE /") echo "\${ROOT_FSTYPE:-btrfs}" ;;
esac
exit 0
EOF
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ -z "$BOOT_UNMOUNTED" ]\n' >"$t/bin/mountpoint"
# pgrep -x: something taking pacman's lock running ($HOLDER_RUNS: a process of its own, as lock_holder reads its command
# line); the rest: nothing. systemctl list-jobs: $JOBS
# (a pacman on these lists: its --dbpath the test's, as pacman-lock-holder reads it)
printf '#!/bin/sh\nsleep 300\n' >"$t/holder"; chmod +x "$t/holder"
"$t/holder" --dbpath "$t/pac" 2>/dev/null & holder=$!
disown "$holder"  # (killed at the end without a job notice after "ok")
on_exit 'pkill -P $holder; kill $holder'
# shellcheck disable=SC2016  # (expanded by the stand-ins)
printf '#!/bin/sh\n[ "$1" = -x ] && [ -n "$HOLDER_RUNS" ] && { echo %s; exit 0; }\nexit 1\n' "$holder" >"$t/bin/pgrep"
# (a shutdown's own job queued, a power off, but where a test says otherwise; $JOBS_FAIL: systemctl can't list them)
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ "$1" != list-jobs ] || { [ -z "$JOBS_FAIL" ] || exit 1; printf "%%s\n" "$JOBS"; }\nexit 0\n' >"$t/bin/systemctl"
export JOBS="  41 poweroff.target start waiting"
chmod +x "$t/bin/"* "$t/auto-update" "$t/auto-update-aur"
export PATH=$t/bin:$PATH QU="foo 1-1 -> 2-1"
# (Quickshell built for the Qt here, whatever this machine's own says: update-kinds --qt-mismatch)
printf '#!/bin/sh
exit 0
' >"$t/bin/quickshell"; chmod +x "$t/bin/quickshell"
# pacman's list the one an earlier install put there (copied before cp -p: its time the copy's, now), the download's
# newer but with the mirror's time, earlier: still taken (by content, it's this one's own copy)
lists() {
    echo old >"$t/pac/sync/core.db"
    mkdir -p "$t/au/copied"; sha256sum <"$t/pac/sync/core.db" >"$t/au/copied/core.db.sum"
    echo new >"$t/au/db/sync/core.db"; touch -d '2 hours ago' "$t/au/db/sync/core.db"; touch "$t/au/db/complete"
}
res() { cat "$t/au/install-result" 2>/dev/null; }
# (the apps' part at boot: once in 20 h, its mark apps-done. A boot that checks it: the last one's mark a day old)
next_day() { [[ ! -e $t/au/apps-done ]] || touch -d '21 hours ago' "$t/au/apps-done"; }
boot() { next_day; "$t/auto-update"; }

lists
"$t/auto-update" --install || fail "the install failed: $(cat "$t/log")"
grep -q "^snapper.* create " "$t/calls" || fail "no safety snapshot taken: $(cat "$t/calls")"
grep -q "^pacman -Su" "$t/calls" || fail "nothing installed: $(cat "$t/calls")"
# (no grub-btrfs here: the boot menu's list left alone, quietly)
grep -q "boot menu" "$t/log" && fail "a missing boot menu tool said: $(cat "$t/log")"
grep -q "^pacman -Su .*(SNAP_PAC_SKIP=y)" "$t/calls" || fail "snap-pac's snapshots (failing over DBus at shutdown) not skipped: $(cat "$t/calls")"
[[ $(cat "$t/pac/sync/core.db") == new ]] || fail "the boot's package lists weren't used"
[[ $(res) == "ok "* ]] || fail "the install's result not written down: $(res)"
[[ ! -e $t/au/installing && ! -e $t/au/prev ]] || fail "an install that went fine left its marks"
# ...and the boots after it watched, this snapshot to come back if they fail (agros-boot's boot-trial)
grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" || fail "the boots after the install not watched: $(cat "$t/calls")"
# ...that snapshot kept out of snapper's cleanup while it's armed (no cleanup algorithm, marked AgrOS's): the number
# cleanup's ranges delete down to 2 while the disk is short of space, the one to come back to among them
grep -qx "snapper --no-dbus -c root modify -c  -u agros-trial=yes 42" "$t/snapmod" ||
    fail "the snapshot the boots come back to not kept out of snapper's cleanup: $(cat "$t/snapmod" 2>&1)"
# ...and handed back once it's no longer the one armed, at the next install or boot: only AgrOS's marked ones with no
# cleanup algorithm (41 armed still, 40 not; 39 already back, 38 someone else's)
snaps=$'number,cleanup,userdata\n41,,agros-trial=yes\n40,,"x=1,agros-trial=yes"\n39,number,agros-trial=yes\n38,,'
lists; : >"$t/snapmod"
SNAP_LIST=$snaps TRIAL_SNAP=@/.snapshots/41/snapshot "$t/auto-update" --install >/dev/null || fail "the install with kept snapshots failed"
[[ $(grep -- '-c number' "$t/snapmod") == "snapper --no-dbus -c root modify -c number -u agros-trial=no 40" ]] ||
    fail "a kept snapshot no longer armed not handed back alone (the armed one kept): $(cat "$t/snapmod")"
: >"$t/snapmod"
SNAP_LIST=$snaps "$t/auto-update" >/dev/null || fail "the boot with kept snapshots failed"
[[ $(grep -c -- ' -c number -u agros-trial=no 4[01]$' "$t/snapmod") == 2 ]] ||
    fail "the boot didn't hand back the kept snapshots with nothing armed: $(cat "$t/snapmod")"
# The last update's boots not confirmed yet (boot-trial pending): nothing installed, so its snapshot stays the one to
# come back to
lists; : >"$t/calls"
TRIAL_PENDING=1 "$t/auto-update" --install >/dev/null || fail "the install while the boots are watched failed"
[[ ! -s $t/calls ]] && grep -q "not confirmed yet: nothing installed" "$t/log" || fail "installed while the boots are watched: $(cat "$t/calls")"
# (counted as a skipped shutdown: agros-check says it after 3, a machine that never confirms one not waiting unsaid)
[[ $(cut -d' ' -f1 "$t/au/skipped" 2>/dev/null) =~ ^[0-9]+$ ]] || fail "a pending boot check not counted as a skip: $(cat "$t/au/skipped" 2>&1)"
rm -f "$t/au/skipped"
# An update rolled back (boot-rollback's note, a day ago): the restored system's ready download not installed, and the
# boot downloads nothing for the system, until 3 days after it (7 after a second in a row)
lists; : >"$t/calls"
echo "$(date -d '1 day ago' '+%F %H:%M') @/.snapshots/41/snapshot x 1" >"$t/au/rolled-back"
"$t/auto-update" --install >/dev/null || fail "the install while held failed"
[[ ! -s $t/calls ]] && grep -q "failed to boot, and the system from before it came back.*: nothing installed" "$t/log" ||
    fail "installed in the days after a rollback: $(cat "$t/calls")"
: >"$t/syncs"
QU='foo 1-1 -> 2-1' "$t/auto-update" >/dev/null || fail "the boot while held failed"
# The AUR builds' sandbox's modules loaded at the boot's start: an update that replaced the kernel meanwhile (Updates'
# paru) took its modules away, and pasta (tun) or bwrap's overlay of /usr (overlay) failed every build
for m in tun overlay; do
    grep -qx "modprobe -q $m" "$t/modprobe" || fail "the boot didn't load $m first: $(cat "$t/modprobe" 2>&1)"
done
# Snapper's installer limits made ranges at the boot too, by agros-system's install code (pacman's copy of it): a new
# install's snapper config is made after its package step, so its install found none
mkdir -p "$t/pac/local/agros-system-1-1" "$t/sroot/etc/snapper/configs"
cp "$au/agros-system.install" "$t/pac/local/agros-system-1-1/install"
printf '%s\n' 'NUMBER_LIMIT="50"' 'NUMBER_LIMIT_IMPORTANT="15"' >"$t/sroot/etc/snapper/configs/root"
AGROS_ROOT=$t/sroot "$t/auto-update" >/dev/null || fail "the boot with snapper's installer limits failed"
[[ $(cat "$t/sroot/etc/snapper/configs/root") == $'NUMBER_LIMIT="2-50"\nNUMBER_LIMIT_IMPORTANT="2-15"' ]] ||
    fail "the boot didn't make snapper's installer limits ranges: $(cat "$t/sroot/etc/snapper/configs/root")"
rm -rf "$t/pac/local/agros-system-1-1" "$t/sroot"
[[ ! -s $t/syncs && ! -e $t/au/db/complete ]] && grep -q "the system's updates wait until" "$t/log" ||
    fail "downloaded in the days after a rollback: $(cat "$t/syncs")"
out=$(Q_HAVE=1-1 HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"An update failed to start the desktop, so the system from before it came back by itself"*"@/.snapshots/41/snapshot): the system's updates wait 3 days"* ]] ||
    fail "agros-check didn't say the update was rolled back: $out"
# ...4 days after it: installed again; a second rollback in a row 4 days ago: still held
lists; : >"$t/calls"
echo "$(date -d '4 days ago' '+%F %H:%M') @/.snapshots/41/snapshot x 2" >"$t/au/rolled-back"
"$t/auto-update" --install >/dev/null && [[ ! -s $t/calls ]] || fail "installed 4 days after a second rollback in a row"
echo "$(date -d '4 days ago' '+%F %H:%M') @/.snapshots/41/snapshot x 1" >"$t/au/rolled-back"
"$t/auto-update" --install >/dev/null && grep -q "^pacman -Su" "$t/calls" || fail "still held 4 days after a rollback"
rm -f "$t/au/rolled-back"
grep -q "^installing foo" "$t/log" || fail "pacman's output not in the log"
# The splash says how far it's got: "Updates are underway (N%)", its packages (of those its dry run counted) then its
# hooks, never back, 100% once done (plymouth: the messages it's given)
printf '#!/bin/sh\ncase "$1" in --ping) exit 0 ;; display-message) echo "${2#--text=}" >>"%s/splash" ;; esac\n' "$t" >"$t/bin/plymouth"
chmod +x "$t/bin/plymouth"
lists; : >"$t/splash"
SU_HOOKS=1 "$t/auto-update" --install >/dev/null || fail "the install with its hooks failed: $(cat "$t/log")"
[[ $(sed 's/Updates are underway (\(.*\))/\1/' "$t/splash" | paste -sd' ') == "0% 85% 92% 99% 100%" ]] ||
    fail "the splash not told how far the install is: $(cat "$t/splash")"
grep -q "^( 2/2) b" "$t/log" || fail "pacman's output not passed on whole past the splash's count"
rm "$t/bin/plymouth"
# The snapshot into the boot menu's list right after it (grub-btrfsd, which would, is stopped at shutdown): by
# grub-btrfs's own script
printf '#!/bin/sh\necho "grub-btrfs $*" >>%s/calls\n' "$t" >"$t/grub-btrfs"
chmod +x "$t/grub-btrfs"
lists
: >"$t/calls"
"$t/auto-update" --install >/dev/null || fail "the install with grub-btrfs failed"
# (and the boots after it watched before pacman starts: an install cut off never got to the watch after it)
[[ $(grep -v '^boot held' "$t/calls" | cut -d' ' -f1 | paste -sd' ') == "snapper snapper grub-btrfs boot-trial pacman boot-trial" ]] ||
    fail "the snapshot not put in the boot menu (grub-btrfs) right after it, or the boots not watched before the install: $(cat "$t/calls")"
rm "$t/grub-btrfs"
# The packages AgrOS dropped (agros-system's retired list) removed after the install: only those in as a dependency
# that nothing needs (pacman -Qdttq); one installed by hand, or still needed, kept. A removal failing doesn't fail the
# update (said in the log); a failed install removes nothing
printf '%s\n' '# AgrOS dropped these' qview gone-too >"$t/retired"
lists; : >"$t/calls"
ORPHANS="libfoo qview" "$t/auto-update" --install >/dev/null || fail "the install with a package to retire failed"
[[ $(grep -o '^pacman -[A-Za-z]*' "$t/calls" | paste -sd' ' -) == "pacman -Su pacman -Rns" ]] ||
    fail "what AgrOS dropped not removed after the install: $(cat "$t/calls")"
grep -qx 'pacman -Rns --noconfirm -- qview (SNAP_PAC_SKIP=y)' "$t/calls" || fail "not just the dropped orphan removed: $(cat "$t/calls")"
lists; : >"$t/calls"
ORPHANS=libfoo "$t/auto-update" --install >/dev/null || fail "the install with nothing to retire failed"
grep -q -- '-Rns' "$t/calls" && fail "a package removed that was installed by hand or is needed: $(cat "$t/calls")"
lists; : >"$t/calls"
ORPHANS=qview RNS_RC=1 "$t/auto-update" --install >/dev/null || fail "a removal that failed failed the update"
[[ $(res) == "ok "* ]] && grep -q '^!! not removed (qview)' "$t/log" || fail "a failed removal not said, or the update not ok: $(res)"
lists; : >"$t/calls"
ORPHANS=qview PACMAN_RC=1 "$t/auto-update" --install >/dev/null && fail "a failed install reported success"
grep -q -- '-Rns' "$t/calls" && fail "removed after a failed install: $(cat "$t/calls")"
# (and with nothing to install: the update that dropped it came through Updates, whose old update-apps removed nothing)
lists; : >"$t/calls"
ORPHANS=qview QU='' QU_RC=1 "$t/auto-update" --install >/dev/null || fail "nothing to install, a package to retire: failed"
grep -qx 'pacman -Rns --noconfirm -- qview (SNAP_PAC_SKIP=y)' "$t/calls" ||
    fail "what AgrOS dropped not removed when there was nothing to install: $(cat "$t/calls")"
rm "$t/retired"

# A failed install: pacman's lists back as they were (not newer than its packages), and written down with pacman's reason
lists; : >"$t/calls"
echo new >"$t/au/db/sync/added.db"  # (a repo newly in pacman.conf: pacman had no list of it)
PACMAN_RC=1 "$t/auto-update" --install && fail "a failed install reported success"
[[ $(cat "$t/pac/sync/core.db") == old ]] || fail "pacman's package lists not put back after a failed install"
[[ ! -e $t/pac/sync/added.db ]] || fail "a newly added repo's list left behind after a failed install"
rm -f "$t/au/db/sync/added.db"
# (its boots watched all the same: pacman may have got part of it in)
grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" || fail "the boots after a failed install not watched: $(cat "$t/calls")"
[[ $(res) == "failed "*"error: boom" ]] || fail "a failed install not written down: $(res)"

# A new Qt: held back (the lists back as they were), said as held
lists
QU=$'qt6-base 6.9.0-1 -> 6.10.0-1\nfoo 1-1 -> 2-1' "$t/auto-update" --install || fail "a held install failed"
[[ $(res) == "held "* && -s $t/au/held && $(cat "$t/pac/sync/core.db") == old ]] || fail "a new Qt not held back: $(res)"
# A new Python (minor version) the same: held, its line alone in "held"; a Python bugfix release holds nothing
lists
QU=$'python 3.13.7-1 -> 3.14.0-1\nfoo 1-1 -> 2-1' "$t/auto-update" --install >/dev/null || fail "a held install failed"
[[ $(res) == "held "*"a new python"* && $(cat "$t/au/held") == "python 3.13.7-1 -> 3.14.0-1" ]] || fail "a new Python not held back: $(res)"
lists
QU=$'python 3.14.0-1 -> 3.14.1-1\nfoo 1-1 -> 2-1' "$t/auto-update" --install >/dev/null || fail "an install with a Python bugfix failed"
[[ $(res) == "ok "* ]] || fail "a Python bugfix release held the update back: $(res)"
# Nothing to install: ok (and no "held" left from before)
lists
QU='' QU_RC=1 "$t/auto-update" --install || fail "nothing to install failed"
[[ $(res) == "ok "* && ! -e $t/au/held ]] || fail "nothing to install not written down as ok: $(res)"
# Only what pacman.conf holds back (IgnorePkg's "[ignored]"): nothing to install (no snapshot, no pacman -Su), and an
# ignored new Qt holds nothing back
lists
: >"$t/calls"
QU='foo 1-1 -> 2-1 [ignored]' "$t/auto-update" --install || fail "only ignored updates failed"
[[ $(res) == "ok "* && ! -s $t/calls ]] || fail "ignored updates counted as waiting: $(res) $(cat "$t/calls")"
lists
: >"$t/calls"
QU=$'qt6-base 6.9.0-1 -> 6.10.0-1 [ignored]\nfoo 1-1 -> 2-1' "$t/auto-update" --install >/dev/null || fail "an install beside an ignored Qt failed"
[[ $(res) == "ok "* ]] && grep -q '^pacman -Su' "$t/calls" || fail "an ignored new Qt held the update back: $(res)"
# Nothing to install, with a warning on stderr: still ok, not a failure
lists
QU='' QU_ERR="warning: config file /etc/pacman.conf, line 9: directive 'X' not recognized" QU_RC=1 "$t/auto-update" --install ||
    fail "nothing to install with a warning failed"
[[ $(res) == "ok "* ]] || fail "a warning from pacman -Qu written down as a failure: $(res)"
# pacman can't list the updates: failed, the lists back
lists
QU_ERR="error: failed to init transaction" QU_RC=1 "$t/auto-update" --install && fail "pacman's error reported success"
[[ $(res) == "failed "*"failed to init transaction" && $(cat "$t/pac/sync/core.db") == old ]] ||
    fail "pacman's error listing the updates not written down as failed: $(res)"

# The boot's download didn't finish (cut off, or failed), or something using pacman still runs: nothing installed,
# pacman's lists left alone, the shutdowns counted beside how the last install went (failed, held: still said)
echo "qt6-base 6.9.0-1 -> 6.10.0-1" >"$t/au/held"
before=$(res)
for n in 1 2 3; do
    lists
    # (the third: one holding pacman's lock; the lock alone, with nothing behind it, is no reason)
    if ((n == 3)); then export HOLDER_RUNS=1; : >"$t/pac/db.lck"; else rm "$t/au/db/complete"; fi
    : >"$t/calls"
    "$t/auto-update" --install || fail "an install with no finished download failed"
    [[ $(cat "$t/pac/sync/core.db") == old && ! -s $t/calls ]] || fail "installed (run $n) from a download that didn't finish, or under pacman: $(cat "$t/calls")"
    [[ $(cut -d' ' -f1 "$t/au/skipped") == "$n" ]] || fail "the shutdowns with nothing installed not counted: $(cat "$t/au/skipped")"
done
unset HOLDER_RUNS
rm "$t/pac/db.lck"
[[ $(res) == "$before" && -s $t/au/held ]] || fail "a skipped install wiped how the last one went: $(res)"
grep -q "something using pacman still ran ($holder /bin/sh $t/holder --dbpath $t/pac)" "$t/log" || fail "skipped for pacman's other user, not said"
[[ $(cut -d' ' -f3- "$t/au/skipped") == "something using pacman still ran"* ]] || fail "the skip's reason not written down: $(cat "$t/au/skipped")"
# agros-check says it, and the failed install still
mkdir -p "$t/h"
for s in hyprctl Hyprland qs; do printf '#!/bin/sh\nexit 0\n' >"$t/bin/$s"; chmod +x "$t/bin/$s"; done
# (an administrator's account, as on a desktop: CI runs as root, not in wheel, and agros-check words its advice by it)
printf '#!/bin/sh\n[ "$1" = -nG ] && exec echo users wheel\nexec /usr/bin/id "$@"\n' >"$t/bin/id"; chmod +x "$t/bin/id"
out=$(Q_HAVE=6.9.0-1 HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true  # (problems: exit 1)
[[ $out == *"hasn't installed for 3 shutdowns in a row"*"the last: something using pacman still ran"* &&
    $out == *"failed to install at shutdown"* && $out == *"held back"* ]] ||
    fail "agros-check didn't say the skipped installs, or the failed or held one: $out"
# (the held Qt installed since, by Updates: not said any more, though only the next shutdown's install takes its file
# away; the old one still installed: said)
out=$(Q_HAVE=6.10.0-1 HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ -s $t/au/held && $out != *"held back"* ]] || fail "a held-back Qt said after it was installed: $out"
out=$(Q_HAVE=6.9.0-1 HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"held back"* ]] || fail "a held-back Qt said gone while the old one is still installed: $out"
# The boot partition in fstab but not mounted: nothing installed (a kernel would go to the folder under it), said
lists
: >"$t/calls"
FSTAB_BOOT=1 BOOT_UNMOUNTED=1 "$t/auto-update" --install || fail "an install with /boot not mounted failed"
[[ $(cat "$t/pac/sync/core.db") == old && ! -s $t/calls && $(cut -d' ' -f3- "$t/au/skipped") == "the boot partition ($t/boot) isn't mounted" ]] ||
    fail "installed with /boot not mounted, or not said: $(cat "$t/calls") $(cat "$t/au/skipped")"
FSTAB_BOOT=1 "$t/auto-update" --install >/dev/null || fail "an install with /boot mounted failed"
{ grep -q "^pacman -Su" "$t/calls" && grep -qx "boot held" "$t/calls"; } ||
    fail "nothing installed with /boot mounted, or /boot not kept busy through it: $(cat "$t/calls")"
# An automount's placeholder (autofs) still there after a look inside: not mounted, nothing installed
lists
: >"$t/calls"
FSTAB_BOOT=1 BOOT_FSTYPE=autofs "$t/auto-update" --install >/dev/null || fail "an install with /boot's automount unmounted failed"
[[ ! -s $t/calls && $(cut -d' ' -f3- "$t/au/skipped") == "the boot partition ($t/boot) isn't mounted" ]] ||
    fail "installed with only /boot's automount placeholder there: $(cat "$t/calls")"
# A soft reboot (the kernel keeps running): nothing installed, counted with its reason
lists
: >"$t/calls"
# (the boot's self-update's snapshot noted: not armed with it, no boot through GRUB follows; the note kept)
echo 42 >"$t/au/pre-update"
JOBS="  42 soft-reboot.target start waiting" "$t/auto-update" --install || fail "an install at a soft reboot failed"
[[ $(cat "$t/pac/sync/core.db") == old && ! -s $t/calls && $(cut -d' ' -f3- "$t/au/skipped") == "a soft reboot"* ]] ||
    fail "installed at a soft reboot, armed, or not counted: $(cat "$t/calls") $(cat "$t/au/skipped")"
[[ $(cat "$t/au/pre-update") == 42 ]] || fail "a soft reboot took the boot's self-update's note"
rm "$t/au/pre-update"
# Not a shutdown at all: the unit stopped by hand (systemctl disable --now, a restart: no shutdown's job queued) or a
# switch to rescue mode. Nothing installed under the running desktop or the rescue console, counted with its reason
for jobs in "" "  7 rescue.target start running"; do
    lists
    : >"$t/calls"
    JOBS=$jobs "$t/auto-update" --install || fail "a stop that isn't a shutdown failed ($jobs)"
    [[ $(cat "$t/pac/sync/core.db") == old && ! -s $t/calls && $(cut -d' ' -f3- "$t/au/skipped") == "not a shutdown"* ]] ||
        fail "installed when its unit stopped outside a shutdown (${jobs:-no job}), or not counted: $(cat "$t/calls") $(cat "$t/au/skipped")"
done
# A restart, halt or kexec is one; and with systemctl's list not to be had, it installs as it did
for jobs in "  9 reboot.target start waiting" "  9 halt.target start waiting" "  9 kexec.target start waiting" fail; do
    lists
    : >"$t/calls"
    if [[ $jobs == fail ]]; then JOBS_FAIL=1 "$t/auto-update" --install >/dev/null; else JOBS=$jobs "$t/auto-update" --install >/dev/null; fi ||
        fail "the install at a shutdown failed ($jobs)"
    grep -q "^pacman -Su" "$t/calls" || fail "nothing installed at a shutdown ($jobs): $(cat "$t/calls")"
done
# Nearly empty on battery (a laptop off its charger): nothing installed, counted with its reason; on its charger, or
# with more charge (a mouse's own battery, nearly empty, isn't the computer's), installed. (battery-low's folder: $t/ps)
battery() {  # <name> <capacity> <status> [<scope>]
    mkdir -p "$t/ps/$1"
    echo Battery >"$t/ps/$1/type"; echo "$2" >"$t/ps/$1/capacity"; echo "$3" >"$t/ps/$1/status"
    [[ -z ${4:-} ]] || echo "$4" >"$t/ps/$1/scope"
}
battery BAT0 9 Discharging
lists; : >"$t/calls"
"$t/auto-update" --install || fail "an install on a nearly empty battery failed"
[[ $(cat "$t/pac/sync/core.db") == old && ! -s $t/calls && $(cut -d' ' -f3- "$t/au/skipped") == "on battery, nearly empty (9 percent)"* ]] ||
    fail "installed on a nearly empty battery, or not counted: $(cat "$t/calls") $(cat "$t/au/skipped")"
for b in "BAT0 9 Charging" "BAT0 80 Discharging"; do
    rm -rf "$t/ps"
    # shellcheck disable=SC2086  # (its name, capacity and status: one word each)
    battery $b
    battery hidpp_battery_0 5 Discharging Device
    lists; : >"$t/calls"
    "$t/auto-update" --install >/dev/null || fail "an install with the battery $b failed"
    grep -q '^pacman -Su' "$t/calls" || fail "nothing installed with the battery $b (and a mouse's nearly empty): $(cat "$t/au/skipped")"
done
rm -rf "$t/ps"
# pacman's lists kept aside, whole and on disk (sync), before the first is replaced and the install marked; one that
# can't be kept (a full disk): nothing replaced, nothing installed, counted
# shellcheck disable=SC2016  # (expanded by the stand-ins)
printf '#!/bin/sh\necho "$* installing=$([ -e %s/au/installing ] && echo yes || echo no) list=$(cat %s/pac/sync/core.db) kept=$(cat %s/au/prev/core.db 2>/dev/null)" >%s/synced\n' \
    "$t" "$t" "$t" "$t" >"$t/bin/sync"
# shellcheck disable=SC2016
printf '#!/bin/sh\nfor a; do last=$a; done\n[ -z "$CP_FAIL_PREV" ] || [ "$last" != %s/au/prev/ ] || exit 1\nexec %s "$@"\n' \
    "$t" "$(command -v cp)" >"$t/bin/cp"
chmod +x "$t/bin/sync" "$t/bin/cp"
lists; : >"$t/calls"
"$t/auto-update" --install >/dev/null || fail "an install failed: $(tail -5 "$t/log")"
[[ $(cat "$t/synced" 2>/dev/null) == "-f $t/au/prev $t/pac/sync installing=no list=old kept=old" ]] ||
    fail "pacman's lists not kept aside and on disk before they're replaced and the install marked: $(cat "$t/synced" 2>/dev/null)"
lists; : >"$t/calls"
CP_FAIL_PREV=1 "$t/auto-update" --install || fail "an install whose lists couldn't be kept aside failed"
[[ $(cat "$t/pac/sync/core.db") == old && ! -e $t/au/installing && ! -s $t/calls &&
    $(cut -d' ' -f3- "$t/au/skipped") == "pacman's package lists couldn't be kept aside"* ]] ||
    fail "pacman's lists replaced (or installed) with no copy kept aside: $(cat "$t/calls") $(cat "$t/au/skipped")"
rm "$t/bin/sync" "$t/bin/cp"
# A real install after them: the count gone, how it went written down
lists
QU='' QU_RC=1 "$t/auto-update" --install || fail "nothing to install failed"
[[ $(res) == "ok "* && ! -e $t/au/skipped && ! -e $t/au/held ]] || fail "a real install didn't replace the skipped ones: $(res)"
# pacman's lists synced since by the Updates app (the mirror's time, newer; not the copy this put there): left as they are
lists
echo updates-app >"$t/pac/sync/core.db"
QU='' QU_RC=1 "$t/auto-update" --install || fail "nothing to install failed"
[[ $(cat "$t/pac/sync/core.db") == updates-app ]] || fail "the Updates app's newer lists replaced by the boot's older ones"
# ...and the download marks itself finished only when it is; finished, how many install at shutdown (the power menu's
# "an update installs" on Restart and Shut down), gone once they're installed, and with the next boot's download
QU=$'foo 1-1 -> 2-1\nbar 1-1 -> 2-1' "$t/auto-update" || fail "the boot's download failed: $(cat "$t/log")"
[[ -e $t/au/db/complete && $(cat "$t/au/ready" 2>/dev/null) == 2 ]] || fail "what installs at shutdown not counted for the power menu: $(cat "$t/au/ready" 2>/dev/null)"
QU='' QU_RC=1 "$t/auto-update" --install >/dev/null || fail "nothing to install failed"
[[ ! -e $t/au/ready ]] || fail "the power menu's count left after the install"
echo 2 >"$t/au/ready"
SYUW_RC=1 "$t/auto-update" || true
[[ ! -e $t/au/db/complete ]] || fail "a failed download marked as finished"
[[ ! -e $t/au/ready ]] || fail "the power menu's count left from an earlier download"
# The keyrings first: downloaded alone before the rest (one pacman.conf holds back left out), so a package signed by a
# key the keyring here hasn't got (or has expired) failing the rest's download leaves them; installed first at shutdown,
# on their own when the rest didn't download (the lists put back after), said with the boot's error from pacman
sig="error: failed to commit transaction (invalid or corrupted package (PGP signature))"
: >"$t/calls"
QU=$'archlinux-keyring 20261001-1 -> 20261115-1
cachyos-keyring 1-1 -> 2-1 [ignored]
foo 1-1 -> 2-1' SUW_ERR=$sig     "$t/auto-update" || fail "the boot with the download failing on a key failed"
[[ $(grep -E '^(keyrings-)?download -S' "$t/calls" | cut -d' ' -f1 | paste -sd' ') == "keyrings-download download download" ]] &&
    grep -q "^download -Suw .*--config $t/au/rotated.conf " "$t/calls" &&
    grep -qE '^keyrings-download -Sw .* -- archlinux-keyring$' "$t/calls" ||
    fail "the keyrings not downloaded alone before the rest (nor only the one not held back): $(cat "$t/calls")"
[[ $(cat "$t/au/db/keyrings" 2>/dev/null) == archlinux-keyring && ! -e $t/au/db/complete &&
    $(cat "$t/au/download-failed" 2>/dev/null) == "$sig" ]] ||
    fail "the keyrings downloaded, or the download's error, not written down: $(cat "$t/au/db/keyrings" "$t/au/download-failed" 2>&1)"
grep -qF "$sig" "$t/log" || fail "the download's error not in the log"
lists; rm "$t/au/db/complete"; rm -f "$t/au/skipped"; : >"$t/calls"
"$t/auto-update" --install || fail "the install of the keyrings alone failed: $(tail -5 "$t/log")"
[[ $(cat "$t/calls") == "pacman -S --needed --noconfirm --config $t/au/prev/gated.conf -- archlinux-keyring (SNAP_PAC_SKIP=y)" &&
    $(cat "$t/pac/sync/core.db") == old && ! -e $t/au/installing ]] ||
    fail "the keyrings not installed alone (the lists put back) with the rest not downloaded: $(cat "$t/calls")"
[[ $(cut -d' ' -f3- "$t/au/skipped") == "the boot's download didn't finish ($sig): the keyrings installed first, archlinux-keyring" ]] ||
    fail "the unfinished download not said with pacman's error and the keyrings: $(cat "$t/au/skipped")"
# (with the rest downloaded: the keyrings first, then the rest)
lists; : >"$t/calls"
"$t/auto-update" --install >/dev/null || fail "the install with the keyrings first failed"
[[ $(grep '^pacman' "$t/calls" | cut -d' ' -f1-2 | paste -sd' ') == "pacman -S pacman -Su" && $(res) == "ok "* ]] ||
    fail "the keyrings not installed before the rest: $(cat "$t/calls")"
# A download that failed with no keyrings to take: nothing installed, said with pacman's error
SY_ERR="error: failed to synchronize all databases" "$t/auto-update" || fail "the boot whose lists failed failed"
[[ ! -e $t/au/db/keyrings && $(cat "$t/au/download-failed" 2>/dev/null) == "error: failed to synchronize all databases" ]] ||
    fail "the failed sync's error not written down, or the last keyrings kept"
lists; rm "$t/au/db/complete"; : >"$t/calls"
"$t/auto-update" --install || fail "the install after a failed sync failed"
[[ ! -s $t/calls && $(cut -d' ' -f3- "$t/au/skipped") == "the boot's download didn't finish (error: failed to synchronize all databases)" ]] ||
    fail "installed after a failed sync, or not said with its error: $(cat "$t/calls") $(cat "$t/au/skipped")"
# The lists' sync failing (a mirror mid-sync, a bad signature): once more with each mirror list's next mirror first
: >"$t/syncs"
SY_ERR_FIRST="error: core: signature from \"x\" is invalid" "$t/auto-update" >/dev/null || fail "the boot whose first sync failed failed"
[[ -e $t/au/db/complete && $(grep -c '^sync ' "$t/syncs") == 2 ]] && grep -q "^sync -Sy .*--config $t/au/rotated.conf " "$t/syncs" ||
    fail "a failed sync not tried again with the next mirrors first: $(cat "$t/syncs")"
# (that copy of this machine's pacman.conf: its mirror lists, as Arch's and CachyOS's have them, the rotated ones)
! grep -q '^Include *= */etc/pacman.d/.*mirrorlist' /etc/pacman.conf || grep -q "^Include *= *$t/au/.*mirrorlist.rotated$" "$t/au/rotated.conf" ||
    fail "the sync tried again with the same mirrors: $(grep Include "$t/au/rotated.conf")"
# (rotated, auto-update's own: each mirror list the copy includes with its first mirror last, the rest as it was)
eval "$(sed -n '/^rotated() {$/,/^}$/p' "$au/auto-update")"
printf '%s\n' 'Server = a' 'Server = b' '# c' 'Server = c' >"$t/my-mirrorlist"
printf '%s\n' '[options]' "Include = $t/agros-gate.conf" '[core]' "Include = $t/my-mirrorlist" >"$t/rc"
(au=$t/au; rotated "$t/rc" "$t/rc.out")
grep -qx "Include = $t/au/my-mirrorlist.rotated" "$t/rc.out" && grep -qx "Include = $t/agros-gate.conf" "$t/rc.out" &&
    [[ $(grep '^Server' "$t/au/my-mirrorlist.rotated" | paste -sd,) == "Server = b,Server = c,Server = a" ]] ||
    fail "the mirror lists not rotated: $(cat "$t/rc.out" "$t/au/my-mirrorlist.rotated" 2>&1)"
# Still failing for one repo's list only, a list from before there: the others' updates go on, said; none from before:
# nothing downloaded, as for an error naming no repo (above)
echo old >"$t/au/db/sync/agros.db"
SY_ERR="error: failed retrieving file 'agros.db' from agros.invalid : The requested URL returned error: 503
error: failed to synchronize all databases (unexpected error)" "$t/auto-update" || fail "the boot with [agros] unreachable failed"
[[ -e $t/au/db/complete ]] && grep -q "^!! the lists of agros couldn't be synced: the others' updates go on" "$t/log" ||
    fail "one repo's list failing stopped the whole download: $(tail -5 "$t/log")"
rm "$t/au/db/sync/agros.db"
SY_ERR="error: failed retrieving file 'agros.db' from agros.invalid : The requested URL returned error: 503
error: failed to synchronize all databases (unexpected error)" "$t/auto-update" || fail "the boot with [agros] unreachable, no list, failed"
[[ ! -e $t/au/db/complete ]] || fail "downloaded with a repo that has never had a list"
# ...and a download that finished: its error and keyrings gone
"$t/auto-update" || fail "the boot's download failed"
[[ -e $t/au/db/complete && ! -e $t/au/download-failed && ! -e $t/au/db/keyrings ]] || fail "a finished download kept the last one's error or keyrings"
# Through the upstream gate (update-gate, the real one): a new Hyprland not yet checked by AgrOS's CI held (its pacman.conf
# kept with the gate's Include, used for the download and the shutdown's install), said; once approved, let through
printf '%s\n' '[options]' "Include = $t/agros-gate.conf" '' '[agros]' 'Server = https://agros.invalid/x86_64' >"$t/base.conf"
# (curl: the approved list, $APPROVED, when set, else as unreachable; anything else as before, online)
# shellcheck disable=SC2016  # (expanded by the stand-in)
printf '#!/bin/sh\ncase " $* " in *agros-approved*) ;; *) exit 0 ;; esac\n[ -n "$APPROVED" ] || exit 7\nwhile [ "$1" != -o ]; do shift; done\nprintf "%%s\\n" "$APPROVED" >"$2"\n' >"$t/bin/curl"
echo 'IgnorePkg = hyprland' >"$t/agros-gate.conf"
sed "s|update-gate /etc/pacman.conf|update-gate $t/base.conf|" "$t/auto-update" >"$t/auto-update-gate"; chmod +x "$t/auto-update-gate"
grep -q "update-gate $t/base.conf" "$t/auto-update-gate" || fail "test setup: the gate's base pacman.conf not set"
export AGROS_GATE=$t/agros-gate.conf AGROS_GATE_CACHE=$t/approved
: >"$t/calls"; : >"$t/log"
out=$(Q_HAVE=0.57.2-1 SI_NEW=0.58.0-1 "$t/auto-update-gate" 2>&1) || fail "the boot with Hyprland held failed: $out"
out=$(cat "$t/log")
{ [[ $out == *"waits for AgrOS's check: hyprland 0.57.2-1 -> 0.58.0-1"* ]] && grep -qF "Include = $t/agros-gate.conf" "$t/au/pacman.conf" &&
    grep -qF "download -Suw --noconfirm --config $t/au/pacman.conf --dbpath" "$t/calls" && [[ -e $t/au/db/complete ]]; } ||
    fail "a Hyprland not checked yet not held at the download, or not said: $out / $(cat "$t/calls")"
# (the shutdown decides again, on the lists it installs from: its pending list and its install through that pacman.conf)
lists
QU="foo 1-1 -> 2-1" Q_HAVE=0.57.2-1 SI_NEW=0.58.0-1 "$t/auto-update-gate" --install >/dev/null || fail "the install after a held download failed"
grep -qF -- "--config $t/au/prev/gated.conf" <<<"$(grep '^pacman -Su' "$t/calls")" &&
    [[ $(sed -n '/--install =====/,$p' "$t/log") == *"waits for AgrOS's check: hyprland 0.57.2-1 -> 0.58.0-1"* ]] ||
    fail "the shutdown's install not through the gate: $(cat "$t/calls") / $(tail -5 "$t/log")"
# (approved meanwhile, after the boot's download held it: still held at shutdown, from the list kept then (offline), not
# the whole set downloaded at shutdown)
lists; : >"$t/log"
APPROVED='hyprland 0.58.0' QU="foo 1-1 -> 2-1" Q_HAVE=0.57.2-1 SI_NEW=0.58.0-1 "$t/auto-update-gate" --install >/dev/null || fail "the install, approved since the boot, failed"
[[ $(cat "$t/log") == *"waits for AgrOS's check: hyprland 0.57.2-1 -> 0.58.0-1"* ]] ||
    fail "a Hyprland approved after the boot's download let through at shutdown: $(tail -5 "$t/log")"
echo 'hyprland 0.58.0' >"$t/approved"
: >"$t/log"
out=$(Q_HAVE=0.57.2-1 SI_NEW=0.58.0-2 "$t/auto-update-gate" 2>&1) || fail "the boot with Hyprland approved failed: $out"
out=$(cat "$t/log")
[[ $out != *"waits for"* ]] && ! grep -q "agros-gate" "$t/au/pacman.conf" || fail "an approved Hyprland held: $out / $(cat "$t/au/pacman.conf")"
# ...and a newer one, not checked yet, in lists synced since (the Updates app): held at shutdown, not let through by the
# boot's decision
lists
QU="foo 1-1 -> 2-1" Q_HAVE=0.57.2-1 SI_NEW=0.58.1-1 "$t/auto-update-gate" --install >/dev/null || fail "the install with a newer Hyprland failed"
[[ $(sed -n '/--install =====/,$p' "$t/log" | tail -4) == *"waits for AgrOS's check: hyprland 0.57.2-1 -> 0.58.1-1"* ]] ||
    fail "a Hyprland newer than the boot's approved one let through at shutdown: $(tail -5 "$t/log")"
# ...held, with a library's update breaking it (its new soname): that library held with it, the download done
rm -f "$t/approved"
out=$(Q_HAVE=0.57.2-1 SI_NEW=0.58.0-1 SUW_BREAKS=1 "$t/auto-update-gate" 2>&1) || fail "the boot with a held library failed: $out"
out=$(cat "$t/log")
[[ $out == *"libfoo (held with hyprland: its update would break it)"* && -e $t/au/db/complete ]] && grep -qx 'IgnorePkg = libfoo' "$t/au/pacman.conf" ||
    fail "a library breaking the held Hyprland not held too: $out / $(cat "$t/au/pacman.conf")"
export AGROS_GATE=$t/no-gate  # (the rest: no gate, as lib.sh leaves it)
next_day; : >"$t/calls"
"$t/auto-update" || fail "the boot's download failed"
[[ -e $t/au/db/complete ]] || fail "a finished download not marked"
# (marked downloading while it runs, for Updates' update-apps to wait on: from the start of the run, gone once it's
# done, not through the Flatpaks and the rest)
grep -qx "download marked" "$t/calls" && [[ ! -e $t/au/downloading ]] || fail "the download not marked while it ran, or the mark left: $(cat "$t/calls")"
grep -q '^touch "\$au/downloading"$' <<<"$(sed -n '/^# The last shutdown.s install cut off before it finished/,$p' "$t/auto-update" | head -1; grep -B4 '^# The last shutdown.s install cut off before it finished' "$t/auto-update")" ||
    fail "the mark not made first thing at boot"
grep -q '^PAM' "$t/calls" && fail "a user's part run through PAM: $(grep '^PAM' "$t/calls")"
# (fd 3, its notes, handed on by name: agros-each-user gives a user's command no other descriptor of root's)
grep -q '^as --fd 3 env XDG_RUNTIME_DIR=.*/update-kinds --boot ' "$t/calls" || fail "the users' kinds not run as them (agros-each-user --as --fd 3): $(cat "$t/calls")"
# The apps' part (firmware's check, Flatpaks, each user's kinds) at most once in 20 h: that boot's mark, a boot soon
# after skips it (its download still done), one 20 h after runs it again
[[ -e $t/au/apps-done ]] || fail "the apps' part done, its mark not made"
: >"$t/calls"; : >"$t/log"; rm -f "$t/au/db/complete"
"$t/auto-update" || fail "the boot soon after failed"
[[ -e $t/au/db/complete ]] && ! grep -q 'update-kinds' "$t/calls" && grep -q 'apps updated 0 h ago' "$t/log" ||
    fail "a boot soon after not skipping the apps (or not downloading): $(cat "$t/calls")"
touch -d '19 hours ago' "$t/au/apps-done"; : >"$t/calls"
"$t/auto-update" || fail "the boot 19 h after failed"
! grep -q 'update-kinds' "$t/calls" || fail "the apps updated again 19 h after"
next_day; : >"$t/calls"
"$t/auto-update" || fail "the boot a day after failed"
grep -q 'update-kinds --boot' "$t/calls" && (($(date +%s) - $(stat -c %Y "$t/au/apps-done") < 60)) ||
    fail "the apps not updated a day after, or the mark not renewed: $(cat "$t/calls")"
# ...a part that failed (a user's kinds, the firmware's check): no mark, the next boot does it again
for fail_at in kinds fw; do
    next_day; mark=$(stat -c %Y "$t/au/apps-done")
    if [[ $fail_at == kinds ]]; then
        sed 's|^\( *\*update-kinds\*)\).*|\1 exit 1 ;;|' "$t/bin/agros-each-user" >"$t/each-fail"
        cp "$t/bin/agros-each-user" "$t/each-ok"; cp "$t/each-fail" "$t/bin/agros-each-user"
        "$t/auto-update" || fail "the boot whose kinds failed failed"
        cp "$t/each-ok" "$t/bin/agros-each-user"
    else
        cp "$t/bin/fwupdmgr" "$t/fw-ok"; printf '#!/bin/sh\nexit 1\n' >"$t/bin/fwupdmgr"
        "$t/auto-update" || fail "the boot whose firmware check failed failed"
        cp "$t/fw-ok" "$t/bin/fwupdmgr"
    fi
    [[ $(stat -c %Y "$t/au/apps-done") == "$mark" ]] || fail "the apps' mark renewed though $fail_at failed"
    : >"$t/calls"
    "$t/auto-update" || fail "the boot after $fail_at failed failed"
    grep -q 'update-kinds --boot' "$t/calls" || fail "the apps not done again at the boot after $fail_at failed"
done
grep -q 'exit 1 ;;' "$t/each-fail" || fail "test setup: the failing kinds"
# A mark from the future (the clock set back): not trusted
touch -d '+5 hours' "$t/au/apps-done"; : >"$t/calls"
"$t/auto-update" || fail "the boot with a mark from the future failed"
grep -q 'update-kinds --boot' "$t/calls" || fail "the apps skipped on a mark from the future"
# A new Proton (update-kinds' notice, on fd 3): said on that user's desktop once they're logged in, by its own unit
next_day; : >"$t/calls"
KINDS_NOTE=$'steam\tNew Proton: GE-Proton11-12\tRestart Steam' "$t/auto-update" || fail "the boot with a Proton notice failed"
grep -qx "notify-later --user $(id -un) -a Steam -i steam New Proton: GE-Proton11-12 Restart Steam" "$t/calls" ||
    fail "the Proton notice not handed to agros-each-user --notify: $(cat "$t/calls")"
# Each user's commands not reading the list of users (their stdin elsewhere): two users, both run
next_day; : >"$t/calls"; : >"$t/log"
TWO_USERS=1 FETCHED=1 KINDS_NOTE=$'steam\tNew Proton: GE-Proton11-12\tRestart Steam' "$t/auto-update" </dev/null || fail "the boot with two users failed"
[[ $(grep -c "^-- $(id -un)$" "$t/log") == 2 && $(grep -c 'update-kinds --boot' "$t/calls") == 2 ]] && ! grep -q '^stdin' "$t/calls" ||
    fail "a user's command read the list of users: $(grep '^stdin' "$t/calls") $(grep -c "^-- " "$t/log")"
# Flatpaks from a file: reinstalled as the user under root's hold; not with too little of the run's 4 h left
next_day; : >"$t/calls"
FETCHED=1 "$t/auto-update" || fail "the boot with Flatpaks from a file failed"
grep -q '^as .*flatpak-bundle-update --install-fetched' "$t/calls" || fail "the Flatpaks from a file not reinstalled: $(cat "$t/calls")"
sed 's/((SECONDS > 4 \* 3600 - 35 \* 60))/((1))/' "$t/auto-update" >"$t/auto-update-late"; chmod +x "$t/auto-update-late"
grep -q '((1))' "$t/auto-update-late" || fail "test setup: the time left not made short"
next_day; : >"$t/calls"; : >"$t/log"; mark=$(stat -c %Y "$t/au/apps-done")
FETCHED=1 "$t/auto-update-late" || true
! grep -q -- '--install-fetched' "$t/calls" && grep -q "too little of the run's time left" "$t/log" ||
    fail "the Flatpaks from a file reinstalled with too little time left: $(cat "$t/calls")"
# (and the apps' mark not renewed: the next boot does it)
[[ $(stat -c %Y "$t/au/apps-done") == "$mark" ]] || fail "the apps' mark renewed with the Flatpaks from a file left"
# Root's own pass (the system-wide Flatpaks): its helper run as root itself (not through --as), the reinstall under the
# hold as the users' is (the helper and the hold noted, in a copy of the script)
# shellcheck disable=SC2016  # (expanded by the stand-ins)
printf '#!/bin/sh\necho "fbu $*" >>%s/calls\n[ "$1" != --fetch ] || [ -z "${FETCHED:-}" ] || echo app >"$2/fetched"\n[ "$1" != --no-origin-urls ] || [ -z "${NO_EMPTY:-}" ]\n' "$t" >"$t/bin/fbu"
# shellcheck disable=SC2016
printf '#!/bin/sh\necho held >>%s/calls\nwhile [ "${1#--}" != "$1" ]; do shift; done\nexec "$@"\n' "$t" >"$t/bin/hold-noted"
chmod +x "$t/bin/fbu" "$t/bin/hold-noted"
sed -e "s|$here/.local/bin/flatpak-bundle-update|$t/bin/fbu|g" -e "s|systemd-inhibit --what=sleep:shutdown|$t/bin/hold-noted --what=sleep:shutdown|" \
    "$t/auto-update" >"$t/auto-update-root"
chmod +x "$t/auto-update-root"
next_day; : >"$t/calls"
# (and root's flatpak update after its apps from a file had their -origin remotes' URLs emptied, flatpak noted)
cp "$t/bin/flatpak" "$t/flatpak-quiet"
# shellcheck disable=SC2016
printf '#!/bin/sh\n[ "$1" != update ] || echo "flatpak $*" >>%s/calls\n' "$t" >"$t/bin/flatpak"
FETCHED=1 "$t/auto-update-root" || fail "the boot with system-wide Flatpaks from a file failed"
root=$(grep -E '^(fbu|held|flatpak)' "$t/calls" | sed -n '1,5{s| /[^ ]*$||;p}')
[[ $root == $'fbu --no-origin-urls system user\nflatpak update -y --noninteractive\nfbu --fetch\nheld\nfbu --install-fetched' ]] ||
    fail "the system-wide Flatpaks not updated after their -origin URLs were emptied, then fetched and reinstalled by root under the hold: $(cat "$t/calls")"
# ...an -origin remote's URL that couldn't be emptied: no flatpak update, said
next_day; : >"$t/calls"; : >"$t/log"
NO_EMPTY=1 "$t/auto-update-root" || fail "the boot with an -origin remote's URL left failed"
! grep -q '^flatpak update' "$t/calls" && grep -q 'Flatpaks not updated: an app installed from a file kept the URL' "$t/log" ||
    fail "Flatpaks updated with an -origin remote's URL left: $(cat "$t/calls")"
mv -f "$t/flatpak-quiet" "$t/bin/flatpak"

# An install cut off at shutdown (pacman killed mid-way): the next boot puts pacman's lists back, and its lock
lists
PACMAN_HANG=1 "$t/auto-update" --install &
pid=$!
for _ in {1..100}; do [[ -s $t/hung ]] && break; sleep 0.1; done
[[ -s $t/hung ]] || fail "the test's hanging install didn't start"
kill -9 "$pid" "$(cat "$t/hung")" 2>/dev/null; wait "$pid" 2>/dev/null || true
: >"$t/pac/db.lck"
[[ $(cat "$t/pac/sync/core.db") == new && -e $t/au/installing ]] || fail "test setup: the cut-off install's state"
[[ $(res) == "failed "*"cut off"* ]] || fail "a cut-off install not written down as failed: $(res)"
grep -q "^installing foo" "$t/log" || fail "a cut-off install's output not in the log"
"$t/auto-update" || fail "the boot after a cut-off install failed"
[[ $(cat "$t/pac/sync/core.db") == old && ! -e $t/au/installing && ! -e $t/pac/db.lck ]] ||
    fail "a cut-off install's lists or lock not put back at the next boot"
# Cut off again, and at the next boot something holds pacman's lock: put off (its lists and lock left), then done by
# the next install before anything else (its lock no longer in the way), which goes on to install
lists
PACMAN_HANG=1 "$t/auto-update" --install &
pid=$!
rm -f "$t/hung"; for _ in {1..100}; do [[ -s $t/hung ]] && break; sleep 0.1; done
kill -9 "$pid" "$(cat "$t/hung")" 2>/dev/null; wait "$pid" 2>/dev/null || true
: >"$t/pac/db.lck"
HOLDER_RUNS=1 "$t/auto-update" || fail "the boot with the recovery put off failed"
[[ $(cat "$t/pac/sync/core.db") == new && -e $t/au/installing && -e $t/pac/db.lck ]] ||
    fail "the recovery not put off while something held pacman's lock"
grep -q "recovered later" "$t/log" || fail "the put-off recovery not said"
: >"$t/calls"; : >"$t/log"
"$t/auto-update" --install || fail "the install after a put-off recovery failed: $(cat "$t/log")"
{ grep -q "the last install was cut off" "$t/log" && grep -q "removing the lock it left" "$t/log"; } ||
    fail "the install didn't recover the cut-off one first: $(cat "$t/log")"
[[ $(res) == "ok "* && $(cat "$t/pac/sync/core.db") == new && ! -e $t/au/installing && ! -e $t/pac/db.lck ]] ||
    fail "the install after the recovery didn't go through: $(res)"
grep -q "^pacman -Su" "$t/calls" || fail "nothing installed after the recovery"
# A lock an Updates run's pacman left (killed at shutdown; not one of this install's), nothing having it open: stale,
# taken out and said, and the install goes on. One something still has open: left, nothing installed
lists
: >"$t/pac/db.lck"; : >"$t/calls"; : >"$t/log"
"$t/auto-update" --install || fail "the install with a stale lock failed"
{ [[ ! -e $t/pac/db.lck ]] && grep -q "removing a stale lock" "$t/log" && grep -q "^pacman -Su" "$t/calls"; } ||
    fail "a stale pacman lock not taken out before the install: $(cat "$t/log")"
lists
: >"$t/pac/db.lck"; : >"$t/calls"
sleep 300 3<"$t/pac/db.lck" 2>/dev/null & opener=$!
disown "$opener"
: >"$t/log"; "$t/auto-update" --install || fail "the install with pacman's lock open failed"; out=$(cat "$t/log")
kill $opener
[[ -e $t/pac/db.lck && ! -s $t/calls && $out == *"something has pacman's lock open"* ]] ||
    fail "pacman's lock taken out (or installed) while something had it open: $out / $(cat "$t/calls")"
rm -f "$t/pac/db.lck"
# ...and at boot: a stale one taken out then, not left all session (every install, Updates' too, failing on it); one
# something has open, or with a pacman on pacman's lists running, left
: >"$t/pac/db.lck"; : >"$t/log"
"$t/auto-update" || fail "the boot with a stale pacman lock failed"
[[ ! -e $t/pac/db.lck ]] && grep -q "removing a stale lock" "$t/log" || fail "a stale pacman lock left at boot: $(cat "$t/log")"
: >"$t/pac/db.lck"; : >"$t/log"
sleep 300 3<"$t/pac/db.lck" 2>/dev/null & opener=$!
disown "$opener"
"$t/auto-update" || fail "the boot with pacman's lock open failed"
kill $opener
[[ -e $t/pac/db.lck ]] && ! grep -q "stale lock" "$t/log" || fail "pacman's lock taken out at boot while something had it open"
: >"$t/log"
HOLDER_RUNS=1 "$t/auto-update" || fail "the boot with pacman running failed"
[[ -e $t/pac/db.lck ]] && ! grep -q "stale lock" "$t/log" || fail "pacman's lock taken out at boot while a pacman ran"
rm -f "$t/pac/db.lck"

# The boot's AUR builds (auto-update-aur's, in $t/au/aur): installed in the same pacman transaction as the repo's, from
# their own repo (agros-aur, its list put in pacman's for the install alone), each rebuilt for the new Qt
aurdir=$t/au/aur
built() {
    rm -rf "$aurdir"; mkdir -p "$aurdir/repo"
    echo db >"$aurdir/repo/agros-aur.db"
    echo "quickshell-git 0.3-1" >"$aurdir/built"; echo quickshell-git >"$aurdir/rebuild"
    echo "qt6-base 6.10.0-1 " >"$aurdir/runtime-target"; touch "$aurdir/planned"
}
newqt=$'qt6-base 6.9.0-1 -> 6.10.0-1\nfoo 1-1 -> 2-1'
lists; built; : >"$t/calls"
QU=$newqt Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null || fail "the install with the AUR's rebuilds failed: $(tail -5 "$t/log")"
grep -q "^pacman -Su --config $t/au/prev/pacman.conf agros-aur/quickshell-git" "$t/calls" ||
    fail "the AUR's rebuild not in the repo's transaction: $(cat "$t/calls")"
[[ $(res) == "ok "* && ! -e $t/pac/sync/agros-aur.db ]] || fail "the AUR repo's list left in pacman's, or not ok: $(res)"
[[ $(cat "$t/au/qt-built") == "qt6-base 0.3 qt6-declarative 0.3 " ]] || fail "the Qt the shells were rebuilt for not written down: $(cat "$t/au/qt-built" 2>/dev/null)"
# (an AUR build no newer than what's installed, and no new Qt: not reinstalled)
lists; built; : >"$t/calls"
Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null || fail "the install beside an AUR build already installed failed"
grep -q 'agros-aur/' "$t/calls" && fail "an AUR build reinstalled with nothing new: $(cat "$t/calls")"
# A new Qt and a failed rebuild for it: the whole update waits (said, the lists back)
lists; built; rm "$aurdir/built"; echo "quickshell-git: its build failed" >"$aurdir/failed"; : >"$t/calls"
QU=$newqt Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null || fail "the held install failed"
[[ $(res) == "held "*"build failed"* && ! -s $t/calls && $(cat "$t/pac/sync/core.db") == old ]] ||
    fail "a new Qt installed without the shells rebuilt: $(res) $(cat "$t/calls")"
# ...or rebuilt older than what's installed (pacman would leave it, and the new Qt go in alone): waits too
lists; built; : >"$t/calls"
QU=$newqt Q_HAVE=0.4-1 "$t/auto-update" --install >/dev/null || fail "the held install failed"
[[ $(res) == "held "*"came out older than what's installed: quickshell-git" && ! -s $t/calls ]] ||
    fail "a new Qt installed with its rebuild older than what's installed: $(res) $(cat "$t/calls")"
# ...or rebuilt for another Qt than these lists bring: waits too
lists; built; echo "qt6-base 6.11.0-1 " >"$aurdir/runtime-target"; : >"$t/calls"
QU=$newqt Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null
[[ $(res) == "held "* && ! -s $t/calls ]] || fail "installed with the shells rebuilt for another Qt: $(res)"
# A new Qt with nothing built on it to rebuild: installed (and nothing built: no complaint of a missing list)
lists; built; : >"$aurdir/rebuild"; rm "$aurdir/built"; : >"$t/calls"; : >"$t/log"
QU=$newqt Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null
[[ $(res) == "ok "* ]] && grep -q '^pacman -Su' "$t/calls" || fail "a new Qt held back with nothing to rebuild: $(res)"
grep -q 'No such file' "$t/log" && fail "the install complains of a list the builds didn't write: $(grep 'No such file' "$t/log")"
# A new Qt, its rebuild built, an unrelated AUR app's build failed: installed with the rebuild, not held for the other
lists; built; echo "equibop: its build failed" >"$aurdir/failed"; : >"$t/calls"
QU=$newqt Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null
[[ $(res) == "ok "* ]] && grep -q '^pacman -Su .* agros-aur/quickshell-git' "$t/calls" ||
    fail "a new Qt held back for an unrelated AUR app's failed build: $(res) $(cat "$t/calls")"
# Quickshell's own check failing for the Qt already here (no new Qt: update-kinds --qt-mismatch): the boot's rebuild
# for it installed with the rest; one that failed holds nothing back (the shell runs on that Qt already)
printf '#!/bin/sh\nexit 1\n' >"$t/bin/quickshell"; chmod +x "$t/bin/quickshell"
lists; built; echo "qt6-base 0.3-1 qt6-declarative 0.3-1 " >"$aurdir/runtime-target"; : >"$t/calls"
Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null || fail "the install with a rebuild for the Qt here failed: $(tail -5 "$t/log")"
[[ $(res) == "ok "* ]] && grep -q '^pacman -Su .* agros-aur/quickshell-git' "$t/calls" ||
    fail "Quickshell's rebuild for the Qt here not installed: $(res) $(cat "$t/calls")"
lists; built; rm "$aurdir/built"; echo "quickshell-git: its build failed" >"$aurdir/failed"; : >"$t/calls"
Q_HAVE=0.3-1 "$t/auto-update" --install >/dev/null || fail "the install with a failed rebuild for the Qt here failed"
[[ $(res) == "ok "* ]] && grep -q '^pacman -Su' "$t/calls" ||
    fail "the update held back for a failed rebuild for the Qt already here: $(res) $(cat "$t/calls")"
printf '#!/bin/sh
exit 0
' >"$t/bin/quickshell"
# AUR apps pacman can't install (a file conflict): the rest installed without them, said; not when a new runtime needs
# them (failed, the lists back)
lists; built; : >"$aurdir/rebuild"; : >"$t/calls"
Q_HAVE=0.2-1 PACMAN_AUR_RC=1 "$t/auto-update" --install >/dev/null || fail "the install without the AUR apps failed: $(tail -5 "$t/log")"
[[ $(res) == "ok "* && $(grep -c '^pacman -Su' "$t/calls") == 2 ]] && grep -q "^pacman -Su --config $t/au/prev/pacman.conf --ignore quickshell-git (" "$t/calls" ||
    fail "the repo's part not installed without the AUR apps pacman refused: $(res) $(cat "$t/calls")"
[[ $(sed -n 2p "$t/au/aur-install-failed") == "quickshell-git 0.3-1" && $(head -1 "$t/au/aur-install-failed") == *"conflicting files"* ]] ||
    fail "the AUR apps left out not written down: $(cat "$t/au/aur-install-failed" 2>/dev/null)"
out=$(HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac Q_HAVE=0.2-1 "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"couldn't install AUR apps at shutdown (quickshell-git"*"conflicting files"* ]] || fail "agros-check didn't say the AUR apps left out: $out"
lists; built; : >"$t/calls"
QU=$newqt Q_HAVE=0.3-1 PACMAN_AUR_RC=1 "$t/auto-update" --install >/dev/null && fail "a new Qt installed without its rebuild"
[[ $(res) == "failed "* && $(grep -c '^pacman -Su' "$t/calls") == 1 && $(cat "$t/pac/sync/core.db") == old ]] ||
    fail "a new Qt's rebuild refused, and the rest tried without it: $(res) $(cat "$t/calls")"
# A conflict pacman won't settle by itself (--noconfirm answers its "Remove bar?" no): what conflicts held back alone,
# the rest installed, said in the log and by agros-check with the command a person runs; never removed here. Still
# refused without it: the whole update waits as before (failed, the lists back), said so, and agros-check doesn't send
# the person to Updates, which can't settle it either
lists; : >"$t/calls"
CONFLICT=foo "$t/auto-update" --install >/dev/null || fail "the install beside a conflict failed: $(tail -5 "$t/log")"
[[ $(res) == "ok "* && $(grep -c '^pacman -Su' "$t/calls") == 2 ]] && grep -q "^waits: foo conflicts with bar (needs a person: sudo pacman -Syu" "$t/log" ||
    fail "the rest not installed without what conflicts, or not said: $(res) $(cat "$t/calls")"
[[ $(sed -n 2p "$t/au/conflicts") == "foo 2-1" && $(head -1 "$t/au/conflicts") == *" foo conflicts with bar (needs a person: sudo pacman -Syu"* ]] ||
    fail "what waits for a conflict not written down: $(cat "$t/au/conflicts" 2>/dev/null)"
grep -q -- '--noconfirm.*-R\|-Rdd\|--overwrite' "$t/calls" && fail "a package removed or overwritten unattended: $(cat "$t/calls")"
out=$(Q_HAVE=1-1 HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"held back foo at shutdown, for a conflict ("*"foo conflicts with bar (needs a person: sudo pacman -Syu, which asks whether to remove bar)): the rest installed"* ]] ||
    fail "agros-check didn't say what waits for a conflict: $out"
# ...but where bar is in only as a dependency, pacman's "Remove bar?" answered yes (pacman-answer): the whole update
# installed, bar swapped out, nothing held
lists; : >"$t/calls"; rm -f "$t/au/conflicts"
DEPS="baz bar" CONFLICT=foo "$t/auto-update" --install >/dev/null || fail "the install swapping out a dependency failed: $(tail -5 "$t/log")"
[[ $(res) == "ok "* && $(grep -c '^pacman -Su' "$t/calls") == 1 && ! -e $t/au/conflicts ]] && grep -qx "removing bar" "$t/calls" ||
    fail "a dependency in conflict not swapped out: $(res) $(cat "$t/calls")"
# ...and where removing it breaks another package (pacman refuses): tried again removing nothing, what conflicts held
lists; : >"$t/calls"
DEPS=bar CONFLICT=foo CONFLICT_BREAKS=1 "$t/auto-update" --install >/dev/null || fail "the install after a refused removal failed: $(tail -5 "$t/log")"
[[ $(res) == "ok "* && $(grep -c '^pacman -Su' "$t/calls") == 3 && $(sed -n 2p "$t/au/conflicts") == "foo 2-1" ]] &&
    ! grep -qx "removing bar" "$t/calls" || fail "a refused removal not tried again removing nothing: $(res) $(cat "$t/calls")"
lists; : >"$t/calls"
CONFLICT=foo CONFLICT_ALWAYS=1 "$t/auto-update" --install >/dev/null && fail "an update still refused for a conflict reported success"
[[ $(res) == "failed "*"the whole update waits for a conflict: foo conflicts with bar"* && $(cat "$t/pac/sync/core.db") == old && ! -e $t/au/conflicts ]] ||
    fail "the whole update not held when holding what conflicts wasn't enough: $(res)"
grep -q "^!! holding back what conflicts leaves no update that installs: the whole update waits" "$t/log" || fail "the whole update waiting not said in the log"
out=$(HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"failed to install at shutdown"*"settle the conflict in a terminal (Updates can't): sudo pacman -Syu asks what to do"* && $out != *"or run Updates"* ]] ||
    fail "agros-check sent the person to Updates for a conflict: $out"
# (the AUR apps built not left out for a repo's conflict; a new runtime held for one: the whole update waits, its
# rebuilds go in with it or not at all)
lists; built; : >"$aurdir/rebuild"; : >"$t/calls"
Q_HAVE=0.2-1 CONFLICT=foo "$t/auto-update" --install >/dev/null || fail "the install beside a conflict, with AUR apps, failed"
[[ $(res) == "ok "* && $(grep -c '^pacman -Su .* agros-aur/quickshell-git' "$t/calls") == 2 && ! -e $t/au/aur-install-failed ]] ||
    fail "the AUR apps left out for a repo's conflict: $(res) $(cat "$t/calls")"
lists; built; : >"$t/calls"
QU=$newqt Q_HAVE=0.3-1 CONFLICT=qt6-base "$t/auto-update" --install >/dev/null && fail "a new Qt held for a conflict, its rebuild installed"
[[ $(res) == "failed "*"the whole update waits for a conflict: qt6-base conflicts with bar"* && $(grep -c '^pacman -Su' "$t/calls") == 1 ]] ||
    fail "a new Qt held for a conflict without the whole update waiting: $(res) $(cat "$t/calls")"
# (no conflict: nothing of it, as before)
lists; : >"$t/calls"
"$t/auto-update" --install >/dev/null && [[ $(grep -c '^pacman -Su' "$t/calls") == 1 && ! -e $t/au/conflicts ]] ||
    fail "an install with no conflict not as before: $(res) $(cat "$t/calls")"
# (an install of them that goes through: the note gone)
lists; built; : >"$aurdir/rebuild"
Q_HAVE=0.2-1 "$t/auto-update" --install >/dev/null
[[ ! -e $t/au/aur-install-failed ]] || fail "the AUR apps' install failure still noted once they're installed"
# An AUR update that failed, no new Qt: the rest (the repo's, the AUR apps built) without it
lists; built; echo "equibop: the build failed" >"$aurdir/failed"; echo "equibop 1.1-1" >"$aurdir/wanted"; : >"$t/calls"
Q_HAVE=0.2-1 "$t/auto-update" --install >/dev/null
[[ $(res) == "ok "* ]] && grep -q '^pacman -Su .* agros-aur/quickshell-git' "$t/calls" ||
    fail "the rest not installed beside a failed AUR build: $(res) $(cat "$t/calls")"
grep -q "AUR apps wait" "$t/log" || fail "the AUR apps waiting not said"
out=$(Q_HAVE=1.0-1 HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"couldn't build AUR apps (equibop: the build failed): still waiting: equibop;"* ]] || fail "agros-check didn't say the failed AUR build: $out"
rm -rf "$aurdir"

# Firmware: found at boot (fwupd), written down and said (in a unit of its own); installed at shutdown only once said,
# before the packages
FW='{"Devices":[{"DeviceId":"abc123","Name":"System Firmware","Version":"1.0","Releases":[{"Version":"1.2"}]}]}'
: >"$t/calls"
FW=$FW boot || fail "the boot with firmware waiting failed"
[[ $(cat "$t/au/firmware") == $'abc123\tSystem Firmware\t1.0\t1.2' ]] || fail "the firmware waiting not written down: $(cat "$t/au/firmware" 2>/dev/null)"
grep -q "^systemd-run .*--unit=agros-firmware-note $t/auto-update --firmware-note" "$t/calls" || fail "the firmware not said: $(cat "$t/calls")"
lists; : >"$t/calls"
"$t/auto-update" --install >/dev/null
grep -q fwupdtool "$t/calls" && fail "firmware installed before the users were told"
# (said on the users' desktops once someone's logged in: agros-each-user --notify-wait; nobody yet: not marked told)
NOBODY=1 "$t/auto-update" --firmware-note
[[ ! -e $t/au/firmware-told ]] || fail "the firmware marked told with nobody told"
"$t/auto-update" --firmware-note
# (to every desktop, an account that isn't an administrator too: Updates offers that one no Update all)
grep -qx "notify .*Firmware update ready System Firmware: installed when you shut down or restart (an administrator can install it now from Updates)" "$t/calls" ||
    fail "the firmware not said on the desktop, for every account: $(cat "$t/calls")"
cmp -s "$t/au/firmware" "$t/au/firmware-told" || fail "the firmware said not marked told"
: >"$t/calls"
"$t/auto-update" --install >/dev/null
[[ $(head -1 "$t/calls") == "fwupdtool update --assume-yes --no-reboot-check abc123" ]] && grep -q '^pacman -Su' "$t/calls" ||
    fail "the firmware said not installed first at shutdown: $(cat "$t/calls")"
# (never under a time limit of its own: one cut a flash off midway)
grep -E 'timeout [^|]*fwupdtool update' "$t/auto-update" && fail "the firmware's flash under a time limit of its own"
[[ ! -e $t/au/firmware && ! -e $t/au/firmware-told ]] || fail "installed firmware still waiting"
grep -q "a UEFI or BIOS update applies at the next boot" "$t/log" || fail "a staged UEFI update not said"
# Skipped (fwupd's own checks: it needs AC power), though fwupdtool exits 0: the device still offers it after. Kept for
# the next shutdown, said by agros-check with fwupd's reason; one that fails outright the same
FW=$FW boot; cp "$t/au/firmware" "$t/au/firmware-told"
lists; : >"$t/log"; FW_LEFT=$FW "$t/auto-update" --install >/dev/null
[[ -s $t/au/firmware-told && -s $t/au/firmware-failed ]] || fail "a skipped firmware update (exit 0) not kept and noted"
grep -q "firmware: installed" "$t/log" && fail "a skipped firmware update logged as installed"
out=$(HOME=$t/h AUTO_UPDATE_DIR=$t/au PACMAN_DB_DIR=$t/pac "$here/.local/bin/agros-check" 2>&1) || true
[[ $out == *"firmware update failed to install at shutdown"*"Device requires AC power to be connected"* ]] || fail "agros-check didn't say the skipped firmware: $out"
lists; rm "$t/au/firmware-failed"; FWTOOL_RC=1 "$t/auto-update" --install >/dev/null
[[ -s $t/au/firmware-told && $(cut -d' ' -f3- "$t/au/firmware-failed") == flashing ]] || fail "a failed firmware update not kept and noted"
# The EFI partition too small for it (beside Windows, often Windows' 100 MB one): fwupd refuses it before writing
# anything, every time. Said once, at the next boot's login, as that; not tried again at every shutdown, nor said at
# every login (agros-check), until a newer one comes
lists; : >"$t/calls"; FWTOOL_RC=1 FW_NOROOM=1 "$t/auto-update" --install >/dev/null
[[ ! -e $t/au/firmware-failed && ! -e $t/au/firmware-told ]] && cmp -s "$t/au/firmware" "$t/au/firmware-noroom" ||
    fail "a firmware update the EFI partition has no room for kept to try again, or said at every login"
lists; : >"$t/calls"; "$t/auto-update" --install >/dev/null
grep -q fwupdtool "$t/calls" && fail "a firmware update with no room for it tried again at the next shutdown"
FW=$FW boot
grep -q -- "--firmware-note" "$t/calls" || fail "a firmware update with no room for it not said at the next boot"
"$t/auto-update" --firmware-note
grep -q "^notify .*Firmware update can't be installed System Firmware: the boot partition (EFI) is too small for it" "$t/calls" ||
    fail "a firmware update with no room for it not said as that: $(cat "$t/calls")"
lists; : >"$t/calls"; "$t/auto-update" --install >/dev/null; FW=$FW boot
grep -qE "fwupdtool|--firmware-note" "$t/calls" && fail "a firmware update with no room for it tried or said again: $(cat "$t/calls")"
# (a newer one: said and tried as any)
: >"$t/calls"; FW=${FW/1.2/1.3} boot; "$t/auto-update" --firmware-note
grep -q "^notify .*Firmware update ready System Firmware" "$t/calls" || fail "a newer firmware update not said: $(cat "$t/calls")"
lists; : >"$t/calls"; "$t/auto-update" --install >/dev/null
grep -q fwupdtool "$t/calls" || fail "a newer firmware update not tried, after one with no room: $(cat "$t/calls")"
# (with another device's beside it: which has no room isn't known, and the other may have been skipped for a reason of
# its own (AC power), so both fail as any: kept, tried again, the failure said)
FW2='{"Devices":[{"DeviceId":"abc123","Name":"System Firmware","Version":"1.0","Releases":[{"Version":"1.2"}]},
 {"DeviceId":"def456","Name":"Dock","Version":"2.0","Releases":[{"Version":"2.1"}]}]}'
FW=$FW2 boot; cp "$t/au/firmware" "$t/au/firmware-told"
lists; : >"$t/calls"; FWTOOL_RC=1 FW_NOROOM=1 "$t/auto-update" --install >/dev/null
[[ $(wc -l <"$t/au/firmware-told") == 2 && -s $t/au/firmware-failed && ! -e $t/au/firmware-noroom ]] ||
    fail "two firmware updates, one with no room, both put off as having no room"
rm -f "$t/au/firmware-failed"
FW=$FW boot; cp "$t/au/firmware" "$t/au/firmware-told"
# Too little of the install's time left: firmware not started; after a firmware update that took long, the packages put
# off to the next shutdown (counted)
sed 's/((SECONDS <= stop - packages - 25 \* 60))/((0))/' "$t/auto-update" >"$t/auto-update-late"; chmod +x "$t/auto-update-late"
grep -q '((0))' "$t/auto-update-late" || fail "test setup: the firmware's time left not made short"
lists; rm -f "$t/au/firmware-failed" "$t/au/skipped"; : >"$t/calls"; "$t/auto-update-late" --install >/dev/null
! grep -q fwupdtool "$t/calls" && grep -q '^pacman -Su' "$t/calls" || fail "firmware started with too little time left: $(cat "$t/calls")"
sed 's/((SECONDS <= stop - packages))/((0))/' "$t/auto-update" >"$t/auto-update-late"
grep -q '((0))' "$t/auto-update-late" || fail "test setup: the packages' time left not made short"
lists; : >"$t/calls"; "$t/auto-update-late" --install >/dev/null
grep -q fwupdtool "$t/calls" && ! grep -q '^pacman -Su' "$t/calls" && grep -q "firmware update took long" "$t/au/skipped" ||
    fail "the packages installed with too little time left after the firmware: $(cat "$t/calls")"
# Nothing waiting at the next boot: the notes gone, its failure too
boot
[[ ! -e $t/au/firmware && ! -e $t/au/firmware-told && ! -e $t/au/firmware-failed && ! -e $t/au/firmware-noroom ]] ||
    fail "firmware no longer waiting still noted"

# AgrOS's own update code first (update-first), at shutdown: the boot's lists in pacman's place with a newer
# agros-scripts or agros-system, those installed alone from them, then the install started again with the new code (the
# same arguments, its time counted on), which decides and installs the rest, once; pacman's lists as the install leaves
# them. Firmware not tried again by it. None newer: no such step. Its install failing, or needing more than itself (a
# newer library): said, and the update goes on with the code it has. (pacman's -Sp: the targets and $FIRST_NEEDS; -S of
# them noted, with the lists and lock it ran on, then the new auto-update in place, a new file as pacman's, saying it
# ran; $FIRST_RC: it fails)
cp "$t/auto-update" "$t/auto-update.old"
mkdir -p "$t/first-bin"
cat >"$t/first-bin/pacman" <<EOF
#!/bin/sh
case "\$1 \$*" in
    "-Sp "*) echo "dry-run \$*" >>"$t/calls"; while [ "\$1" != -- ]; do shift; done; shift
        for a; do echo "\${a#agros/}"; done; [ -z "\$FIRST_NEEDS" ] || echo "\$FIRST_NEEDS"; exit 0 ;;
    "-S "*" agros/"*) echo "first \$* (lists \$(cat "$t/pac/sync/core.db"), \$([ -e "$t/pac/db.lck" ] || echo "not ")locked)" >>"$t/calls"
        [ -z "\$FIRST_RC" ] || exit 1
        sleep 1
        sed '2i echo "new auto-update \$*:\${AGROS_SELF_UPDATED:-}:\$SECONDS" >>"$t/calls"' "$t/auto-update.old" >"$t/auto-update.new"
        chmod +x "$t/auto-update.new"; mv "$t/auto-update.new" "$t/auto-update"; exit 0 ;;
esac
exec "$t/bin/pacman" "\$@"
EOF
chmod +x "$t/first-bin/pacman"
# (a bind mount, as far as the boot's install can tell: the folder made a link to what's mounted, and a folder again once
# unmounted; mountpoint: is it mounted)
printf '#!/bin/sh\necho "mount $*" >>"%s/calls"; [ "$1" = --bind ] && rmdir "$3" && ln -s "$2" "$3"\n' "$t" >"$t/first-bin/mount"
printf '#!/bin/sh\necho "umount $*" >>"%s/calls"; rm -f "$1" && mkdir "$1"\n' "$t" >"$t/first-bin/umount"
printf '#!/bin/sh\nfor a; do :; done; [ -L "$a" ]\n' >"$t/first-bin/mountpoint"
chmod +x "$t/first-bin/mount" "$t/first-bin/umount" "$t/first-bin/mountpoint"
first() { cp "$t/auto-update.old" "$t/auto-update"; : >"$t/calls"; : >"$t/log"; PATH=$t/first-bin:$PATH timeout 60 "$t/auto-update" "$@"; }
newer=$'agros-scripts r622.a-1 -> r702.b-1\nfoo 1-1 -> 2-1'
lists
QU=$newer first --install >/dev/null || fail "the install with AgrOS's newer update code failed: $(cat "$t/log")"
steps=$(grep -oE '^first .*|^new auto-update .*|^pacman -Su' "$t/calls" | sed 's/:[0-9]*$/:<time>/' | paste -sd,)
[[ $steps == "first -S --needed --noconfirm -- agros/agros-scripts (lists new, not locked),new auto-update --install:1:<time>,pacman -Su" ]] ||
    fail "AgrOS's newer update code not installed first from the boot's lists, then the install run by it once: $(cat "$t/calls")"
(($(sed -n 's/^new auto-update .*:\([0-9]*\)$/\1/p' "$t/calls") >= 1)) || fail "the install's time not counted on by the new code: $(cat "$t/calls")"
[[ $(res) == "ok "* && $(cat "$t/pac/sync/core.db") == new && ! -e $t/au/installing && ! -e $t/au/prev && ! -e $t/pac/db.lck ]] ||
    fail "the install by the new code not as any: $(res) / $(cat "$t/pac/sync/core.db") / $(ls "$t/au")"
grep -q "^AgrOS's update code first: agros-scripts$" "$t/log" && ! grep -q "cut off" "$t/log" ||
    fail "the update code first not said, or the lists not put back before the new code: $(cat "$t/log")"
# (the snapshot to come back to taken before AgrOS's code went in, not after it, and that one alone: a broken
# agros-scripts was in the very snapshot a rollback brought back; the boots watched with it)
order=$(grep -oE '^snapper .* create |^first ' "$t/calls" | cut -d' ' -f1 | paste -sd' ')
[[ $order == "snapper first" ]] && grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" && [[ ! -e $t/au/pre-update ]] ||
    fail "the snapshot not taken before AgrOS's update code went in first, or a second one taken: $order / $(cat "$t/calls")"
# (both newer: in one install)
lists; QU=$'agros-system r1-1 -> r2-1\nagros-scripts r1-1 -> r2-1' first --install >/dev/null
grep -q '^first -S --needed --noconfirm -- agros/agros-system agros/agros-scripts ' "$t/calls" ||
    fail "agros-scripts and agros-system not installed first together: $(cat "$t/calls")"
# (firmware the first run tried (it failed): not flashed again by the new code)
printf 'abc123\tSystem Firmware\t1\t2\n' >"$t/au/firmware"; cp "$t/au/firmware" "$t/au/firmware-told"
lists; FWTOOL_RC=1 QU=$newer first --install >/dev/null
[[ $(grep -c '^fwupdtool update' "$t/calls") == 1 ]] && grep -q '^new auto-update' "$t/calls" ||
    fail "firmware flashed again by the new code: $(cat "$t/calls")"
rm -f "$t/au/firmware"*
lists; first --install >/dev/null
{ grep -q '^pacman -Su' "$t/calls" && ! grep -qE '^(first|new|dry-run)' "$t/calls" && ! grep -q "update code" "$t/log"; } ||
    fail "a step for AgrOS's update code with none newer: $(cat "$t/calls")"
lists; FIRST_RC=1 QU=$newer first --install >/dev/null || fail "the update code's install failing failed the install"
{ grep -q '^first ' "$t/calls" && grep -q '^pacman -Su' "$t/calls" && ! grep -q '^new ' "$t/calls" && [[ $(res) == "ok "* ]] &&
    grep -q "couldn't be installed first: the update goes on with the code it has" "$t/log"; } ||
    fail "the update code's install failing stopped the install, or wasn't said: $(cat "$t/calls") / $(cat "$t/log")"
# (its snapshot from before kept, not taken back: pacman may have got part of it in; the install's own is that one)
[[ $(grep -c '^snapper .* create ' "$t/calls") == 1 ]] && grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" ||
    fail "a failed first install: the snapshot from before it not the one to come back to: $(cat "$t/calls")"
lists; FIRST_NEEDS=python QU=$newer first --install >/dev/null
{ grep -q '^pacman -Su' "$t/calls" && ! grep -qE '^(first|new) ' "$t/calls" &&
    grep -q "not updated first (agros-scripts): it needs python too" "$t/log"; } ||
    fail "the update code installed with a newer library (a partial upgrade), or not said: $(cat "$t/calls") / $(cat "$t/log")"
# ...and at boot, from the download's lists (--dbpath), under pacman's own lock too, before the gate and the download
have=$(cat "$t/pac/sync/core.db")
QU=$newer first || fail "the boot with AgrOS's newer update code failed: $(cat "$t/log")"
steps=$(grep -oE '^first .*|^new auto-update .*|^download -Suw' "$t/calls" | sed 's/:[0-9]*$/:<time>/' | paste -sd,)
[[ $steps == "first -S --needed --noconfirm --dbpath $t/au/db -- agros/agros-scripts (lists $have, locked),new auto-update :1:<time>,download -Suw" ]] ||
    fail "the boot's download not run by AgrOS's newer update code, installed first from its lists: $(cat "$t/calls")"
[[ ! -e $t/pac/db.lck && -e $t/au/db/complete ]] || fail "the boot's install left pacman's lock, or its download not done"
# (the snapshot to come back to taken first, kept for the shutdown's install: nothing else to install there, the boots
# watched all the same, with it, no new one taken. Not put in the boot menu's list by this: grub-btrfsd runs at boot,
# and the two at once garbled it)
! grep -q '^grub-btrfs' "$t/calls" || fail "the boot's snapshot put in the boot menu by this too: $(cat "$t/calls")"
[[ $(grep -oE '^snapper .* create |^first ' "$t/calls" | cut -d' ' -f1 | paste -sd' ') == "snapper first" && $(cat "$t/au/pre-update") == 42 ]] ||
    fail "the boot's install of AgrOS's update code not after a snapshot kept for the shutdown: $(cat "$t/calls")"
# (pacman's own entries bind-mounted in the lists' place for it, the link back after: pacman 7.1 writing through the
# link made a folder of its own there, pacman's own entries half made)
{ [[ $(grep -oE '^(mount|umount|first) ' "$t/calls" | paste -sd,) == "mount ,first ,umount " ]] &&
    grep -qxF "mount --bind $t/pac/local $t/au/db/local" "$t/calls" && [[ $(readlink "$t/au/db/local") == "$t/pac/local" ]]; } ||
    fail "the boot's first install not through a bind mount of pacman's entries, or the link not back: $(cat "$t/calls")"
# ...a shutdown that installs nothing (the download unfinished): the boots watched all the same, with it; not while the
# last update's are (pending: that one's snapshot stays the one), the note kept for later
cp "$t/au/pre-update" "$t/pre-update.kept"; cp "$t/auto-update.old" "$t/auto-update"
lists; rm "$t/au/db/complete"; : >"$t/calls"; TRIAL_PENDING=1 "$t/auto-update" --install >/dev/null
! grep -q '^boot-trial arm' "$t/calls" && [[ -e $t/au/pre-update ]] || fail "a skipped shutdown armed over a pending update's watch: $(cat "$t/calls")"
lists; rm "$t/au/db/complete"; : >"$t/calls"; "$t/auto-update" --install >/dev/null
grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" && [[ ! -e $t/au/pre-update ]] ||
    fail "a skipped shutdown after the boot's install of AgrOS's code: its boots not watched: $(cat "$t/calls")"
cp "$t/pre-update.kept" "$t/au/pre-update"
# ...and the shutdown after it, nothing else to install: the boots watched all the same, with that snapshot, no new one
cp "$t/auto-update.old" "$t/auto-update"; lists; : >"$t/calls"; "$t/auto-update" --install >/dev/null
grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" && ! grep -q '^snapper .* create ' "$t/calls" && [[ ! -e $t/au/pre-update ]] ||
    fail "the shutdown after the boot's install of AgrOS's code: its boots not watched with the snapshot from before it: $(cat "$t/calls")"
# The folder such an install left: its complete entries in pacman's own in place of the half made ones (another version's,
# this one's with no files), the rest of pacman's left, then the link back
mkdir -p "$t/au/keep" && mv "$t/au/db/local" "$t/au/keep/link"
mkdir -p "$t/au/db/local/foo-2-1" "$t/pac/local/foo-1-1" "$t/pac/local/foo-2-1" "$t/pac/local/foobar-1-1"
printf '%%NAME%%\nfoo\n' | tee "$t/au/db/local/foo-2-1/desc" "$t/pac/local/foo-1-1/desc" >/dev/null
printf '%%NAME%%\nfoobar\n' >"$t/pac/local/foobar-1-1/desc"; echo files >"$t/au/db/local/foo-2-1/files"
QU=$newer first
{ [[ -L $t/au/db/local && -f $t/pac/local/foo-2-1/files && -f $t/pac/local/foo-2-1/desc && ! -e $t/pac/local/foo-1-1 &&
    -e $t/pac/local/foobar-1-1 ]] && grep -q "pacman's entry for foo put back whole (foo-2-1)" "$t/log"; } ||
    fail "the folder a first install left not repaired into pacman's entries: $(ls "$t/pac/local") / $(cat "$t/log")"
rm -rf "$t/pac/local/foo-2-1" "$t/pac/local/foobar-1-1" "$t/au/keep"
# (pacman's lock taken: not installed then, said; the lock left as it was. Held open, as pacman holds it: a lock
# nothing has open is stale, taken out first)
touch "$t/pac/db.lck"
sleep 300 3<"$t/pac/db.lck" 2>/dev/null & opener=$!
disown "$opener"
QU=$newer first
kill $opener
{ ! grep -qE '^(first|new) ' "$t/calls" && grep -q '^download' "$t/calls" && [[ -e $t/pac/db.lck ]] &&
    grep -q "not updated first (agros-scripts): pacman's lock is taken" "$t/log"; } ||
    fail "the update code installed under another's lock at boot, or not said: $(cat "$t/calls") / $(cat "$t/log")"
rm "$t/pac/db.lck"
FIRST_RC=1 QU=$newer first || fail "the update code's install failing failed the boot"
{ grep -q '^first ' "$t/calls" && ! grep -q '^new ' "$t/calls" && grep -q '^download' "$t/calls" && [[ ! -e $t/pac/db.lck ]]; } ||
    fail "the update code's install failing at boot stopped the download, or left pacman's lock: $(cat "$t/calls")"
cp "$t/auto-update.old" "$t/auto-update"
rm -rf "$t/first-bin" "$t/auto-update.old"

# Settings' Updates installing a kernel, a driver or systemd (update-apps, as root through sudo): --pre-update takes the
# snapshot to come back to (one the boot took, from before AgrOS's update code, kept), --watch-boots then has the next
# boots watched with it, kept out of snapper's cleanup, its note gone; neither while the last update's boots aren't
# confirmed (that one's snapshot stays the one to come back to)
rm -f "$t/au/pre-update" "$t/snapmod"; : >"$t/calls"
TRIAL_PENDING=1 "$t/auto-update" --pre-update
! grep -q 'create' "$t/calls" && [[ ! -e $t/au/pre-update ]] || fail "a snapshot taken over a pending update's watch: $(cat "$t/calls")"
"$t/auto-update" --pre-update || fail "--pre-update failed: $(tail -3 "$t/log")"
[[ $(grep -c '^snapper --no-dbus -c root create ' "$t/calls") == 1 && $(cat "$t/au/pre-update") == 42 ]] ||
    fail "Settings' install: no snapshot to come back to: $(cat "$t/calls")"
"$t/auto-update" --pre-update
[[ $(grep -c '^snapper --no-dbus -c root create ' "$t/calls") == 1 ]] || fail "a second snapshot over the one kept: $(cat "$t/calls")"
TRIAL_PENDING=1 "$t/auto-update" --watch-boots
! grep -q '^boot-trial arm' "$t/calls" && [[ -e $t/au/pre-update ]] || fail "armed over a pending update's watch: $(cat "$t/calls")"
"$t/auto-update" --watch-boots || fail "--watch-boots failed: $(tail -3 "$t/log")"
grep -qx "boot-trial arm /.snapshots/42/snapshot" "$t/calls" && [[ ! -e $t/au/pre-update ]] &&
    grep -qx "snapper --no-dbus -c root modify -c  -u agros-trial=yes 42" "$t/snapmod" ||
    fail "Settings' install of a kernel: its boots not watched with the snapshot from before it: $(cat "$t/calls")"
: >"$t/calls"
"$t/auto-update" --watch-boots && fail "--watch-boots with no snapshot from before the install succeeded"
! grep -q '^boot-trial arm' "$t/calls" || fail "armed with no snapshot from before the install: $(cat "$t/calls")"

# [agros]'s packages that no longer load (soname-broken's: libcava, its libsndio.so.7 gone, rebuilt in [agros] at the
# same version) reinstalled from [agros] after the install, and after one with nothing to install (the update that took
# the library came through Updates), said; one with its libraries there not; the reinstall failing doesn't fail the
# update (pacman's -Sl/-Qlq/-Si/-Qi: libcava installed, its files, [agros]'s build and the one installed; -S of it noted,
# exit $FIX_RC; readelf: it loads libsndio.so.7; the loader's cache empty)
mkdir -p "$t/fix-bin" "$t/fix/usr/lib"
: >"$t/fix/usr/lib/libcava.so.1"
cat >"$t/fix-bin/pacman" <<EOF
#!/bin/sh
case "\$1" in
    -Sl) echo 'agros libcava 1.0.0-1 [installed]'; exit 0 ;;
    -Qlq) echo "$t/fix/usr/lib/libcava.so.1"; exit 0 ;;
    -Si) printf 'Version         : 1.0.0-1\nBuild Date      : Thu 20\n'; exit 0 ;;
    -Qi) printf 'Version         : 1.0.0-1\nBuild Date      : Mon 17\n'; exit 0 ;;
    -Sp) echo libcava; exit 0 ;;
    -S) case "\$*" in *" agros/libcava"*) echo "reinstall \$* (SNAP_PAC_SKIP=\$SNAP_PAC_SKIP)" >>"$t/calls"; exit \${FIX_RC:-0} ;; esac ;;
esac
exec "$t/bin/pacman" "\$@"
EOF
printf '#!/bin/sh\necho " 0x1 (NEEDED) Shared library: [libsndio.so.7]"\n' >"$t/fix-bin/readelf"
printf '#!/bin/sh\necho "0 libs found in cache"\n' >"$t/fix-bin/ldconfig"
chmod +x "$t/fix-bin/"*
fix() { : >"$t/calls"; : >"$t/log"; PATH=$t/fix-bin:$PATH SONAME_HOLD_LIBDIR=$t/fix/usr/lib "$t/auto-update" --install >/dev/null; }
lists; fix || fail "the install with a package to reinstall failed: $(cat "$t/log")"
[[ $(grep -oE '^pacman -Su|^reinstall .*' "$t/calls" | paste -sd,) == "pacman -Su,reinstall -S --noconfirm -- agros/libcava (SNAP_PAC_SKIP=y)" ]] &&
    grep -q '^libcava needs libsndio.so.7, gone from the system: reinstalled from \[agros\] (1.0.0-1)$' "$t/log" ||
    fail "[agros]'s package missing a library not reinstalled after the install, or not said: $(cat "$t/calls") / $(cat "$t/log")"
# (the update that took the library through Updates: pacman's installed packages changed since)
touch -d '+30 sec' "$t/pac/local"; lists; QU='' QU_RC=1 fix
grep -q '^reinstall ' "$t/calls" || fail "not reinstalled with nothing to install: $(cat "$t/calls")"
lists; FIX_RC=1 fix || fail "a reinstall that failed failed the update"
[[ $(res) == "ok "* ]] && grep -q '^!! not reinstalled (libcava): tried again after the next install' "$t/log" ||
    fail "a failed reinstall not said, or the update not ok: $(res) / $(cat "$t/log")"
# With nothing to install, the tidy-up (soname-broken's look took ~4 s of every shutdown) only when pacman's installed
# packages changed since the last one that went through (or that one failed: the one just above), not every time
lists; QU='' QU_RC=1 fix
grep -q '^reinstall ' "$t/calls" || fail "a failed tidy-up not run again with nothing to install: $(cat "$t/calls")"
lists; QU='' QU_RC=1 fix
grep -q '^reinstall ' "$t/calls" && fail "the tidy-up run again with nothing changed since the last one: $(cat "$t/calls")"
touch -d '+1 min' "$t/pac/local"; lists; QU='' QU_RC=1 fix
grep -q '^reinstall ' "$t/calls" || fail "the tidy-up not run with pacman's packages changed: $(cat "$t/calls") / $(cat "$t/log")"
: >"$t/fix/usr/lib/libsndio.so.7"
lists; fix
grep -q '^reinstall ' "$t/calls" && fail "reinstalled with all its libraries there: $(cat "$t/calls")"
rm -rf "$t/fix-bin" "$t/fix"

# The log keeps the last 20 runs
for _ in {1..25}; do "$t/auto-update" --install >/dev/null; done
n=$(grep -c '^===== .* --install =====$' "$t/log")
((n >= 19 && n <= 21)) || fail "the log not trimmed to its last runs: $n"
# ...root's and the admins' alone (every account's update output in it), one made before closed too
chmod 644 "$t/log"
"$t/auto-update" --install >/dev/null
[[ $(stat -c %a "$t/log") == 640 ]] || fail "the log open to every account: $(stat -c %a "$t/log")"

# A booted snapshot (its root an overlay in RAM), or the live USB: neither the boot's download nor the shutdown's
# install (all of it gone at the next boot), said in the log
for run in "" --install; do
    lists; : >"$t/calls"; : >"$t/log"
    ROOT_FSTYPE=overlay QU="foo 1-1 -> 2-1" "$t/auto-update" $run >/dev/null || fail "a booted snapshot's run ($run) failed"
    [[ ! -s $t/calls && ! -e $t/au/downloading ]] && grep -q "runs from a snapshot (or the live USB)" "$t/log" ||
        fail "a booted snapshot's run ($run) updated, or didn't say why not: $(cat "$t/calls") / $(cat "$t/log")"
done

# The day AgrOS's checks last passed (agros-arch-ok, beside the [agros] repo): taken only with a good signature by
# AgrOS's key beside it (a key of the test's own, where the script reads agros-keyring's); one with none, or by
# another key, as if that server didn't answer, said, the next one tried; none good, the copy kept as it was
export GNUPGHOME=$t/gnupg
mkdir -m700 "$GNUPGHOME"
for k in agros other; do
    gpg --batch --quiet --passphrase '' --quick-gen-key "$k <$k@agros.invalid>" ed25519 sign never >/dev/null 2>&1
done
gpg --batch --export agros@agros.invalid >"$t/agros.gpg" 2>/dev/null
[[ -s $t/agros.gpg ]] || fail "test setup: no key made"
# shellcheck disable=SC2016  # (expanded by the stand-ins)
printf '#!/bin/sh\n[ "$*" = "--repo agros Server" ] && printf "%%s\n" https://one.invalid/x86_64 https://two.invalid/x86_64\nexit 0\n' >"$t/bin/pacman-conf"
# (curl: each server's day, one.invalid's 2026/11/10, two.invalid's 2026/11/12, its .sig as $SIG_ONE / $SIG_TWO say:
# good (the default), none (a 404), other (by another key); anything else as before)
# shellcheck disable=SC2016
cat >"$t/bin/curl" <<'C'
#!/bin/bash
url=${*: -1}
case $url in *agros-arch-ok* | *agros-aur-maintainers*) ;; *) exit 0 ;; esac
case $url in https://one.invalid/*) day=2026/11/10 sig=${SIG_ONE:-good} ;; *) day=2026/11/12 sig=${SIG_TWO:-good} ;; esac
# (CI's record of its AUR packages' maintainers, signed the same: a line naming that server's day)
[[ $url != *agros-aur-maintainers* ]] || day="quickshell-git ${day//\//-}:"
while [[ $1 != -o ]]; do shift; done
[[ $url == *.sig ]] || { printf '%s\n' "$day" >"$2"; exit 0; }
case $sig in
    none) exit 22 ;;
    other) printf '%s\n' "$day" | gpg --batch --yes -u other@agros.invalid --detach-sign -o "$2" 2>/dev/null ;;
    *) printf '%s\n' "$day" | gpg --batch --yes -u agros@agros.invalid --detach-sign -o "$2" 2>/dev/null ;;
esac
C
chmod +x "$t/bin/pacman-conf" "$t/bin/curl"
: >"$t/log"; "$t/auto-update"
[[ $(cat "$t/agros/agros-arch-ok" 2>/dev/null) == 2026/11/10 ]] || fail "a well signed agros-arch-ok not taken: $(cat "$t/agros/agros-arch-ok" 2>&1)"
[[ $(cat "$t/agros/agros-aur-maintainers" 2>/dev/null) == "quickshell-git 2026-11-10:" ]] ||
    fail "a well signed agros-aur-maintainers not taken: $(cat "$t/agros/agros-aur-maintainers" 2>&1)"
for bad in none other; do
    : >"$t/log"; SIG_ONE=$bad "$t/auto-update"
    [[ $(cat "$t/agros/agros-arch-ok") == 2026/11/12 ]] && grep -q "agros-arch-ok has no good signature by AgrOS's key (https://one.invalid/x86_64/agros-arch-ok.sig)" "$t/log" ||
        fail "agros-arch-ok signed $bad taken, or not said: $(cat "$t/agros/agros-arch-ok") / $(grep arch-ok "$t/log")"
    [[ $(cat "$t/agros/agros-aur-maintainers") == "quickshell-git 2026-11-12:" ]] ||
        fail "agros-aur-maintainers signed $bad taken: $(cat "$t/agros/agros-aur-maintainers")"
done
echo 2026/11/01 >"$t/agros/agros-arch-ok"
SIG_ONE=none SIG_TWO=other "$t/auto-update"
[[ $(cat "$t/agros/agros-aur-maintainers") == "quickshell-git 2026-11-12:" && ! -e $t/agros/agros-aur-maintainers.new ]] ||
    fail "CI's maintainers record not kept as it was with no good signature anywhere: $(cat "$t/agros/agros-aur-maintainers"; ls "$t/agros")"
[[ $(cat "$t/agros/agros-arch-ok") == 2026/11/01 && ! -e $t/agros/agros-arch-ok.new && ! -e $t/agros/agros-arch-ok.new.sig ]] ||
    fail "the copy kept not as it was with no good signature anywhere: $(cat "$t/agros/agros-arch-ok"; ls "$t/agros")"
# The safety snapshot at boot (snapshot --no-menu): into the boot menu's list by grub-btrfsd where it runs (the two at
# once garbled it), by this where it doesn't; at shutdown by this always (grub-btrfsd is stopped by then)
eval "$(sed -n '/^snapshot() {$/,/^}$/p' "$t/auto-update")"
printf '#!/bin/sh\necho grub-btrfs >>"%s/calls"\n' "$t" >"$t/grub-btrfs"; chmod +x "$t/grub-btrfs"
systemctl() { [[ $1 == is-active && -n ${GRUBD_ON:-} ]]; }
for on in 1 ""; do
    for menu in --no-menu ""; do
        : >"$t/calls"; n=$(GRUBD_ON=$on snapshot $menu)
        want=1; [[ -n $on && -n $menu ]] && want=0
        [[ $n == 42 && $(grep -c '^grub-btrfs' "$t/calls") == "$want" ]] ||
            fail "the snapshot's boot menu entry (grub-btrfsd ${on:+running}${on:-stopped}, ${menu:-at shutdown}): $(cat "$t/calls")"
    done
done
unset -f systemctl
echo "ok auto-update-install"

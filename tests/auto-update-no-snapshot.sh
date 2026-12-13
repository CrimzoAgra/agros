#!/usr/bin/env bash
# The shutdown's install with snapper set up but its snapshot failing (a full disk, a broken config): the install goes
# on with no snapshot and no boots' watch (boot-trial disarmed), and nothing says so, in the log's "!!" lines or to
# agros-check (install-result "ok"). An update that lost its way back should say it did
set -euo pipefail
# The harness of tests/auto-update-install.sh (its stand-ins: pacman, snapper, systemctl...), up to its first install
h=$(dirname "$0")/auto-update-install.sh
eval "$(sed -n '/^set -euo pipefail$/,/^boot() {/{/^set -euo pipefail$/d;p}' "$h")"
# snapper set up (its list works) but its create failing, as on a full disk
# shellcheck disable=SC2154  # ($t: the harness's, eval'd above)
cat >"$t/bin/snapper" <<EOF
#!/bin/sh
case " \$* " in *" create "*) echo "snapper \$*" >>"$t/calls"; echo "Creating snapshot failed: No space left on device" >&2; exit 1 ;; esac
case " \$* " in *" --no-dbus "*" --columns "*) exit 0 ;; *" --no-dbus "*) exit 0 ;; esac
exit 1
EOF
chmod +x "$t/bin/snapper"
lists
"$t/auto-update" --install || fail "the install failed: $(cat "$t/log")"
grep -q '^snapper.* create ' "$t/calls" || fail "no snapshot tried: $(cat "$t/calls")"
grep -q '^pacman -Su' "$t/calls" || fail "nothing installed: $(cat "$t/calls")"
grep -qi 'snapshot' <<<"$(grep '!!' "$t/log"; cat "$t/au/install-result")" ||
    fail "installed with no snapshot to come back to, nothing said (log: $(grep -c '!!' "$t/log") !! lines; result: $(res))"
echo "ok auto-update-no-snapshot"

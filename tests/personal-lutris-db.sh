#!/usr/bin/env bash
# agros-personal --save with a Lutris database it can't read the launchers from (no games table yet, or a Lutris update
# that renamed a column): the save still goes through, without the launchers, not failing on the missing
# lutris-launchers.json ("Cannot stat") with the logins unsaved
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export GNUPGHOME=$t/gnupg; mkdir -m 700 "$GNUPGHOME"; echo pass >"$t/pass"; export PERSONAL_PASSFILE=$t/pass
h=$t/home; mkdir -p "$h/.local/share/keyrings" "$h/.local/share/lutris" "$t/drive"
echo KEYRING >"$h/.local/share/keyrings/login.keyring"
python3 -I -c 'import sqlite3, sys; sqlite3.connect(sys.argv[1]).execute("CREATE TABLE other (x)")' "$h/.local/share/lutris/pga.db"
out=$(HOME=$h XDG_RUNTIME_DIR=$t R=$here D=$t/drive bash -c 'set -euo pipefail; source "$R/.local/bin/agros-personal"
    personal_dir=$D; personal_open() { :; }; personal_save' 2>&1) && rc=0 || rc=$?
((rc == 0)) && [[ -s $t/drive/dotfiles-personal.tar.gpg ]] ||
    fail "a Lutris database without the launchers' table failed the whole save (exit $rc): $(tail -3 <<<"$out")"
echo "ok personal-lutris-db"

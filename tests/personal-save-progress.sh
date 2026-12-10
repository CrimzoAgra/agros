#!/usr/bin/env bash
# agros-personal --save says how much it has read as it goes (GBs into gpg said nothing for minutes), then the total,
# and what it saves comes through that count whole: the drive's file decrypts to the same files
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
export GNUPGHOME=$t/gnupg; mkdir -m 700 "$GNUPGHOME"; echo pass >"$t/pass"; export PERSONAL_PASSFILE=$t/pass
h=$t/home; mkdir -p "$h/.local/share/keyrings" "$t/drive"
head -c 6000000 /dev/urandom >"$h/.local/share/keyrings/login.keyring"
out=$(HOME=$h XDG_RUNTIME_DIR=$t R=$here D=$t/drive bash -c 'set -euo pipefail; source "$R/.local/bin/agros-personal"
    personal_dir=$D; personal_open() { :; }; personal_save' 2>&1) || fail "the save failed: $out"
[[ $out == *"MB read in all"* ]] || fail "no total said as it saved: $out"
mkdir "$t/back"
gpg --batch --quiet --pinentry-mode loopback --passphrase-file "$t/pass" -d "$t/drive/dotfiles-personal.tar.gpg" |
    tar -xi -C "$t/back" || fail "the save doesn't decrypt to a tar"
cmp -s "$h/.local/share/keyrings/login.keyring" "$t/back/.local/share/keyrings/login.keyring" ||
    fail "a file came out of the save changed"
echo "ok personal-save-progress"

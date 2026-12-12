#!/usr/bin/env bash
# agros-personal --save onto a made-up pen drive, then agros-personal into another home: the logins (Claude Code's too) come back (LibreWolf's into
# the new profile, whatever its name), caches stay out, replaced files are backed up, the weather's place comes back,
# nothing is readable on the drive, a wrong passphrase brings nothing back, and it won't save into the repo. Without
# the drive: signing in refused with no terminal, the weather's place asked
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
repo=$t/repo drive=$t/drive; mkdir -p "$repo/.local/bin" "$drive" "$t/mods"
cp "$here/.local/bin/firefox-bookmarks-export" "$here/.local/bin/agros-personal" "$here/.local/bin/json-edit" "$repo/.local/bin/"
export GNUPGHOME=$t/gnupg; mkdir -m 700 "$GNUPGHOME"
echo "correct horse battery staple" >"$t/pass"; export PERSONAL_PASSFILE=$t/pass
run() {  # <home> <function> [unused] [drive folder]: agros-personal's function (personal_main: the restore)
    HOME=$1 XDG_RUNTIME_DIR=$t bash -c '
        set -euo pipefail
        source "$0/.local/bin/agros-personal"; personal_dir=$2
        personal_open() { :; }; personal_claude_open() { :; }  # (yours, open while this runs, are not the made-up ones)
        "$1"' "$repo" "$2" "${4-$drive}"
}
profile() {  # <home> <folder name>
    mkdir -p "$1/.config/librewolf/librewolf/$2"
    printf '[Profile0]\nName=default\nPath=%s\nDefault=1\n' "$2" >"$1/.config/librewolf/librewolf/profiles.ini"
}

old=$t/old; profile "$old" abc.default-release
E=.var/app/org.equicord.equibop/config/equibop  # (Equibop's: its Flatpak's)
S=.var/app/com.valvesoftware.Steam/.local/share/Steam  # (Steam's: its Flatpak's)
lw=$old/.config/librewolf/librewolf/abc.default-release
echo SECRET-LOGIN >"$lw/logins.json"; mkdir -p "$lw/storage/default/moz-extension+++x"; echo ext >"$lw/storage/default/moz-extension+++x/d"
mkdir -p "$old/$E/sessionData/Cache" "$old/.local/share/keyrings" "$old/.cache/lutris" "$old/.config/caelestia"
echo SECRET-TOKEN >"$old/$E/sessionData/token"; echo cache >"$old/$E/sessionData/Cache/c"
echo SECRET-KEYRING >"$old/.local/share/keyrings/login.keyring"; echo SECRET-BNET >"$old/.cache/lutris/.bnet.auth"
echo '{"services": {"weatherLocation": "Porto"}}' >"$old/.config/caelestia/shell.json"
mkdir -p "$old/.claude/projects/-home-me/memory" "$old/.claude/skills/s"
echo SECRET-CLAUDE >"$old/.claude/.credentials.json"; echo '{"oauthAccount": 1}' >"$old/.claude.json"
mkdir -p "$old/$S/config" "$old/$S/userdata/42/config" "$old/$S/userdata/42/7"
mkdir -p "$old/.config/dots" "$old/.config/gh"; echo SECRET-SGDB >"$old/.config/dots/steamgriddb.key"
echo SECRET-GH >"$old/.config/gh/hosts.yml"
P=.var/app/com.protonvpn.www/config/Proton/VPN  # (Proton VPN's: its Flatpak's)
mkdir -p "$old/$P"; echo '{"killswitch": 0}' >"$old/$P/settings.json"
echo SECRET-STEAM >"$old/$S/config/config.vdf"; echo cfg >"$old/$S/userdata/42/config/localconfig.vdf"
echo shot >"$old/$S/userdata/42/7/screenshot"
echo note >"$old/.claude/projects/-home-me/memory/MEMORY.md"; echo skill >"$old/.claude/skills/s/SKILL.md"
mkdir -p "$old/.claude/plugins/p" "$old/.claude/cache" "$old/.config/VSCodium/User/globalStorage/ext"
echo chat >"$old/.claude/projects/-home-me/session.jsonl"; echo plugin >"$old/.claude/plugins/p/x"; echo c >"$old/.claude/cache/c"
echo SECRET-LUTRIS >"$old/.cache/lutris/auth-token"; echo state >"$old/.config/VSCodium/User/globalStorage/ext/s.json"
# Lutris with the EA App installed (its Wine folder holds its login) and Steam (a store's own, not carried)
lutris_db() {  # <home> <slug> <installed> <directory> <configpath>
    mkdir -p "$1/.local/share/lutris/games"
    python3 -I -c 'import sqlite3, sys
db = sqlite3.connect(sys.argv[1])
db.execute("CREATE TABLE IF NOT EXISTS games (id INTEGER PRIMARY KEY, name TEXT, slug TEXT, installer_slug TEXT, platform TEXT, runner TEXT, directory TEXT, installed INTEGER, installed_at INTEGER, configpath TEXT)")
db.execute("INSERT INTO games (name, slug, installed, runner, directory, configpath) VALUES (?, ?, ?, ?, ?, ?)", sys.argv[2:])
db.commit()' "$1/.local/share/lutris/pga.db" "$2" "$2" "$3" "${6:-wine}" "$4" "$5"
}
lutris_db "$old" ea-app 1 "$old/Games/ea-app" ea-app-1
lutris_db "$old" overwatch 1 "" "" steam
mkdir -p "$old/Games/ea-app/drive_c/users/steamuser/AppData/Local/EADesktop/Cache"
echo SECRET-EA >"$old/Games/ea-app/drive_c/users/steamuser/AppData/Local/EADesktop/login"
echo c >"$old/Games/ea-app/drive_c/users/steamuser/AppData/Local/EADesktop/Cache/c"  # (a launcher's folder is whole)
printf 'game:\n  prefix: %s/Games/ea-app\n' "$old" >"$old/.local/share/lutris/games/ea-app-1.yml"
mkdir -p "$t/gitdrive/.git"; run "$old" personal_save x "$t/gitdrive" >/dev/null 2>&1 && fail "saved into a git repo"
git init -q "$t/gitrepo"; mkdir "$t/gitrepo/sub"
run "$old" personal_save x "$t/gitrepo/sub" >/dev/null 2>&1 && fail "saved into a folder inside a git repo"
[[ ! -e $t/gitrepo/sub/dotfiles-personal.tar.gpg ]] || fail "the file left in a folder inside a git repo"
run "$old" personal_save >/dev/null || fail "--save-personal failed"
file=$drive/dotfiles-personal.tar.gpg
[[ -s $file ]] || fail "nothing on the drive"
grep -aq SECRET "$file" && fail "the drive's file can be read without the passphrase"
ls "$t"/personal.* >/dev/null 2>&1 && fail "staged files left in the runtime folder"

new=$t/new; profile "$new" xyz.default-release
mkdir -p "$new/$E/sessionData" "$new/.config/caelestia"
echo mine >"$new/$E/sessionData/token"
echo '{"services": {"weatherLocation": ""}}' >"$new/.config/caelestia/shell.json"
echo "wrong" >"$t/pass"
run "$new" personal_main >/dev/null 2>&1 && fail "a wrong passphrase was taken"
[[ $(cat "$new/$E/sessionData/token") == mine ]] || fail "a wrong passphrase still changed files"
# ...nor a file on the drive that isn't encrypted at all (gpg passes it straight through, no passphrase asked): one
# left there by anyone would unpack anything into your home
mkdir -p "$t/plain/.config/autostart" "$t/plaindrive"; echo evil >"$t/plain/.config/autostart/evil.desktop"
tar -C "$t/plain" -cf - .config | gpg --batch --quiet --store -z6 -o "$t/plaindrive/dotfiles-personal.tar.gpg"
run "$new" personal_main x "$t/plaindrive" >/dev/null 2>&1 && fail "a save that isn't encrypted was taken"
[[ ! -e $new/.config/autostart/evil.desktop ]] || fail "a save that isn't encrypted was unpacked into the home"
echo "correct horse battery staple" >"$t/pass"
# Wrong at the first ask only (the file's list), right at the next: nothing brought back (it was brought back over your
# files, none of them backed up)
echo wrong >"$t/wrong"
HOME=$new XDG_RUNTIME_DIR=$t bash -c '
    set -euo pipefail
    source "$0/.local/bin/agros-personal"; personal_dir=$1 wrong=$2
    personal_open() { :; }; personal_claude_open() { :; }
    eval "right_$(declare -f personal_gpg)"
    personal_gpg() {  # (a file marks the first ask: the list is read in a subshell)
        if [[ -e $wrong.asked ]]; then right_personal_gpg "$@"; else : >"$wrong.asked"; PERSONAL_PASSFILE=$wrong right_personal_gpg "$@"; fi
    }
    personal_main' "$repo" "$drive" "$t/wrong" >/dev/null 2>&1 && fail "a wrong passphrase at the first ask was taken"
[[ $(cat "$new/$E/sessionData/token") == mine ]] || fail "a wrong passphrase at the first ask, right at the next: files brought back over yours"
[[ -e $new/.dotfiles-backup ]] && fail "a wrong passphrase at the first ask still started a backup"
lutris_db "$new" ea-app 0 "" ""  # (lutris-library's entry for it, not installed)
nl=$new/.config/librewolf/librewolf/xyz.default-release
echo stale >"$nl/logins.json-wal"  # the new profile's journal, which would be replayed over the one brought back
# (the first login's setup still going: waited for; agros-welcome's offer not made again once it's back)
[[ -e $new/.local/state/agros/offered ]] && fail "a restore that failed marked the welcome's offer answered"
mkdir -p "$new/.local/state/agros"; sleep 3 & echo $! >"$new/.local/state/agros/setup-running"; setup=$!
out=$(run "$new" personal_main) || fail "--personal failed"
[[ $out == *"Waiting for AgrOS's first setup"* ]] && ! kill -0 "$setup" 2>/dev/null ||
    fail "the restore didn't wait for the first login's setup: $out"
[[ -e $new/.local/state/agros/offered ]] || fail "accounts back, but the welcome's offer made again at the next login"
[[ $(cat "$new/.config/gh/hosts.yml") == SECRET-GH ]] || fail "GitHub's login not back"
# (Proton VPN's account back, its start at login not: a desktop setting, off here, said)
[[ -f $new/$P/settings.json ]] || fail "Proton VPN's settings not back"
[[ $out == *"Proton VPN starts at login only if you add it: Settings → Startup."* ]] ||
    fail "Proton VPN's start at login, off, not said after its account came back: $out"
[[ -e $nl/logins.json-wal ]] && fail "a stale journal left beside a file brought back"
[[ $(cat "$nl/logins.json") == SECRET-LOGIN ]] || fail "LibreWolf's logins not in the new profile"
[[ -f $nl/storage/default/moz-extension+++x/d ]] || fail "extension data missing"
[[ -e $new/.config/librewolf/librewolf/librewolf ]] && fail "LibreWolf's files left under librewolf/"
[[ $(cat "$new/$E/sessionData/token") == SECRET-TOKEN ]] || fail "Discord's login not back"
[[ -e $new/$E/sessionData/Cache ]] && fail "a cache came along"
[[ $(cat "$new/.local/share/keyrings/login.keyring") == SECRET-KEYRING ]] || fail "keyring not back"
[[ $(cat "$new/.cache/lutris/.bnet.auth") == SECRET-BNET ]] || fail "Lutris login not back"
[[ $(jq -r .services.weatherLocation "$new/.config/caelestia/shell.json") == Porto ]] || fail "weather place not back"
[[ -e $new/weather-location ]] && fail "weather-location left in the home"
[[ $(cat "$new/$S/config/config.vdf") == SECRET-STEAM && -f $new/$S/userdata/42/config/localconfig.vdf ]] || fail "Steam's login not back"
[[ $(cat "$new/.config/dots/steamgriddb.key") == SECRET-SGDB ]] || fail "SteamGridDB's key not back"
[[ -e $new/$S/userdata/42/7 ]] && fail "more of Steam's userdata than its settings came along"
[[ $(cat "$new/.claude/.credentials.json") == SECRET-CLAUDE && -f $new/.claude.json ]] || fail "Claude Code's account not back"
[[ -f $new/.claude/projects/-home-me/memory/MEMORY.md && -f $new/.claude/skills/s/SKILL.md ]] || fail "Claude Code's memories or skills not back"
[[ -f $new/.claude/projects/-home-me/session.jsonl && -f $new/.claude/plugins/p/x ]] || fail "Claude Code's sessions or plugins not back"
[[ -e $new/.claude/cache ]] && fail "Claude Code's cache came along"
[[ $(cat "$new/.cache/lutris/auth-token") == SECRET-LUTRIS ]] || fail "Lutris's own login not back"
[[ -f $new/.config/VSCodium/User/globalStorage/ext/s.json ]] || fail "VSCodium's extension data not back"
ea=$new/Games/ea-app/drive_c/users/steamuser/AppData/Local/EADesktop
[[ $(cat "$ea/login") == SECRET-EA && -f $ea/Cache/c ]] || fail "the EA App's folder not back whole"
row=$(python3 -I -c 'import sqlite3, sys; print(*sqlite3.connect(sys.argv[1]).execute("SELECT installed, runner, directory, configpath FROM games WHERE slug = ?", ("ea-app",)).fetchone(), sep="|")' "$new/.local/share/lutris/pga.db")
[[ $row == "1|wine|$new/Games/ea-app|ea-app-1" ]] || fail "the EA App not installed again in Lutris: $row"
grep -q "prefix: $new/Games/ea-app" "$new/.local/share/lutris/games/ea-app-1.yml" || fail "the EA App's config still points at the old home"
[[ -e $new/lutris-launchers.json ]] && fail "lutris-launchers.json left in the home"
grep -rqx mine "$new"/.dotfiles-backup/*-personal/$E/sessionData/token 2>/dev/null || fail "replaced file not backed up"

# A save made before Equibop, Proton VPN and Steam became Flatpaks (their folders in ~/.config, Steam's in
# ~/.local/share and ~/.steam): brought back into their Flatpaks'
mkdir -p "$t/oldsave/.config/equibop/sessionData" "$t/oldsave/.config/Proton/VPN" "$t/olddrive" "$t/older"
echo OLD-TOKEN >"$t/oldsave/.config/equibop/sessionData/token"; echo OLD-VPN >"$t/oldsave/.config/Proton/VPN/settings.json"
mkdir -p "$t/oldsave/.local/share/Steam/config" "$t/oldsave/.steam"
echo OLD-STEAM >"$t/oldsave/.local/share/Steam/config/config.vdf"; echo OLD-REG >"$t/oldsave/.steam/registry.vdf"
tar -C "$t/oldsave" -cf - .config .local .steam | gpg --batch --quiet --pinentry-mode loopback --passphrase-file "$t/pass" --symmetric \
    -o "$t/olddrive/dotfiles-personal.tar.gpg"
run "$t/older" personal_main x "$t/olddrive" >/dev/null 2>&1 || fail "an older save not brought back"
[[ $(cat "$t/older/$E/sessionData/token" 2>/dev/null) == OLD-TOKEN && ! -e $t/older/.config/equibop ]] ||
    fail "an older save's Discord not brought into its Flatpak's folder: $(find "$t/older" -name token)"
[[ $(cat "$t/older/$P/settings.json" 2>/dev/null) == OLD-VPN && ! -e $t/older/.config/Proton/VPN ]] ||
    fail "an older save's Proton VPN not brought into its Flatpak's folder: $(find "$t/older" -name settings.json)"
[[ $(cat "$t/older/$S/config/config.vdf" 2>/dev/null) == OLD-STEAM && ! -e $t/older/.local/share/Steam &&
    $(cat "$t/older/.var/app/com.valvesoftware.Steam/.steam/registry.vdf" 2>/dev/null) == OLD-REG && ! -e $t/older/.steam ]] ||
    fail "an older save's Steam not brought into its Flatpak's folder: $(find "$t/older" -name '*.vdf')"

# without the drive's file
bare=$t/bare; mkdir -p "$bare/.config/caelestia" "$t/empty"
echo '{"services": {"weatherLocation": "Porto"}}' >"$bare/.config/caelestia/shell.json"
run "$bare" personal_main true "$t/empty" </dev/null >/dev/null 2>&1 && fail "signing in ran with no terminal"
run "$bare" personal_weather <<<"" >/dev/null 2>&1
[[ $(jq -r .services.weatherLocation "$bare/.config/caelestia/shell.json") == Porto ]] || fail "Enter didn't keep the place"
run "$bare" personal_weather <<<"Matosinhos" >/dev/null 2>&1
[[ $(jq -r .services.weatherLocation "$bare/.config/caelestia/shell.json") == Matosinhos ]] || fail "the place typed wasn't set"
# shell.json not valid JSON: said, the step goes on, no temp file left
echo '{ broken' >"$bare/.config/caelestia/shell.json"
out=$(run "$bare" personal_weather <<<"Lisbon" 2>&1) || fail "a broken shell.json stopped the step: $out"
[[ $out == *"isn't valid JSON"* && ! -e $bare/.config/caelestia/shell.json.tmp ]] || fail "a broken shell.json not said, or its temp file left: $out"
echo "ok agros-personal-restore"

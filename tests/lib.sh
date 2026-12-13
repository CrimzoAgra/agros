# shellcheck shell=bash
# Sourced first by every test: $here (the repo), $t (a throwaway folder, removed on exit) and fail
# shellcheck disable=SC2034  # (used by the tests that source this)
here=$(cd "$(dirname "$0")/.." && pwd)
t=$(mktemp -d)
# (what a test and the scripts it runs make in TMPDIR goes with it: helpers' mktemp folders were left in /tmp)
export TMPDIR=$t
# A test's own cleanup (stand-ins to stop) registered with on_exit '<commands>', not a trap of its own (it replaced this
# one, and $t stayed): run at exit with errexit off (a kill of one already gone failed a test that had passed), then
# $t removed, the test's own status kept
cleanups=()
on_exit() { cleanups+=("$1"); }
_on_exit() {
    local rc=$? c
    set +e
    for c in "${cleanups[@]}"; do eval "$c"; done 2>/dev/null
    rm -rf "$t"
    exit "$rc"
}
trap _on_exit EXIT
# The caller's XDG folders (a desktop session sets XDG_CONFIG_HOME to the real ~/.config) never reach a test: with them
# a test's throwaway HOME still wrote into the real home
unset XDG_CONFIG_HOME XDG_DATA_HOME XDG_STATE_HOME XDG_CACHE_HOME
# Nor the live desktop: no session bus (a test's made-up failure reached the real notifications), no Hyprland, no
# Wayland, no user manager. A test that needs one stubs it. (A bus address that doesn't exist: unset, libdbus would
# look in XDG_RUNTIME_DIR or start one)
mkdir -m700 "$t/.xdg-run"
export XDG_RUNTIME_DIR=$t/.xdg-run DBUS_SESSION_BUS_ADDRESS=unix:path=$t/.xdg-run/no-bus
unset HYPRLAND_INSTANCE_SIGNATURE WAYLAND_DISPLAY DISPLAY
# Nor CI's own job settings (its ring step's AGROS_SITE: the status's site read from it, not its own default)
unset AGROS_SITE AGROS_PUBLISHED
# Nor the machine's upstream gate (update-gate): its gated list and approved versions (and the day AgrOS's checks last
# passed, agros-check's) the test's own, none unless it makes them (on an AgrOS machine a test read
# /etc/pacman.d/agros-gate.conf and fetched the real approved list), nor AgrOS's key to check the list's signature with
# (a test that wants one signs with its own)
export AGROS_GATE=$t/agros-gate.conf AGROS_GATE_CACHE=$t/agros-approved AGROS_GATE_KEYRING=$t/agros-gate-keyring.gpg \
    AGROS_ARCH_OK=$t/agros-arch-ok
# Nor its /etc's .pacnew files (agros-check's note, as a notification that waited for a server the tests don't have)
export AGROS_ETC=$t/etc
# Nor its running kernel and driver against what's installed (restart-needed: on CI's container, the host's kernel and
# Arch's modules, a restart said needed after every update a test ran, and a notification waiting for a server)
export RESTART_NEEDED_ROOT=$t/no-root
# Nor its password check (sudo-password: the real unix_chkpwd checks the runner's own password)
export AGROS_CHKPWD=$t/no-chkpwd
# Nor its boot's update script (update-apps' boot watch: auto-update --pre-update through the real sudo)
export AGROS_AUTO_UPDATE=$t/no-auto-update
# No __pycache__ left in the checkout by the Python a test loads: a python3 first on PATH, with -B (the tests'
# python3 -I ignores the variable)
export PYTHONDONTWRITEBYTECODE=1
mkdir "$t/.py" && printf '#!/bin/sh\nexec %s -B "$@"\n' "$(command -v python3)" >"$t/.py/python3" && chmod +x "$t/.py/python3"
export PATH=$t/.py:$PATH
fail() { echo "FAIL: $*"; exit 1; }
# stub <name> <bash code>: a stand-in program, $t/bin/<name> (the test puts $t/bin first on the PATH it runs with)
stub() { mkdir -p "$t/bin" && printf '#!/bin/bash\n%s\n' "$2" >"$t/bin/$1" && chmod +x "$t/bin/$1"; }
# A part of a test this machine can't run, said; on CI a failure (CI has all a test needs, and its pass approves that
# Hyprland for AgrOS's machines: the upstream gate)
skipped() { [[ -z ${CI:-} ]] || fail "skipped on CI: $*"; echo "($*)"; }
# Upstream's next release (its main branch: Caelestia's, Lutris's, Hyprland's): a check against it that doesn't fit, or
# couldn't be fetched, said with ahead, never a failure. Neither the published [agros] nor an older Arch undoes a change
# on main, so ci/test-passes.sh read one as AgrOS's own code and nothing went out; the release itself is checked as
# installed, and held back alone. Said on the test's last line by ok_line, "ok <test> (AHEAD: ...)", which CI's held
# issue lists (ci/report.sh: nothing held, AgrOS's change to adapt before that release)
ahead=()
ahead() { ahead+=("$*"); }
# ok_line <test> [<note>]: the test's last line, with what doesn't fit upstream's next release
ok_line() {
    local l="ok $1${2:+ ($2)}"
    ((${#ahead[@]} == 0)) || l+=" (AHEAD: $(printf '%s; ' "${ahead[@]}" | sed 's/; $//'))"
    echo "$l"
}
# caelestia_dots: Caelestia's dots at the commit agros-hyprland-settings pins, into $t/dots (1: none to be had). CI's
# copy (/tmp/dots, that commit), else one kept in ~/.cache/agros-tests by its commit (a pinned one never changes),
# else fetched and kept there: three tests fetched it from GitHub on every run
_test_cache=${HOME:-/nonexistent}/.cache/agros-tests
caelestia_dots() {
    local sha d
    sha=$(sed -n 's/^_dots=//p' "$here/packages/agros-hyprland-settings/PKGBUILD")
    [[ -n $sha ]] || return 1
    for d in /tmp/dots "$_test_cache/dots-$sha"; do
        if [[ $(git -C "$d" rev-parse HEAD 2>/dev/null) == "$sha"* ]]; then
            cp -R "$d" "$t/dots"
            return 0
        fi
    done
    if ! { git init -q "$t/dots" && git -C "$t/dots" fetch -q --depth 1 https://github.com/caelestia-dots/caelestia "$sha" 2>/dev/null &&
        git -C "$t/dots" checkout -q FETCH_HEAD; }; then
        rm -rf "${t:?}/dots"
        return 1
    fi
    { mkdir -p "$_test_cache" && rm -rf "${_test_cache:?}/dots-$sha" && cp -R "$t/dots" "$_test_cache/dots-$sha"; } 2>/dev/null || true
}
# A home of its own (dots-settings, and any program a test runs, writes there, not into yours: with the real one a
# test's screen settings started a revert timer that rewrote the real ~/.config/dots 15 s after the test). After
# _test_cache, which keeps the pinned dots in the real home's cache; git's identity carried over for tests that commit
# (its own name: many tests make $t/home themselves, and look at what's in it)
_real_home=${HOME:-}
mkdir -p "$t/.test-home"
[[ -n $_real_home && -f $_real_home/.gitconfig ]] && cp "$_real_home/.gitconfig" "$t/.test-home/.gitconfig"
export HOME=$t/.test-home
# Nor the machine's own boot update state (update-apps read the real /var/lib/auto-update)
export AUTO_UPDATE_DIR=${AUTO_UPDATE_DIR:-$t/no-auto-update-dir}
# caelestia_fetch <repo> <tag> <dir>: Caelestia's release, a shallow clone into the tests' shared cache, one test at a
# time (two fetching the same release at once each removed the other's half-made clone: both said it couldn't be fetched)
caelestia_fetch() {
    mkdir -p "${3%/*}" || return 1
    (
        flock 9
        [[ -f $3/CMakeLists.txt ]] && exit 0
        rm -rf "$3"
        timeout 120 git clone -q --depth 1 --branch "$2" "$1" "$3" 2>/dev/null || { rm -rf "$3"; exit 1; }
    ) 9>"$3.lock"
}

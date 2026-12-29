#!/usr/bin/env bash
# The screen recorder (caelestia record start: Ctrl+Alt+R, the quick settings' recorder) falls back to encoding on
# the CPU: AgrOS's config.json gives gpu-screen-recorder -fallback-cpu-encoding yes, as Caelestia's command reads it.
# Without it a machine with no hardware video encoder (a VM) only got "Recording failed". The real caelestia here,
# with a stand-in gpu-screen-recorder (recording nothing, as a started one): its args, and its stop moving the
# recording into Videos/Recordings
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v caelestia >/dev/null || skipped "caelestia-cli not installed: its recorder's command not checked"
# (2.0.0's: config.json, record.extraArgs; 1.x read cli.json)
cli=$(pacman -Q caelestia-cli 2>/dev/null) || cli=
[[ -z $cli ]] || (($(vercmp "${cli#* }" 2.0.0) >= 0)) ||
    { skipped "caelestia-cli ${cli#* }, before 2.0.0: its recorder's command not checked"; echo "ok caelestia-record"; exit 0; }
mkdir -p "$t/home/.config/caelestia" "$t/run" "$t/bin"
cp "$here/.config/caelestia/config.json" "$t/home/.config/caelestia/"
python3 -I - "$t/home/.config/caelestia/config.json" <<'P'
import json, sys
extra = json.load(open(sys.argv[1]))["record"]["extraArgs"]
assert isinstance(extra, list) and all(isinstance(a, str) for a in extra), extra
assert any(extra[i:i + 2] == ["-fallback-cpu-encoding", "yes"] for i in range(len(extra))), extra
P
cat >"$t/bin/gpu-screen-recorder" <<'F'
#!/usr/bin/env bash
# stand-in: records nothing, stays running until stopped (SIGINT, as the real one)
set -euo pipefail
echo "$*" >>"$RECLOG"
out=
while (($#)); do case $1 in -o) out=$2; shift 2;; *) shift;; esac; done
mkdir -p "$(dirname "$out")"; : >"$out"
trap 'exit 0' INT
while :; do sleep 1; done
F
chmod +x "$t/bin/gpu-screen-recorder"
export HOME=$t/home XDG_CONFIG_HOME=$t/home/.config XDG_STATE_HOME=$t/state XDG_RUNTIME_DIR=$t/run \
    XDG_VIDEOS_DIR=$t/home/Videos PATH=$t/bin:$PATH RECLOG=$t/rec.log
: >"$RECLOG"
caelestia record start -q || fail "caelestia record start failed"
[[ -s $RECLOG ]] || fail "no gpu-screen-recorder started"
args=$(cat "$RECLOG")
[[ $args == *"-fallback-cpu-encoding yes"* ]] || fail "the recorder not given config.json's fallback: $args"
[[ $args == *"-w screen"* && $args == *"-o $t/state/caelestia/record/recording.mp4"* ]] ||
    fail "the recorder not started on the screen, to Caelestia's recording path: $args"
# (a second start refused: one recording at a time)
rc=0; caelestia record start -q 2>/dev/null || rc=$?
[[ $rc -ne 0 && $(wc -l <"$RECLOG") == 1 ]] || fail "a second recording started (rc=$rc): $(cat "$RECLOG")"
# (stop: the recorder stopped, its recording moved into Videos/Recordings)
caelestia record stop -q || fail "caelestia record stop failed"
[[ $(find "$t/home/Videos/Recordings" -name 'recording_*.mp4' | wc -l) == 1 ]] ||
    fail "the recording not moved into Videos/Recordings: $(find "$t/home/Videos" 2>/dev/null)"
echo "ok caelestia-record"

#!/usr/bin/env bash
# ~/.config/uwsm/env.d/nvidia-vaapi.sh (sourced by sh at login) and its nvidia-screen, on a stand-in /sys and driver
# folder: VA-API on the NVIDIA card only when that card drives a connected screen (nvidia-screen --id: that card's PCI
# address, the desktop widgets' stats panel's) (a desktop on it, or a screen plugged into it); a laptop
# showing the desktop on its other GPU keeps VA-API there (the NVIDIA card left asleep); without NVIDIA's VA-API driver,
# nothing. Nothing of its own left in the session's environment. AV1 turned off in LibreWolf (AGROS_NO_AV1) only on a
# card before Ampere (PCI device id below 0x2200), which can't decode it
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
drm=$t/sys/class/drm
mkdir -p "$t/dri" "$t/bus/drivers/i915" "$t/bus/drivers/nvidia"
sed "s|/sys/class/drm|$drm|g" "$here/.local/bin/nvidia-screen" >"$t/nvidia-screen"; chmod +x "$t/nvidia-screen"
grep -q "$drm" "$t/nvidia-screen" || fail "the screen check not found in nvidia-screen"
sed -e "s|/usr/lib/dri|$t/dri|g" -e "s|/usr/lib/agros/bin/nvidia-screen|$t/nvidia-screen|g" -e "s|/sys/bus/pci/devices|$t/pci|g" \
    "$here/.config/uwsm/env.d/nvidia-vaapi.sh" >"$t/env.sh"
grep -q "$t/nvidia-screen" "$t/env.sh" || fail "nvidia-screen not called by its installed path in nvidia-vaapi.sh"
grep -q "$t/pci" "$t/env.sh" || fail "the card's PCI device id not read from /sys/bus/pci/devices in nvidia-vaapi.sh"
# LibreWolf's AV1 off only where that's set: not for every account (it was, for the owner's RTX 2060)
cfg=$here/.config/librewolf/librewolf/librewolf.overrides.cfg
grep -qx 'if (getenv("AGROS_NO_AV1")) defaultPref("media.av1.enabled", false);' "$cfg" &&
    ! grep -q '^defaultPref("media.av1.enabled"' "$cfg" || fail "LibreWolf's AV1 not turned off by AGROS_NO_AV1 alone"
if command -v shellcheck >/dev/null; then
    out=$(shellcheck -s sh "$here/.config/uwsm/env.d/nvidia-vaapi.sh" "$here/.local/bin/nvidia-screen") || fail "shellcheck: $out"
fi
# card <n> <driver> <connector> <status>: a GPU on that driver with one screen connector (its device: PCI address
# 0000:0<n>:00.0)
card() {
    mkdir -p "$t/pci/0000:0$1:00.0" "$drm/card$1" "$drm/card$1-$3"
    ln -sfn "$t/pci/0000:0$1:00.0" "$drm/card$1/device"
    ln -sfn "$t/bus/drivers/$2" "$drm/card$1/device/driver"
    echo "$4" >"$drm/card$1-$3/status"
}
# What the session gets: under sh (bash on Arch) and, when there, dash (a strict POSIX sh)
env_of() {
    local sh=$1
    # shellcheck disable=SC2016  # (expanded by that sh)
    env -u LIBVA_DRIVER_NAME -u NVD_BACKEND -u MOZ_DISABLE_RDD_SANDBOX -u AGROS_NO_AV1 "$sh" -c \
        '. "$1"; echo "${LIBVA_DRIVER_NAME-}|${NVD_BACKEND-}|${MOZ_DISABLE_RDD_SANDBOX-}|${_nv-}${_dev-}|${AGROS_NO_AV1-}"' _ "$t/env.sh"
}
shells=(sh)
if command -v dash >/dev/null; then shells+=(dash); else skipped "no dash here: the strict POSIX sh not checked"; fi
expect() {
    local s
    for s in "${shells[@]}"; do [[ $(env_of "$s") == "$1" ]] || fail "$2 ($s): $(env_of "$s")"; done
}
on="nvidia|direct|1||"
# A laptop: the built-in screen on the Intel GPU, nothing on the NVIDIA card's HDMI
card 1 i915 eDP-1 connected
card 2 nvidia HDMI-A-1 disconnected
touch "$t/dri/nvidia_drv_video.so"
expect "||||" "hybrid laptop on its iGPU: VA-API sent to the NVIDIA card"
# A screen plugged into the NVIDIA card's HDMI: it draws that one, VA-API on it
echo connected >"$drm/card2-HDMI-A-1/status"
expect "$on" "a screen on the NVIDIA card: VA-API not on it"
[[ $("$t/nvidia-screen" --id) == 0000:02:00.0 ]] || fail "nvidia-screen --id: $("$t/nvidia-screen" --id)"
# A desktop with only the NVIDIA card
rm -r "$drm"/card1 "$drm"/card1-*
card 0 nvidia DP-1 connected
echo disconnected >"$drm/card2-HDMI-A-1/status"
expect "$on" "NVIDIA-only desktop: VA-API not on it"
# AV1: off on a Turing card (an RTX 2060, 0x1f08), on with an Ampere one (an RTX 3070, 0x2484)
echo 0x1f08 >"$t/pci/0000:00:00.0/device"
expect "${on}1" "an RTX 2060: AV1 not turned off"
echo 0x2484 >"$t/pci/0000:00:00.0/device"
expect "$on" "an RTX 3070: AV1 turned off"
rm "$t/pci/0000:00:00.0/device"
# Its VA-API driver not installed: nothing set
rm "$t/dri/nvidia_drv_video.so"
expect "||||" "no NVIDIA VA-API driver, still set"
# No DRM connectors at all (the glob unmatched): nothing set, nothing printed
touch "$t/dri/nvidia_drv_video.so"; rm -r "${drm:?}"/*; mkdir -p "$drm"
[[ -z $(sh -c '. "$1"' _ "$t/env.sh" 2>&1) ]] || fail "messages with no connectors"
expect "||||" "no connectors, still set"
echo "ok nvidia-vaapi"

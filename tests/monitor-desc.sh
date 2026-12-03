#!/usr/bin/env bash
# Monitor rules name a screen by make and model only (no serial number in the repo): dots.monitor finds the connected
# screen whose description starts with it; one not connected keeps its rule as written
set -euo pipefail
# shellcheck source=lib.sh source-path=SCRIPTDIR
. "$(dirname "$0")/lib.sh"
command -v lua >/dev/null || { echo "skip monitor-desc (no lua)"; exit 0; }
out=$(cd "$here" && HOME=$t lua -e '
hl = { on = function() end, config = function() end, get_monitors = function() return { { name = "HDMI-A-1", description = "Samsung Electric Company C24F390 SERIAL1" } } end,
       monitor = function(r) io.write(r.output, "\n") end, bind = function() end,
       dsp = { exec_cmd = function() end } }
dots = { setting = function() end, settings = function() return {} end }
dofile(".config/caelestia/user/monitors.lua")
dots.monitor({ output = "desc:Samsung Electric Company C24F390" })
dots.monitor({ output = "desc:Samsung Electric Company C24F390" })
dots.monitor({ output = "desc:Other Make X" })')
grep -qx "desc:Samsung Electric Company C24F390 SERIAL1" <<<"$out" || { echo "FAIL: the connected screen wasn't matched: $out"; exit 1; }
# (two rules for one model, one screen: the second keeps its rule as written)
[[ $(grep -cx "desc:Samsung Electric Company C24F390" <<<"$out") == 1 ]] || { echo "FAIL: one screen taken by two rules: $out"; exit 1; }
grep -qx "desc:Other Make X" <<<"$out" || { echo "FAIL: a screen not connected lost its rule: $out"; exit 1; }
# This machine's screens file with a mistake in it: a config error, but any other screen (all of them, here) still
# gets a rule
mkdir -p "$t/.config/caelestia/user/hosts"
echo 'error("a mistake")' >"$t/.config/caelestia/user/hosts/$(cat /proc/sys/kernel/hostname).lua"
out=$(cd "$here" && HOME=$t lua -e '
package.path = os.getenv("HOME") .. "/.config/caelestia/?.lua;" .. package.path
hl = { on = function() end, config = function() end, get_monitors = function() return {} end, monitor = function(r) io.write("rule [", r.output, "]\n") end }
dots = { setting = function() end, settings = function() return {} end }
io.write(pcall(dofile, ".config/caelestia/user/monitors.lua") and "loaded\n" or "error\n")')
[[ $out == $'rule []\nerror' ]] || { echo "FAIL: a broken host file left screens without a rule: $out"; exit 1; }
# (dots.setting / dots.settings: hypr-user.lua's, with no Settings app changes)
# A screen with no rule of its own: its preferred resolution at its fastest rate there (not another resolution's
# faster one, not the preferred 60); one this machine's host file names: left to that rule; a VM's: the kernel's
# preferred mode (its window's size; Hyprland's own list is the one it had at connect), "preferred" without one, never
# a fixed rate (one rate there, 60 being its preferred 59.94)
echo 'dots.monitor({ output = "desc:Named One", mode = "1920x1080@60", position = "160x1080" })' >"$t/.config/caelestia/user/hosts/$(cat /proc/sys/kernel/hostname).lua"
# (a /sys of its own: CI runs in a VM, whose real Virtual-1 has its own size)
mkdir -p "$t/sys"
screens() { cd "$here" && SYSFS=$t/sys HOME=$t lua -e '
package.path = os.getenv("HOME") .. "/.config/caelestia/?.lua;" .. package.path
local modes = { { width = 1920, height = 1080, refresh_rate = 60.0, preferred = true },
                { width = 1920, height = 1080, refresh_rate = 143.98, preferred = false },
                { width = 2560, height = 1440, refresh_rate = 75.0, preferred = false },
                { width = 1280, height = 720, refresh_rate = 240.0, preferred = false } }
-- (Hyprland 0.57: a screen that is off listed only with { all = true })
local function listed(ms) return function(o)
    local r = {}
    for _, m in ipairs(ms) do if o and o.all or m.enabled ~= false then r[#r + 1] = m end end
    return r
end end
hl = { on = function() end, config = function() end, get_monitors = listed({ { name = "DP-1", description = "Fast One", available_modes = modes },
                                          { name = "DP-4", description = "Off One", available_modes = modes, enabled = false },
                                          { name = "DP-2", description = "Named One", available_modes = modes },
                                          { name = "Virtual-1", description = "", available_modes = {
                                              { width = 2258, height = 1359, refresh_rate = 59.94, preferred = true },
                                              { width = 2258, height = 1359, refresh_rate = 60.0, preferred = false },
                                              { width = 4096, height = 2160, refresh_rate = 60.0, preferred = false } } } }),
       monitor = function(r) io.write(r.output, " ", tostring(r.mode), "\n") end, bind = function() end,
       dsp = { exec_cmd = function() end } }
dots = { setting = function() end, settings = function() return {} end }
dofile(".config/caelestia/user/monitors.lua")'; }
out=$(screens)
grep -qx "DP-1 1920x1080@143.98" <<<"$out" || fail "a screen with no rule of its own not at its fastest rate: $out"
grep -qx "DP-4 1920x1080@143.98" <<<"$out" || fail "a screen that's off got no rule (back on: not at its fastest rate): $out"
grep -qx "desc:Named One 1920x1080@60" <<<"$out" && ! grep -q "^DP-2 " <<<"$out" || fail "a screen the host file names got another rule: $out"
[[ $(grep "^Virtual-1 " <<<"$out") == "Virtual-1 preferred" ]] ||
    fail "a VM's screen with no mode from the kernel not left at preferred: $out"
mkdir -p "$t/sys/class/drm/card0-Virtual-1"; printf '1594x884\n4096x2160\n' >"$t/sys/class/drm/card0-Virtual-1/modes"
[[ $(screens | grep "^Virtual-1 ") == "Virtual-1 1594x884" ]] ||
    fail "a VM's screen not at the kernel's preferred mode (its window's size): $(screens)"
# The Settings app's Screens page (screens.<description>.<field>): over the rule that applied, what's left empty kept
# (the fastest rate here, also over a mode the screen doesn't have); the main screen at 0x0 and the others to its right;
# never every screen off. EXTRA: more screens: one off but listed (with all), one the host file places, one with no
# description (its settings by its name)
settings() { cd "$here" && HOME=$t XDG_RUNTIME_DIR=$t EXTRA=${1:-} lua -e '
package.path = os.getenv("HOME") .. "/.config/caelestia/?.lua;" .. package.path
local mine = { ["screens.Fast One.scale"] = "1.5", ["screens.Fast One.enabled"] = false, ["screens.main"] = "Other One",
               ["screens.Other One.enabled"] = false, ["screens.Other One.mode"] = 7,
               ["screens.Fast One.mode"] = "3840x2160@60.00", ["screens.Off One.mode"] = "1920x1080@60.00",
               ["screens.Off One.scale"] = "0", ["screens.Off One.position"] = "left of it",
               ["screens.DP-5.scale"] = "1.25", ["screens.DP-5.enabled"] = false, ["screens.Other One.hdr"] = "on", ["screens.Other One.brightness"] = "300",
               ["screens.Other One.saturation"] = "120", ["screens.Other One.black"] = "0.05",
               ["screens.Other One.peak"] = os.getenv("WHITE"), ["screens.Other One.floor"] = os.getenv("FLOOR"),
               ["screens.Other One.gamma"] = os.getenv("GAMMA"), ["screens.Other One.wideness"] = os.getenv("WIDE"),
               ["screens.Other One.tone"] = os.getenv("TONE"),
               ["screens.Fast One.hdr"] = "", ["screens.Fast One.peak"] = os.getenv("FAST_WHITE") }
local list = { { name = "DP-1", id = 0, description = "Fast One", available_modes = {
                   { width = 1920, height = 1080, refresh_rate = 60.0, preferred = true },
                   { width = 1920, height = 1080, refresh_rate = 143.98 } } },
               { name = "DP-3", id = 1, description = "Other One", available_modes = {}, active_workspace = { id = 4 } } }
if os.getenv("EXTRA") ~= "" then
    list[#list + 1] = { name = "DP-4", description = "Off One", enabled = false, available_modes = {
                          { width = 1920, height = 1080, refresh_rate = 60.0, preferred = true } } }
    list[#list + 1] = { name = "DP-2", description = "Named One", available_modes = {} }
    list[#list + 1] = { name = "DP-5", description = "", available_modes = {} }
end
hl = { on = function() end, config = function(c)
           if c.render then io.write("eotf ", tostring(c.render.cm_sdr_eotf), "\n") end
           if c.decoration then io.write("shader ", c.decoration.screen_shader, "\n") end
       end,
       -- (HDRWIN: a game started in HDR shown on the HDR screen)
       get_windows = function() return os.getenv("HDRWIN") and { { address = "0x1", workspace = { id = 4 }, tags = { "game", "hdr" } } } or {} end,
       get_monitors = function(o)  -- (Hyprland 0.57: a screen that is off listed only with { all = true })
           local r = {}
           for _, m in ipairs(list) do if o and o.all or m.enabled ~= false then r[#r + 1] = m end end
           return r
       end,
       monitor = function(r)
           io.write(r.output, " ", tostring(r.mode), " ", tostring(r.scale), " ", tostring(r.position), " ",
                    tostring(r.disabled), "\n")
           if r.cm then io.write("cm ", r.output, " ", r.cm, " ", tostring(r.bitdepth), " ", tostring(r.sdr_eotf), " ", tostring(r.sdr_min_luminance), " ", tostring(r.sdr_max_luminance), " ", tostring(r.sdrsaturation), "\n") end
           if r.max_luminance or r.min_luminance then io.write("can ", r.output, " ", tostring(r.max_luminance), " ", tostring(r.min_luminance), "\n") end
           if not r.cm and r.sdr_eotf then io.write("sdr ", r.output, " ", r.sdr_eotf, " ", tostring(r.sdr_min_luminance), "\n") end
       end, bind = function() end, dsp = { exec_cmd = function() end } }
dots = { setting = function(k) return mine[k] end, settings = function() return mine end }
dofile(".config/caelestia/user/monitors.lua")'; }
out=$(settings)
grep -qx "desc:Fast One 1920x1080@143.98 1.5 auto-right true" <<<"$out" ||
    fail "a screen's settings not over its rule (fastest rate kept, scale, to the main one's right, off): $out"
# (a mode that isn't text, from a hand edit: left out; the second screen off would be every screen: it stays on)
grep -qx "desc:Other One preferred auto 0x0 nil" <<<"$out" || fail "the main screen not at 0x0, or every screen off: $out"
# (HDR always: 10-bit, HDR colour, SDR as an SDR screen shows it, its white as set, its black true black whatever an
# older black level saved says; Automatic, empty: Hyprland's own, no colour mode set)
grep -qx "cm desc:Other One hdr 10 gamma22 0 300 1.2" <<<"$out" && ! grep -q "^cm desc:Fast One" <<<"$out" || fail "HDR not as set: $out"
# (and every app's SDR picture decoded as gamma 2.2: Hyprland's global decode, gamma22force, Chromium's and Firefox's
# "sRGB" too; the SDR screen beside it following that curve out, its picture as before. Its gamma set to sRGB: neither)
grep -qx "eotf gamma22force" <<<"$out" && grep -qx "sdr desc:Fast One gamma22 0" <<<"$out" ||
    fail "the desktop's SDR picture in HDR not decoded as gamma 2.2, or the SDR screen not following: $(grep -E '^(eotf|sdr) ' <<<"$out")"
out=$(GAMMA=srgb settings)
grep -qx "eotf default" <<<"$out" && ! grep -q "^sdr " <<<"$out" || fail "gamma 2.2 forced with the HDR screen's gamma set to sRGB: $(grep -E '^(eotf|sdr) ' <<<"$out")"
grep -qx "shader " <<<"$out" || fail "a gamma shader set with the HDR screen's gamma set to sRGB: $(grep '^shader' <<<"$out")"
# (a gamma steeper than 2.2: decoded as 2.2, a screen shader taking it on from there, for that screen alone (its id)
# below its white; none while a window started in HDR is shown on it)
out=$(GAMMA=2.5 settings)
sh=$(sed -n 's/^shader //p' <<<"$out")
grep -qx "eotf gamma22force" <<<"$out" && [[ $sh == "$t"/agros-hdr-gamma-*.frag ]] &&
    grep -qxF '    if (wl_output == 1) { k = 1.136364; w = 300.0; m = mat3(0.627404, 0.069097, 0.016391, 0.329283, 0.919540, 0.088013, 0.043313, 0.011362, 0.895595); }' "$sh" &&
    [[ $(grep -c 'wl_output ==' "$sh") == 1 ]] ||
    fail "gamma 2.5 not a screen shader on the HDR screen alone: $out $(cat "$sh" 2>/dev/null)"
[[ $(HDRWIN=1 GAMMA=2.5 settings | sed -n 's/^shader //p') == "" ]] || fail "the gamma shader over a game started in HDR"
# (colour wideness: sRGB's primaries moved that far toward the screen's own, its EDID's (here BT.2020's own red, green
# and blue, so 100% is BT.2020 itself: no conversion left), gamma as it was; neither set: no shader)
edid() { mkdir -p "$t/sys/class/drm/card0-DP-3"; python3 -c '
import sys
b = bytearray(128)
def put(i, lo_byte, shift, v):
    n = round(v * 1024); b[i] = n >> 2; b[lo_byte] |= (n & 3) << shift
for i, lo, sh, v in ((27, 25, 6, .708), (28, 25, 4, .292), (29, 25, 2, .170), (30, 25, 0, .797),
                     (31, 26, 6, .131), (32, 26, 4, .046), (33, 26, 2, .3127), (34, 26, 0, .3290)):
    put(i, lo, sh, v)
sys.stdout.buffer.write(bytes(b))' >"$t/sys/class/drm/card0-DP-3/edid"; }
edid
sh=$(SYSFS=$t/sys WIDE=100 settings | sed -n 's/^shader //p')
grep -qF 'k = 1.000000; w = 300.0; m = mat3(1.00' "$sh" || fail "100% colour wideness not the screen's own primaries: $(grep wl_output "$sh" 2>/dev/null)"
[[ $(SYSFS=$t/sys settings | sed -n 's/^shader //p') == "" ]] || fail "a shader with neither a steeper gamma nor colour wideness"
# (tone points: from black to white through them, each with its slope (between its two sides'); ones that aren't
# levels rising: none)
sh=$(TONE=128:102,204:204 settings | sed -n 's/^shader //p')
grep -qF 'k = 1.000000; w = 300.0; m = mat3(0.627404, 0.069097, 0.016391, 0.329283, 0.919540, 0.088013, 0.043313, 0.011362, 0.895595); tn = 4; tx[0] = 0.000000; ty[0] = 0.000000; tm[0] = 0.796875; tx[1] = 0.501961; ty[1] = 0.400000; tm[1] = 1.000000; tx[2] = 0.800000; ty[2] = 0.800000; tm[2] = 1.146067; tx[3] = 1.000000; ty[3] = 1.000000; tm[3] = 1.000000; }' "$sh" ||
    fail "tone points not the shader's: $(grep wl_output "$sh" 2>/dev/null)"
for bad in 128:102,120:110 128:128,204:100 0:0 128:300 128-102 1:1,2:2,3:3,4:4,5:5,6:6,7:7; do
    [[ $(TONE=$bad settings | sed -n 's/^shader //p') == "" ]] || fail "tone points taken that aren't levels rising: $bad"
done
out=$(settings)
# (what the screen can show, calibrated: its peak and its darkest to Hyprland, whole nits for the peak; not calibrated,
# none: its EDID's. On a screen whose HDR is Automatic too: a game's HDR uses them)
grep -q "^can " <<<"$out" && fail "a peak or black level set for a screen never calibrated: $out"
out=$(WHITE=931.4 FLOOR=0.004 FAST_WHITE=600 settings)
grep -qx "can desc:Other One 931 0.004" <<<"$out" || fail "the calibrated peak and black level not set: $(grep '^can' <<<"$out")"
grep -qx "can desc:Fast One 600 nil" <<<"$out" || fail "a calibrated peak not set on a screen whose HDR is Automatic: $(grep '^can' <<<"$out")"
out=$(WHITE=20 FLOOR=0 settings)
grep -q "^can " <<<"$out" && fail "a peak too low to be one, or no black level, set: $(grep '^can' <<<"$out")"
out=$(settings)
out=$(settings 1)
# (and a scale and position from a hand edit that Hyprland can't take left out: the rule that applied, to the main's right)
grep -qx "desc:Off One 1920x1080@60.00 auto auto-right nil" <<<"$out" ||
    fail "a screen that's off but listed lost its settings, or got a scale or position that isn't one: $out"
grep -qE "^desc:( |$)" <<<"$out" && fail "a screen with no description got a desc: rule matching every screen: $out"
# (one with no description, a VM's: its settings by its connector's name, as the Settings app keys them)
grep -qx "DP-5 preferred 1.25 auto-right true" <<<"$out" || fail "a screen with no description lost its settings: $out"
# (the host file's position kept, not moved to the main one's right)
grep -q "^desc:Named One .* auto-right" <<<"$out" && fail "the host file's position dropped for the main one's right: $out"
# The lid and the Settings app's "On" agree (one place decides): docked, lid shut, the other screen turned off stays on
# (both were dark), whether the lid closed before the load or after; the lid opened, a panel turned off in the Settings
# app stays off. lid: the lid at the load; the rules after the load (or the switch) as "<output> <disabled>"
lid() { cd "$here" && HOME=$t LID=$1 SETS=$2 MAIN=${3:-} REV=${4:-} lua -e '
package.path = os.getenv("HOME") .. "/.config/caelestia/?.lua;" .. package.path
local real = io.popen
io.popen = function(c)
    if c:find("lid", 1, true) then return { read = function() return "state:      " .. os.getenv("LID") end, close = function() end } end
    return real(c)
end
local mine = {}
for k in os.getenv("SETS"):gmatch("[^,]+") do mine["screens." .. k .. ".enabled"] = false end
if os.getenv("MAIN") ~= "" then mine["screens.main"] = os.getenv("MAIN") end
local log = {}
local list = { { name = "eDP-1", description = "Panel" }, { name = "DP-1", description = "Ext" } }
-- (a third screen already off: Hyprland lists it only with all)
if mine["screens.Dark.enabled"] == false then list[3] = { name = "DP-2", description = "Dark", enabled = false } end
if os.getenv("REV") ~= "" then list = { list[3] or list[2], list[3] and list[2] or list[1], list[3] and list[1] } end
hl = { on = function() end, config = function() end, get_monitors = function(o)
           local r = {}
           for _, m in ipairs(list) do if o and o.all or m.enabled ~= false then r[#r + 1] = m end end
           return r
       end,
       monitor = function(r) log[#log + 1] = r.output .. " " .. tostring(r.disabled) end, bind = function() end,
       dsp = { exec_cmd = function() end } }
dots = { setting = function(k) return mine[k] end, settings = function() return mine end }
dofile(".config/caelestia/user/monitors.lua")
io.write(table.concat(log, "\n"), "\n--\n"); log = {}
dots.lid(os.getenv("LID") == "open")
io.write(table.concat(log, "\n"), "\n")'; }
# (the screen's rules by its name and its description: the last one says)
last() { grep -E "^(DP-1|desc:Ext) " <<<"$1" | tail -1; }
out=$(lid open Ext)
[[ $(last "${out%%--*}") == "desc:Ext true" && $(last "${out#*--}") == "desc:Ext false" ]] ||
    fail "the lid closed with the other screen turned off: that one not on again: $out"
out=$(lid closed Ext)
grep -qE "^(DP-1|desc:Ext) true" <<<"${out%%--*}" && fail "lid shut at the load: the other screen turned off too: $out"
grep -q "^eDP-1 true" <<<"${out%%--*}" || fail "lid shut at the load: the panel not off: $out"
out=$(lid closed Panel)
grep -qE "^(eDP-1|desc:Panel) false" <<<"${out#*--}" && fail "the lid opened: a panel turned off in the Settings app on again: $out"
out=$(lid closed "")
grep -q "^eDP-1 false" <<<"${out#*--}" || fail "the lid opened: the panel not on again: $out"
# (a laptop panel the host file turns off: the lid shut and opened again leaves it off)
h=$t/.config/caelestia/user/hosts/$(cat /proc/sys/kernel/hostname).lua
cp "$h" "$t/host.lua" && echo 'dots.monitor({ output = "desc:Panel", disabled = true })' >"$h"
out=$(lid closed "")
grep -qE "^(eDP-1|desc:Panel) false" <<<"${out#*--}" && fail "the lid opened: a panel the host file turns off on again: $out"
mv "$t/host.lua" "$h"
# Every screen set off (one listed only with all): the one left on is the main one, else the laptop's panel, whatever
# order Hyprland lists them in
for rev in "" 1; do
    out=$(lid open Panel,Ext,Dark "" "$rev")
    [[ $(grep -cE "^desc:(Ext|Dark) true" <<<"${out%%--*}") == 2 ]] && ! grep -q "^desc:Panel true" <<<"${out%%--*}" ||
        fail "every screen off: not the panel kept on (order ${rev:-as listed}): $out"
    out=$(lid open Panel,Ext,Dark Ext "$rev")
    grep -q "^desc:Panel true" <<<"${out%%--*}" && ! grep -q "^desc:Ext true" <<<"${out%%--*}" ||
        fail "every screen off: not the main one kept on (order ${rev:-as listed}): $out"
done
# The screens' sizes and turns written for the shutdown splash (agros-boot's shutdown-splash): a line each, width
# height transform, once Hyprland has applied the rules (its start, a reload); not written again when unchanged
rm -rf "$t/.config/caelestia/user/hosts"  # (the broken host file above, out of the way)
out=$(cd "$here" && HOME=$t lua -e '
local on = {}
hl = { config = function() end, on = function(e, f) on[e] = f end, monitor = function() end, bind = function() end, dsp = { exec_cmd = function() end },
       get_monitors = function() return { { name = "HDMI-A-1", description = "S", width = 1920, height = 1080, transform = 3 },
                                         { name = "DP-1", description = "M", width = 2560, height = 1440, transform = 0 } } end }
dots = { setting = function() end, settings = function() return {} end }
dofile(".config/caelestia/user/monitors.lua")
io.write(on["hyprland.start"] and on["config.reloaded"] and "hooked\n" or "not hooked\n")
on["config.reloaded"]()')
[[ $out == hooked ]] || fail "the screens file not written at Hyprland's start and reloads: $out"
[[ $(cat "$t/.local/state/agros/screens" 2>/dev/null) == $'1920 1080 3\n2560 1440 0' ]] ||
    fail "the screens file not as the desktop has them: $(cat "$t/.local/state/agros/screens" 2>&1)"
touch -d 2000-01-01 "$t/.local/state/agros/screens"
(cd "$here" && HOME=$t lua -e '
local on = {}
hl = { config = function() end, on = function(e, f) on[e] = f end, monitor = function() end, bind = function() end, dsp = { exec_cmd = function() end },
       get_monitors = function() return { { name = "HDMI-A-1", description = "S", width = 1920, height = 1080, transform = 3 },
                                         { name = "DP-1", description = "M", width = 2560, height = 1440, transform = 0 } } end }
dots = { setting = function() end, settings = function() return {} end }
dofile(".config/caelestia/user/monitors.lua")
on["config.reloaded"]()')
[[ $(stat -c %Y "$t/.local/state/agros/screens") -lt 1000000000 ]] || fail "the screens file written again, unchanged"
echo "ok monitor-desc"

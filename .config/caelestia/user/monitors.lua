-- Screens: layout, refresh rates and colours.
-- Rules for one machine's own screens live in user/hosts/<hostname>.lua; any other screen gets its own resolution at
-- its fastest refresh rate.

-- A rule's "desc:<make and model>" (no serial number in the repo) names the connected screen whose description starts
-- with it: its full description, serial included. Screens come and go with a config reload (workspaces.lua), so this
-- runs again then
local taken, named = {}, {}
function dots.monitor(rule)
    local prefix = (rule.output or ""):match("^desc:(.+)$")
    -- (all: a screen that's off too, so its rule is there when it's turned on)
    for _, m in ipairs(prefix and hl.get_monitors({ all = true }) or {}) do
        -- (two screens of one model: each rule gets the next one)
        if (m.description or ""):sub(1, #prefix) == prefix and not taken[m.description] then
            taken[m.description] = true
            rule.output = "desc:" .. m.description
            break
        end
    end
    named[rule.output or ""] = rule  -- (its fields: the lid's rule for a panel starts from them)
    hl.monitor(rule)
end

-- Any other monitor: to the right of the others. Never above or left ("auto-center-up" over a laptop panel): that's
-- negative coordinates, and Proton (Wine) games under XWayland then aim the mouse somewhere else than the pointer.
-- Set before the host file (a screen's own rule wins over this one whatever the order), so a mistake in that file (it
-- stops the rest of this one) still leaves every screen on
dots.monitor({ output = "", mode = "preferred", position = "auto", scale = "auto" })
-- A VM's screen (Virtual-1...): 1, as it has no physical size for "auto" to go by (it took 2 in VMware). Its size the
-- kernel's preferred mode, not Hyprland's "preferred": Hyprland reads a screen's modes once, when it connects, so after
-- the VM's window was resized it kept the old size (vm-screen-follow reloads when the kernel's changes)
for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
    if m.name:match("^Virtual%-%d+$") then
        -- (SYSFS: another /sys, for tests/monitor-desc.sh)
        local p = io.popen("head -qn1 " .. (os.getenv("SYSFS") or "/sys") .. "/class/drm/card*-" .. m.name .. "/modes 2>/dev/null")
        local mode = p and p:read("l")
        if p then p:close() end
        dots.monitor({ output = m.name, mode = mode or "preferred", position = "auto", scale = 1 })
    end
end

-- This machine's own screens (user/hosts/<hostname>.lua), if it has a file. Not under pcall: a mistake in it shows as
-- a config error
local f = io.open("/proc/sys/kernel/hostname")
local host = f and f:read("l") or ""
if f then f:close() end
local host_file = os.getenv("HOME") .. "/.config/caelestia/user/hosts/" .. host .. ".lua"
local exists = host ~= "" and io.open(host_file)
if exists then
    exists:close()
    -- require when it can: Hyprland watches files loaded that way, so saving it reloads like the other user/ files. Not
    -- for a hostname with a dot (terra.lan), which require would read as a folder
    if host:find(".", 1, true) then dofile(host_file) else require("user.hosts." .. host) end
end

-- Any other screen connected: its own resolution (its preferred mode's) at the fastest refresh rate it has there, as the
-- kernel console and the login screen take it (screenmode.py). "preferred" keeps that mode's own rate, 60 on many
-- 144 Hz screens, and the screen would resync at login. A rule of its own by name (screens plugged in later get theirs
-- with the config reload workspaces.lua does); after the host file, so its screens keep their rules. Only when there is
-- a faster one: else "preferred" stays, which a VM's screen needs to follow its window (vm-screen-follow)
for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
    local preferred, best
    for _, md in ipairs(m.available_modes or {}) do
        if md.preferred then preferred = md; break end
    end
    if preferred and not named[m.name] and not named["desc:" .. (m.description or "")] then
        best = preferred
        for _, md in ipairs(m.available_modes) do
            -- (more than a rounding apart: 60.00 and 59.94 are one rate)
            if md.width == best.width and md.height == best.height and md.refresh_rate > best.refresh_rate + 0.5 then best = md end
        end
    end
    if best and best ~= preferred then
        named[m.name] = { mode = string.format("%dx%d@%.2f", best.width, best.height, best.refresh_rate),
                          position = "auto", scale = "auto" }
        hl.monitor({ output = m.name, mode = named[m.name].mode, position = "auto", scale = "auto" })
    end
end

-- Screens set in the Settings app (Screens page), by their full description (make, model and serial), or by their
-- connector's name for a screen with none (a VM's, with no EDID: Virtual-1), as the Settings app and workspaces.lua name
-- them: screens.<description>.mode ("1920x1080@143.98"), .scale ("1.5"), .position ("1920x0"), .transform ("1": turned
-- 90°), .enabled, .hdr ("on": always), .brightness, .gamma, .saturation, .tone (with HDR always), .peak, .floor (what
-- the screen can show, as calibrated); each one left
-- empty keeps the rule above (the host file's, the fastest refresh rate). screens.main: that one at 0x0 (the first
-- screen: workspaces 1-10), the others to its right unless given a position (here, or by the host file). After the
-- rules above, so these win, and before the lid's, which starts from them
local mine, main = {}, dots.setting("screens.main") or ""
local function id(m) return (m.description or "") ~= "" and m.description or m.name end
-- (its rule's output: by description where it has one, so it follows the screen to another connector)
local function rule_output(m) return (m.description or "") ~= "" and "desc:" .. m.description or m.name end
for key, value in pairs(dots.settings("screens.")) do
    local desc, field = key:match("^screens%.(.+)%.(%a+)$")
    if desc then
        mine[desc] = mine[desc] or {}
        mine[desc][field] = value
    end
end

-- Laptop lid closed with another screen connected: the laptop's own panel (eDP, LVDS or DSI) off, as logind leaves it
-- on then (docked: it doesn't suspend), with workspaces on a dark panel and the pointer wandering onto it. Off by a rule
-- like the ones here: its windows go to the other screen's empty workspaces, and come back when the lid opens
-- (workspaces.lua, as for any screen unplugged). Closed with no other screen: left to logind (it suspends). output:
-- only to try it on a screen that isn't a panel
local function lid_closed()
    local p = io.popen("cat /proc/acpi/button/lid/*/state 2>/dev/null")
    local state = p and p:read("a") or ""
    if p then p:close() end
    return state:find("closed", 1, true) ~= nil
end
local function is_panel(m, output)
    if output then return m.name == output end
    return m.name:match("^eDP") or m.name:match("^LVDS") or m.name:match("^DSI")
end
-- Which screens are off, the one place that decides it, for the Settings app's rules and the lid's alike: the panels a
-- closed lid turns off (lid), and the screens the Settings app has off (set), never the last one left showing (a
-- panel under a closed lid isn't showing: docked, lid shut, the other screen turned off left both dark; the lid opened,
-- a panel turned off in the Settings app stays off)
local function screens_off(closed, output)
    local list, lid, set, others = {}, {}, {}, false
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if m.name ~= "FALLBACK" then  -- (Hyprland's stand-in with no screen at all)
            list[#list + 1] = m
            others = others or not is_panel(m, output)
        end
    end
    local left, wanted = {}, 0  -- (the screens the lid leaves; how many of them the Settings app has off)
    for _, m in ipairs(list) do
        if closed and others and is_panel(m, output) then
            lid[m.name] = true
        else
            left[#left + 1] = m
            if (mine[id(m)] or {}).enabled == false then wanted = wanted + 1 end
        end
    end
    -- Every one left set off: one stays on, the same one whatever order Hyprland lists them in: the main screen, else
    -- the laptop's panel, else the first by name
    local keep
    if wanted > 0 and wanted == #left then
        table.sort(left, function(a, b) return a.name < b.name end)
        for _, m in ipairs(left) do
            if main ~= "" and id(m) == main then keep = m; break end
            if not keep and is_panel(m) then keep = m end
        end
        keep = keep or left[1]
    end
    for _, m in ipairs(left) do
        if m ~= keep and (mine[id(m)] or {}).enabled == false then set[m.name] = true end
    end
    return lid, set
end

-- The pointer between screens (crossing.lua): a gap between them in Hyprland's layout, wider than the
-- pointer's picture, so Hyprland never takes the pointer across by itself at the same pixel row, drawing it there for a
-- frame before crossing.lua puts it at its height (it flickered), nor draws its picture on the next screen at that row
-- as it nears the edge: crossing.lua takes it over the gap, as LittleBigMouse does. Only when every screen showing has
-- its position from the Settings app (dragged into place there, where they're shown touching, as saved): each screen
-- one gap past the screens it touches before it (crossing.lua goes over one, not two: counting every screen edge
-- before it put two between screens beside a third one's edge)
dots.screen_gap, dots.screen_seam = 0, 0
local gapped = {}
do
    local desk = {}
    for _, m in ipairs(hl.get_monitors() or {}) do
        local s = mine[id(m)] or {}
        local x, y = (type(s.position) == "string" and s.position or ""):match("^(%d+)x(%d+)$")
        if not x then desk = {}; break end
        -- (its size as this load sets it: a new mode, scale or rotation from the Settings app, else as it is)
        local w, h = (type(s.mode) == "string" and s.mode or ""):match("^(%d+)x(%d+)")
        w, h = tonumber(w) or m.width, tonumber(h) or m.height
        local sc, t = tonumber(s.scale) or m.scale or 1, tonumber(s.transform) or m.transform or 0
        w, h = w / sc, h / sc
        if t % 2 == 1 then w, h = h, w end
        desk[#desk + 1] = { name = m.name, x = tonumber(x), y = tonumber(y), w = w, h = h }
    end
    if #desk > 1 then
        dots.screen_gap, dots.screen_seam = 64, 64
        -- Each axis on its own, in order along it: a screen one gap past every screen it touches before it (its edge
        -- on this one's start, the two side by side across), and never less far than any other screen before it in that
        -- row, so none closes on one, whatever order Hyprland lists them in. Side by side across as they were, or as
        -- the first axis moved them (corners too): two that met at a corner only were slid over each other
        local function axis(p, s, q, t)
            table.sort(desk, function(a, b) return a[p] < b[p] end)
            for i, b in ipairs(desk) do
                local m = 0
                for j = 1, i - 1 do
                    local a = desk[j]
                    local aq, bq = a[q] + (a["d" .. q] or 0), b[q] + (b["d" .. q] or 0)
                    if a[p] + a[s] <= b[p] + 1 and (a[q] < b[q] + b[t] and a[q] + a[t] > b[q] or aq <= bq + b[t] and aq + a[t] >= bq) then
                        m = math.max(m, a["d" .. p] + (math.abs(a[p] + a[s] - b[p]) <= 1 and 64 or 0))
                    end
                end
                b["d" .. p] = m
            end
        end
        axis("x", "w", "y", "h")
        axis("y", "h", "x", "w")
        for _, d in ipairs(desk) do
            gapped[d.name] = string.format("%dx%d", d.x + d.dx, d.y + d.dy)
        end
        -- The widest seam it left between two screens that touched (crossing.lua goes over up to it): one gap where it
        -- can, wider where two rows meeting one screen differ (a wide screen over two, both beside a tall one)
        for _, a in ipairs(desk) do
            for _, b in ipairs(desk) do
                for _, k in ipairs({ { "x", "w", "y", "h" }, { "y", "h", "x", "w" } }) do
                    local p, s, q, t = k[1], k[2], k[3], k[4]
                    if math.abs(a[p] + a[s] - b[p]) <= 1 and a[q] < b[q] + b[t] and a[q] + a[t] > b[q] then
                        dots.screen_seam = math.max(dots.screen_seam, b["d" .. p] - a["d" .. p])
                    end
                end
            end
        end
    end
end


local off = {}  -- (the screens this load or the lid turned off: name to its rule's output (desc: or its name), or false)
local kept = {}  -- (the screens the host file's own rule keeps off: the lid's to neither turn off nor on)
local lid_at_load = lid_closed()  -- (read once: it runs a shell)
local _, set_off = screens_off(lid_at_load)
-- The desktop's SDR picture in HDR decoded as gamma 2.2 (its .gamma, 2.2 unless "srgb"), every app's: Hyprland decodes
-- SDR windows by its global render.cm_sdr_eotf alone (Renderer.cpp's getCMSettings), not a screen's sdr_eotf (that's
-- only a screen's own output curve in SDR), and its default is sRGB's piecewise curve, whose toe lifts the darks 3-4x
-- over gamma 2.2 (10/255 at 250 nits: 0.76 nits against 0.2): blacks grey, no contrast, where games, sending HDR
-- themselves, were right. gamma22force, not gamma22: Chromium, Electron and Firefox windows say they're sRGB, and only
-- it decodes those as 2.2 too. The SDR screens beside it then put out the same curve (sdr_eotf "gamma22", named: "auto"
-- read the global as it was before the reload), so their picture stays as it was, passed through; and their
-- sdr_min_luminance set (unused on an SDR screen) so Hyprland applies that at a reload at all: its rule comparison
-- leaves sdr_eotf out, and the curve stayed sRGB under apps decoded as 2.2, their darks crushed, till a relogin.
-- shortcut: Hyprland's own colours (borders, shadows, title bars) and captures (screenshots, previews) stay sRGB, a few
-- levels off in dark greys; one curve for every HDR screen. Upgrade when Hyprland takes a curve per screen
local gamma22 = false
for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
    local s = mine[id(m)] or {}
    gamma22 = gamma22 or s.hdr == "on" and s.gamma ~= "srgb" and not set_off[m.name]
end
hl.config({ render = { cm_sdr_eotf = gamma22 and "gamma22force" or "default" } })
local steep = {}  -- (the HDR screens whose SDR picture the shader below takes on: name to its gamma exponent over 2.2,
-- its colour wideness, its white, its tone points)
-- A screen's .tone ("110:110,177:165,228:217": pairs of levels of 255, the grey its SDR mode shows as bright as its HDR
-- mode shows the second, each a share of that mode's white: found by eye, a grey matched to fine black and white
-- lines, whose mean no screen can change) as the shader's points: from black to white through them, each with the
-- slope a monotone cubic takes there (Fritsch-Carlson: no overshoot between two); nil when it isn't that (up to 6
-- pairs, each above the one before)
local function tone_points(text)
    if type(text) ~= "string" or text == "" or ("," .. text):gsub(",%d+:%d+", "") ~= "" then return nil end
    local x, y = { 0 }, { 0 }
    for from, to in text:gmatch("(%d+):(%d+)") do
        local a, b = tonumber(from) / 255, tonumber(to) / 255
        if a <= x[#x] or b <= y[#y] or a >= 1 or b >= 1 or #x > 6 then return nil end
        x[#x + 1], y[#y + 1] = a, b
    end
    x[#x + 1], y[#y + 1] = 1, 1
    local d, out = {}, { string.format(" tn = %d;", #x) }
    for i = 1, #x - 1 do d[i] = (y[i + 1] - y[i]) / (x[i + 1] - x[i]) end
    for i = 1, #x do
        local slope = i == 1 and d[1] or i == #x and d[#d] or 2 * d[i - 1] * d[i] / (d[i - 1] + d[i])
        out[#out + 1] = string.format(" tx[%d] = %.6f; ty[%d] = %.6f; tm[%d] = %.6f;", i - 1, x[i], i - 1, y[i], i - 1, slope)
    end
    return table.concat(out)
end
for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
    -- (no description: by its name, never a desc: rule with none, which would match every screen)
    local s = mine[id(m)] or {}
    local applied = named[rule_output(m)] or named[m.name] or {}
    -- (text, or not set: anything else, from a hand edit of settings.json, is left out; a mode the screen doesn't
    -- have, gone with a firmware or cable change, too: the rule that applied stays)
    local mode = type(s.mode) == "string" and s.mode ~= "" and s.mode or nil
    if mode then
        local found = false
        for _, md in ipairs(type(m.available_modes) == "table" and m.available_modes or {}) do
            found = found or string.format("%dx%d@%.2f", md.width, md.height, md.refresh_rate) == mode
        end
        mode = found and mode or nil
    end
    -- (the same for a position not in the Settings app's form, WxH, and a scale far outside its list: settings.lua has
    -- the screens' as saved in settings.json, a hand edit unchecked, and a rule Hyprland can't read is a config error
    -- here, before the lid's switch below)
    local position = type(s.position) == "string" and s.position:match("^%d+x%d+$") or nil
    local scale = tonumber(s.scale)
    scale = scale and scale >= 0.5 and scale <= 4 and scale or nil
    -- (rotation: 0 as it stands, 1 90°, 2 upside down, 3 270°, as Hyprland numbers them)
    local transform = tonumber(s.transform)
    transform = transform and transform >= 0 and transform <= 3 and math.floor(transform) == transform and transform or nil
    -- HDR always ("on": the Settings app offers it on a screen that takes it): 10-bit, the desktop's SDR picture shown
    -- in it as the Settings app's HDR rows set it: its white at .brightness nits (250; the screen's own brightness is
    -- locked in HDR), its black at none (true black: Hyprland's own 0.2 nits, and any other floor, left every black on
    -- the desktop grey), .gamma "srgb" or 2.2 (Hyprland's sRGB curve lifted the darks), .saturation in % (100). Else
    -- Hyprland's own: SDR, switched to HDR while a fullscreen game or video in HDR asks (render.cm_auto_hdr)
    local hdr = s.hdr == "on"
    local function within(v, lo, hi, default)
        v = tonumber(v)
        return v and v >= lo and v <= hi and v or default
    end
    local brightness = within(s.brightness, 80, 1000, 250)
    local saturation = within(s.saturation, 50, 200, 100) / 100
    local steeper = tonumber(s.gamma)
    steeper = steeper and steeper > 2.2 and steeper <= 3 and steeper or 2.2
    local wide = within(s.wideness, 0, 100, 0) / 100
    local tone = tone_points(s.tone)
    if hdr and not set_off[m.name] and (steeper > 2.2 or wide > 0 or tone) then
        steep[m.name] = { k = steeper / 2.2, wide = wide, white = brightness, tone = tone or "" }
    end
    -- What the screen can really show, as the Settings app's calibration found it (.peak, its peak, and .floor,
    -- the darkest it shows, in nits; 0: not calibrated, its EDID's): Hyprland tells games and HDR video these, maps HDR
    -- past them, and sends them on to the screen. Whenever set: HDR by itself (a fullscreen game's) uses them too
    local peak, floor = within(s.peak, 100, 10000, nil), within(s.floor, 0.0001, 5, nil)
    -- A main screen: it at 0x0, the others where the host file puts them (not at 0x0: that's the main's now), else to
    -- its right
    local placed = applied.position ~= nil and applied.position ~= "auto" and applied.position ~= "0x0"
    if main ~= "" and not position and not (placed and id(m) ~= main) then
        position = id(m) == main and "0x0" or "auto-right"
    end
    if next(s) or position or gamma22 then
        -- (from the rule that applied to it, so what's left empty here stays as it was)
        local rule = {}
        for k, v in pairs(applied) do rule[k] = v end
        rule.output = rule_output(m)
        rule.mode = mode or rule.mode or "preferred"
        rule.scale = scale or rule.scale or "auto"
        rule.position = gapped[m.name] or position or rule.position or "auto"
        rule.transform = transform or rule.transform
        if hdr then
            rule.cm, rule.bitdepth = "hdr", 10
            rule.sdr_eotf = s.gamma == "srgb" and "srgb" or "gamma22"
            rule.sdr_min_luminance, rule.sdr_max_luminance, rule.sdrsaturation = 0, brightness, saturation
        elseif gamma22 then
            rule.sdr_eotf, rule.sdr_min_luminance = "gamma22", 0
        end
        if peak then rule.max_luminance = math.floor(peak + 0.5) end
        if floor then rule.min_luminance = floor end
        -- (a screen here for gamma 2.2 alone: a host file's own "disabled" kept)
        rule.disabled = set_off[m.name] or (not (next(s) or position) and rule.disabled) or nil
        -- (only the ones this load or the lid turned off: a host file's own, kept above, isn't the lid's to turn on)
        if set_off[m.name] then off[m.name] = rule.output end
        kept[m.name] = rule.disabled and not set_off[m.name] or nil
        named[rule.output] = rule
        hl.monitor(rule)
    else
        kept[m.name] = applied.disabled and not set_off[m.name] or nil
    end
end

-- The desktop's SDR picture in HDR taken on from Hyprland's, by a screen shader (decoration.screen_shader, run last, on the
-- picture already in the screen's signal), on the HDR screens that ask for it:
-- - a gamma steeper than 2.2 (.gamma "2.4" to "2.6"): denser mid-tones and colours. A screen whose HDR mode shows the
--   signal's lower levels too bright left every colour with a whitish veil at 2.2 that no saturation took off, and
--   Hyprland decodes SDR as 2.2 or sRGB only. Each channel (in sRGB's primaries, as the apps drew it) to the power
--   gamma / 2.2.
-- - colour wideness (.wideness, %): sRGB's colours stretched toward the screen's own primaries (its EDID's), each
--   keeping its hue, as the screen's SDR mode shows them (vivid; accurate sRGB looks tame beside HDR games), KDE's
--   colour intensity, gamescope's sdr-gamut-wideness. The apps' sRGB read as if made for primaries that far between
--   sRGB's and the screen's.
-- - its tone points (.tone, above): a screen whose HDR mode shows the desktop's mid-tones lighter than its SDR mode
--   does (a VA panel, its backlight held high in HDR, so the desktop sits low in the panel's range) given the SDR
--   mode's curve back. Each channel's level (as the app drew it) moved along the curve through them, before the gamma.
-- Only below the desktop's white (a pixel past it is HDR, a highlight: as it is), and not while a window started in
-- HDR (tagged hdr: game-hdr's games) is shown on that screen, which brings its own calibration. Set as windows open,
-- close, get that tag and workspaces change; dots.hdr_gamma(true) sets it again (hdr-pattern, after the calibration's
-- own shader).
-- shortcut: HDR video in a window (mpv, a browser) below the desktop's white gets it too; upgrade when Hyprland decodes
-- SDR with a gamma and gamut of one's choosing
local SHADER = [[#version 300 es
// AgrOS's SDR picture for the desktop in HDR (monitors.lua): written at each change, not to be edited
precision highp float;
in vec2 v_texcoord;
uniform sampler2D tex;
uniform int wl_output;
layout(location = 0) out vec4 fragColor;
const float M1 = 0.1593017578125, M2 = 78.84375, C1 = 0.8359375, C2 = 18.8515625, C3 = 18.6875;
float tx[8], ty[8], tm[8];  // (the screen's tone points: an app's level, the level shown in its place, the slope there)
int tn = 0;
float tone(float e) {  // (the cubic through them; past white, as it is)
    for (int i = 0; i + 1 < tn; i++) {
        if (e <= tx[i + 1]) {
            float h = tx[i + 1] - tx[i], t = (e - tx[i]) / h, t2 = t * t, t3 = t2 * t;
            return (2.0 * t3 - 3.0 * t2 + 1.0) * ty[i] + (t3 - 2.0 * t2 + t) * h * tm[i] + (3.0 * t2 - 2.0 * t3) * ty[i + 1] +
                (t3 - t2) * h * tm[i + 1];
        }
    }
    return e;
}
void main() {
    vec4 c = texture(tex, v_texcoord);
    float k = 1.0, w = 0.0;
    mat3 m = mat3(1.0);
@SCREENS@    if (w > 0.0) {
        vec3 p = pow(clamp(c.rgb, 0.0, 1.0), vec3(1.0 / M2));
        vec3 n = pow(max(p - C1, 0.0) / (C2 - C3 * p), vec3(1.0 / M1)) * 10000.0;  // (PQ to nits, BT.2020)
        vec3 s = vec3(dot(n, vec3(1.6605, -0.5876, -0.0728)), dot(n, vec3(-0.1246, 1.1329, -0.0083)),
                      dot(n, vec3(-0.0182, -0.1006, 1.1187)));  // (BT.709)
        // (SDR: no channel much past the desktop's white; a saturated colour overshoots it a little)
        if (max(max(abs(s.r), abs(s.g)), abs(s.b)) <= 1.25 * w) {
            vec3 r = s / w, a = abs(r);
            if (tn > 0) {
                a = pow(a, vec3(1.0 / 2.2));  // (the app's levels again: Hyprland decoded them as 2.2)
                a = pow(vec3(tone(a.r), tone(a.g), tone(a.b)), vec3(2.2));
            }
            n = m * (sign(r) * pow(a, vec3(k)) * w);  // (the screen's matrix: sRGB, widened, to BT.2020)
            vec3 y = pow(clamp(max(n, 0.0) / 10000.0, 0.0, 1.0), vec3(M1));
            c.rgb = pow((C1 + C2 * y) / (1.0 + C3 * y), vec3(M2));
        }
    }
    fragColor = c;
}
]]
-- 3x3 matrices (rows) for the screens' colour matrix: an RGB's to XYZ from its primaries' xy (white D65), and the
-- inverse
local function inv3(a)
    local d = a[1][1] * (a[2][2] * a[3][3] - a[2][3] * a[3][2]) - a[1][2] * (a[2][1] * a[3][3] - a[2][3] * a[3][1]) +
        a[1][3] * (a[2][1] * a[3][2] - a[2][2] * a[3][1])
    local r = {}
    for i = 1, 3 do
        r[i] = {}
        for j = 1, 3 do
            local m = {}
            for x = 1, 3 do
                if x ~= j then
                    local row = {}
                    for y = 1, 3 do if y ~= i then row[#row + 1] = a[x][y] end end
                    m[#m + 1] = row
                end
            end
            r[i][j] = ((i + j) % 2 == 0 and 1 or -1) * (m[1][1] * m[2][2] - m[1][2] * m[2][1]) / d
        end
    end
    return r
end
local function mul3(a, b)
    local r = {}
    for i = 1, 3 do
        r[i] = {}
        for j = 1, 3 do r[i][j] = a[i][1] * b[1][j] + a[i][2] * b[2][j] + a[i][3] * b[3][j] end
    end
    return r
end
local function to_xyz(pr)  -- (pr: { {x, y} red, green, blue })
    local p = {}
    for i = 1, 3 do p[i] = {} end
    for c = 1, 3 do
        local x, y = pr[c][1], pr[c][2]
        p[1][c], p[2][c], p[3][c] = x / y, 1, (1 - x - y) / y
    end
    local w = inv3(p)
    local wx, wy = 0.3127, 0.3290
    local white = { wx / wy, 1, (1 - wx - wy) / wy }
    for c = 1, 3 do
        local k = w[c][1] * white[1] + w[c][2] * white[2] + w[c][3] * white[3]
        for r = 1, 3 do p[r][c] = p[r][c] * k end
    end
    return p
end
local SRGB = { { 0.64, 0.33 }, { 0.30, 0.60 }, { 0.15, 0.06 } }
local BT2020 = { { 0.708, 0.292 }, { 0.170, 0.797 }, { 0.131, 0.046 } }
-- A screen's own primaries, from its EDID's colour characteristics (bytes 25-34; SYSFS: another /sys, the tests')
local function edid_primaries(name)
    local p = io.popen("cat " .. (os.getenv("SYSFS") or "/sys") .. "/class/drm/card*-" .. name .. "/edid 2>/dev/null")
    local b = p and p:read("a") or ""
    if p then p:close() end
    if #b < 35 then return nil end
    local lo1, lo2 = b:byte(26), b:byte(27)
    local function v(i, lo, shift) return (b:byte(i) * 4 + (lo >> shift) % 4) / 1024 end
    local pr = { { v(28, lo1, 6), v(29, lo1, 4) }, { v(30, lo1, 2), v(31, lo1, 0) }, { v(32, lo2, 6), v(33, lo2, 4) } }
    for _, c in ipairs(pr) do if c[2] <= 0 then return nil end end
    return pr
end
-- sRGB's primaries moved that far toward the screen's, to BT.2020: as GLSL's mat3 (by columns)
local function wide_matrix(name, wide)
    local own = wide > 0 and edid_primaries(name)
    local pr = {}
    for c = 1, 3 do
        pr[c] = { SRGB[c][1] + (own and (own[c][1] - SRGB[c][1]) * wide or 0),
                  SRGB[c][2] + (own and (own[c][2] - SRGB[c][2]) * wide or 0) }
    end
    local m = mul3(inv3(to_xyz(BT2020)), to_xyz(pr))
    local cols = {}
    for c = 1, 3 do cols[c] = string.format("%.6f, %.6f, %.6f", m[1][c], m[2][c], m[3][c]) end
    return "mat3(" .. table.concat(cols, ", ") .. ")"
end
local shader_now  -- (the shader this load set last: nil, none yet)
local function hdr_shown(m, closing)
    local ws, sp = m.active_workspace, m.active_special_workspace
    for _, w in ipairs(hl.get_windows and hl.get_windows({ mapped = true }) or {}) do
        local here = w.workspace and (ws and w.workspace.id == ws.id or sp and w.workspace.id == sp.id)
        if here and w.address ~= closing then
            for _, tag in ipairs(type(w.tags) == "table" and w.tags or {}) do
                if tag == "hdr" or tag == "hdr*" then return true end
            end
        end
    end
    return false
end
function dots.hdr_gamma(again, closing)
    local screens = {}
    for _, m in ipairs(hl.get_monitors() or {}) do
        local c = steep[m.name]
        if c and m.id and not hdr_shown(m, closing) then
            c.matrix = c.matrix or wide_matrix(m.name, c.wide)
            screens[#screens + 1] = string.format("    if (wl_output == %d) { k = %.6f; w = %.1f; m = %s;%s }\n", m.id,
                c.k, c.white, c.matrix, c.tone)
        end
    end
    local text = #screens > 0 and SHADER:gsub("@SCREENS@", function() return table.concat(screens) end) or ""
    if text == shader_now and not again then return end
    shader_now = text
    local path = ""
    if text ~= "" then
        -- (named by its content: Hyprland reads the file again only when the path it's given changes)
        local sum = 5381
        for i = 1, #text do sum = (sum * 33 + text:byte(i)) % 4294967296 end
        path = string.format("%s/agros-hdr-gamma-%08x.frag", os.getenv("XDG_RUNTIME_DIR") or "/tmp", sum)
        local f = io.open(path, "w")
        if not f then return end
        f:write(text)
        f:close()
    end
    hl.config({ decoration = { screen_shader = path } })
end
dots.hdr_gamma(true)
for _, event in ipairs({ "window.open", "window.update_rules", "window.move_to_workspace", "workspace.active" }) do
    hl.on(event, function() dots.hdr_gamma() end)
end
hl.on("window.close", function(win) dots.hdr_gamma(false, win and win.address) end)

-- The lid opened or closed (and every load with it closed): each screen whose turn changed set as screens_off says.
-- Last in this file, so neither the host file's rule for the panel nor the refresh rate one above turns it back on at
-- a reload (screens plugged in or unplugged: the lid itself sets its rules without one, below)
function dots.lid(closed, output)
    local lid, set = screens_off(closed, output)
    for _, m in ipairs(hl.get_monitors({ all = true }) or {}) do
        if (lid[m.name] or set[m.name] and off[m.name] == nil) and not (kept[m.name] and off[m.name] == nil) then
            -- Off, by a rule by its name. With no rule by its name before, this one is made from the one that applied (by
            -- make and model, else any screen's): turned on again below, Hyprland starts from it, so the screen comes
            -- back with its mode and scale, not Hyprland's defaults. A rule for it by make and model (the host file's,
            -- the Settings app's) off too, and on again after the one by name: the latest rule matching a screen is the
            -- one applied
            local desc = (m.description or "") ~= "" and named["desc:" .. m.description] and "desc:" .. m.description
            local rule = {}
            for k, v in pairs(not named[m.name] and named[desc or ""] or {}) do rule[k] = v end
            rule.output, rule.disabled = m.name, true
            hl.monitor(rule)
            if desc then hl.monitor({ output = desc, disabled = true }) end
            off[m.name] = desc or false
        elseif not lid[m.name] and not set[m.name] and off[m.name] ~= nil then
            -- On again, only the screens turned off here (a screen this never turned off gets no rule: one by name with
            -- nothing but "on" would be the latest to match it, over the host file's desc: rule). Hyprland's hl.monitor
            -- starts from the rule already there for that same output (the off one above), so its mode and scale stay;
            -- the desc: one last, as the latest rule that matches a screen is the one it applies
            hl.monitor({ output = m.name, disabled = false })
            if off[m.name] then hl.monitor({ output = off[m.name], disabled = false }) end
            off[m.name] = nil
        end
    end
end
if lid_at_load then dots.lid(true) end
-- The switch sets the rule at once, no reload: a reload takes a game out of fullscreen, so it waited for the game, the
-- panel left on (or off) till then. Hyprland 0.57's hl.monitor applies a rule added after the load at the next frame
-- (its monitor rules' scheduled check, not a config reload); the screens changing then has workspaces.lua's reload
-- (after any game, one at a time), and that load reads the lid
hl.bind("switch:on:Lid Switch", function() dots.lid(true) end, { locked = true })
hl.bind("switch:off:Lid Switch", function() dots.lid(false) end, { locked = true })

-- The screens' sizes and turns for the shutdown splash (agros-boot's shutdown-splash: Plymouth turns a screen only by
-- the panel orientation the kernel gives it, which NVIDIA's driver gives none, so it reads the desktop's): a line each,
-- width height transform, in ~/.local/state/agros/screens. Written when it changes, after the rules apply (Hyprland's
-- start, a reload, the screens' layout changing)
local function note_screens()
    local lines = {}
    for _, m in ipairs(hl.get_monitors() or {}) do
        if m.width and m.height then
            lines[#lines + 1] = string.format("%d %d %d\n", m.width, m.height, m.transform or 0)
        end
    end
    -- (none listed, as at Hyprland's start before the screens are in: the last layout kept, not an empty one the
    -- shutdown splash would draw every screen unturned by)
    if #lines == 0 then return end
    local text, dir = table.concat(lines), (os.getenv("HOME") or "") .. "/.local/state/agros"
    local old = io.open(dir .. "/screens")
    if old then
        local same = old:read("a") == text
        old:close()
        if same then return end
    end
    local f = io.open(dir .. "/screens.new", "w")
    if not f then
        os.execute("mkdir -p '" .. dir:gsub("'", "'\\''") .. "'")
        f = io.open(dir .. "/screens.new", "w")
        if not f then return end
    end
    f:write(text)
    f:close()
    os.rename(dir .. "/screens.new", dir .. "/screens")
end
for _, event in ipairs({ "hyprland.start", "config.reloaded", "monitor.layout_changed" }) do hl.on(event, note_screens) end

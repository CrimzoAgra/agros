-- Keys: the Super+Tab / Alt+Tab switchers, Scroll Lock, lock badges, and binds of my own. (Window binds: windows.lua.)
-- dots.bind binds take their keys from the Settings app (Shortcuts page); the keys named here are the defaults
-- Caelestia's own binds for the same keys (Alt+Tab window cycling, Print, Super+Alt+Space, Super+Alt+F) are turned off
-- in hypr-vars.lua, so nothing here has to undo them

-- Super+Tab: workspace switcher with previews (~/.config/quickshell/switcher); releasing Super goes there
-- Global shortcuts, not commands: they reach it in order, so a quick Super+Tab can't leave it open
dots.bind("switcher_next", hl.dsp.global("switcher:next"))
dots.bind("switcher_prev", hl.dsp.global("switcher:prev"))
-- Alt+Tab: the same switcher for the workspace's windows (last used first); releasing Alt goes there
dots.bind("windows_next", hl.dsp.global("switcher:windows-next"))
dots.bind("windows_prev", hl.dsp.global("switcher:windows-prev"))
-- Releasing Super or Alt picks: a modifier of these four shortcuts, whatever the Settings app has them as (Alt+Tab
-- moved to Ctrl+Tab: letting go of Ctrl picks). Not a "previous" one's Shift, which goes back and is let go of
-- mid-cycle. A key hook, not a release bind: Hyprland drops a release bind once another key (the Tab) was pressed in
-- between (which is also why Caelestia's Super-release launcher stays shut). Codes as this hook gets them (evdev + 8),
-- left and right: Super 133 and 134, Alt 64 and 108, Ctrl 37 and 105, Shift 50 and 62
-- (In the one key hook at the end of this file, with the other two: it runs on every key press and release)
local MOD_CODES = { SUPER = { 133, 134 }, WIN = { 133, 134 }, LOGO = { 133, 134 }, MOD4 = { 133, 134 },
                    META = { 133, 134 }, ALT = { 64, 108 }, MOD1 = { 64, 108 }, CTRL = { 37, 105 },
                    CONTROL = { 37, 105 }, SHIFT = { 50, 62 } }
local pick_codes = {}
-- (no settings at all: as their defaults, Super+Tab and Alt+Tab)
local fallback = { switcher_next = { "SUPER + Tab" }, windows_next = { "ALT + Tab" } }
for _, name in ipairs({ "switcher_next", "switcher_prev", "windows_next", "windows_prev" }) do
    local list = dots.setting("keys." .. name)
    if type(list) ~= "table" then list = fallback[name] or {} end
    for _, combo in ipairs(list) do
        local parts = {}
        for p in tostring(combo):gmatch("[^+%s]+") do parts[#parts + 1] = p:upper() end
        for i = 1, #parts - 1 do  -- (the last is the key itself)
            if not (parts[i] == "SHIFT" and name:match("_prev$")) then
                for _, code in ipairs(MOD_CODES[parts[i]] or {}) do pick_codes[code] = true end
            end
        end
    end
end
-- Clicking a workspace in Super+Tab: Super is held then (releasing it picks), and Super+click is Caelestia's window
-- drag, which Hyprland took before the click reached the switcher. Off while the switcher is open (it calls this
-- as it opens and closes), back as it closes. Letting go of Super or Alt (pick_codes) closes it (the key hook below: its pick), so
-- one still open by its last word a moment after that has died or hung (one Quickshell restarts after a crash comes
-- back closed without saying so): Super+drag back all the same, not off until the next config reload
local switcher_shown = false
function dots.switcher_open(open)
    switcher_shown = open
    pcall(hl.unbind, "SUPER + mouse:272")
    if not open then hl.bind("SUPER + mouse:272", hl.dsp.window.drag(), { mouse = true }) end
end
hl.layer_rule({ match = { namespace = "workspace-switcher" }, blur = true, ignore_alpha = 0.3, animation = "fade" })
hl.on("hyprland.start", function() hl.exec_cmd("qs -c switcher -d") end)

-- Scroll Lock as a real lock with its keyboard light, like Caps and Num Lock (~/.local/bin/scroll-lock makes
-- the keymap of the system layout with Scroll Lock working), and the bar's badge following the light
-- (not for a check of the config, dots.verifying: nothing made on the side, and the keyboard's file nothing to it)
local keymap = not dots.verifying and io.popen("~/.local/bin/scroll-lock keymap")
local kb_file = keymap and keymap:read("l")
if keymap then keymap:close() end
if kb_file and kb_file ~= "" then hl.config({ input = { kb_file = kb_file } }) end
hl.on("hyprland.start", function() hl.exec_cmd("~/.local/bin/scroll-lock sync") end)
-- On the key's release: code 78 (evdev's 70 + 8, as this hook numbers keys: 70 here would be F4).
-- Not a bind: those don't match it, as the key holds Mod3 itself now (the key hook below)

-- Caps/Num Lock badges in the bar: Hyprland keeps each keyboard's locks apart and reports the "main" one, which is
-- the last keyboard used (the Razer alone is three; keyboards come back as new ones after sleep). Caelestia only
-- re-reads them on the Caps/Num keys, so a change of main keyboard left a wrong badge. On a key release (at most once a
-- second: a game's key presses don't each scan every device): if the main keyboard or its locks changed, have
-- Caelestia re-read them
local last_locks, last_scan, check_due
local function check_locks()
    if os.time() == last_scan then
        -- Checked this second already: once more a second later, so the last key of a burst isn't left out
        if not check_due then
            check_due = true
            hl.timer(function()
                check_due, last_scan = false, nil
                check_locks()
            end, { timeout = 1000, type = "oneshot" })
        end
        return
    end
    last_scan = os.time()
    local locks
    for _, d in ipairs(hl.get_devices() or {}) do
        if d.type == "keyboard" and d.main then locks = d.name .. tostring(d.caps_lock) .. tostring(d.num_lock) end
    end
    if locks ~= last_locks then
        last_locks = locks
        hl.dispatch(hl.dsp.global("caelestia:refreshDevices"))
    end
end

-- The key hook: releases only (presses return at once)
hl.on("input.keyboard.key", function(key, _, pressed)
    if pressed ~= 0 then return end
    if pick_codes[key] then  -- a switcher shortcut's modifier (Super or Alt): the switcher picks
        hl.dispatch(hl.dsp.global("switcher:commit"))
        if switcher_shown then
            hl.timer(function() if switcher_shown then dots.switcher_open(false) end end,
                     { timeout = 2000, type = "oneshot" })
        end
    elseif key == 78 then  -- Scroll Lock
        hl.exec_cmd("~/.local/bin/scroll-lock sync")
    end
    check_locks()
end)

-- Ctrl+Shift+Esc: Mission Center, like Task Manager (also in the bar's right-click menu): the one already open, or a
-- new one (a normal window, not Caelestia's system monitor workspace: no special workspaces, hypr-vars.lua)
function dots.task_manager()
    for _, w in ipairs(hl.get_windows() or {}) do
        if w.class == "io.missioncenter.MissionCenter" then return dots.focus_window(w.address) end
    end
    -- (by its menu entry: a Flatpak's has no missioncenter command, flatpak-apps; the package's the same id)
    hl.exec_cmd("~/.local/bin/app-launch gtk-launch io.missioncenter.MissionCenter")
end
dots.bind("task_manager", function() dots.task_manager() end)

-- Print Screen: freeze the screen and select an area, opened to draw on (like Windows), as Caelestia's Super+Shift+S.
-- Caelestia 2.7.0 has no screenshotFreeze shortcut any more: caelestia-cli 2.0.0's region picker and editor are the shell's
dots.bind("screenshot", hl.dsp.exec_cmd("caelestia screenshot region -e"))

-- Restart Caelestia (Ctrl+Super+Alt+R) through caelestia-restart, which keeps Spotify's window hidden.
-- Caelestia's shell restart bind has no hypr-vars.lua variable, so it's replaced here
pcall(hl.unbind, "CTRL + SUPER + ALT + R")
dots.bind("restart_shell", hl.dsp.exec_cmd("~/.local/bin/caelestia-restart"), { release = true })

-- Recording a shortcut in the Settings app: this submap has no binds, so every key reaches the app (Super+Q too).
-- Esc always leaves it (and still reaches the app, which cancels); the app leaves it when done
hl.define_submap("dots-capture", function()
    hl.bind("Escape", hl.dsp.submap("reset"), { non_consuming = true })
end)

-- A VMware window focused: every key reaches the VM (a submap with no other binds), so its desktop's shortcuts (Super
-- ones too) work there; back to these once another window has focus, or Ctrl+Alt+Esc (none of the VM's) right away
hl.define_submap("vm", function()
    hl.bind("CTRL + ALT + Escape", hl.dsp.submap("reset"))
end)
local function vm_keys(win)
    local vm, current = win ~= nil and (win.class or ""):lower() == "vmware", hl.get_current_submap()
    if vm and current ~= "vm" and current ~= "dots-capture" then
        hl.dispatch(hl.dsp.submap("vm"))
    elseif not vm and current == "vm" then
        hl.dispatch(hl.dsp.submap("reset"))
    end
end
hl.on("window.active", vm_keys)
vm_keys(hl.get_active_window())  -- (VMware already focused when the config loads: no event comes)

-- Super pressed: the screen under the pointer focused first, so what Super opens (Caelestia's launcher, on its release;
-- every shell panel goes to the focused screen) opens there. A shell panel that took the keyboard (the launcher) gives
-- it back as it closes to the last window, on whichever screen, the pointer left where it was: the next Super opened
-- the launcher on the other screen. Not over a fullscreen window (a game keeps its screen)
hl.bind("SUPER_L", function()
    if dots.note_input then dots.note_input() end  -- (an app started from the Super menu: from that screen, windows.lua)
    local p, active = hl.get_cursor_pos(), hl.get_active_window()
    if not p or active and (active.fullscreen or 0) ~= 0 then return end
    for _, m in ipairs(hl.get_monitors() or {}) do
        local w, h = m.width / m.scale, m.height / m.scale
        if (m.transform or 0) % 2 == 1 then w, h = h, w end
        if p.x >= m.x and p.x < m.x + w and p.y >= m.y and p.y < m.y + h then
            if not m.focused then hl.dispatch(hl.dsp.focus({ monitor = m.name })) end
            return
        end
    end
end, { ignore_mods = true, non_consuming = true })

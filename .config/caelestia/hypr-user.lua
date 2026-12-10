-- Personal Hyprland settings, loaded after Caelestia's (~/.config/hypr is Caelestia's: never edit it; its variables,
-- keys included, are changed in hypr-vars.lua). The rest is split by topic in ~/.config/caelestia/user/.

-- Keyboard layout: the system's (the one picked in the installer; localectl set-x11-keymap), as the login screen and
-- scroll-lock read it too
local kb = io.open("/etc/X11/xorg.conf.d/00-keyboard.conf")
if kb then
    local conf = kb:read("a")
    kb:close()
    local input = {}
    for key, opt in pairs({ kb_layout = "XkbLayout", kb_variant = "XkbVariant", kb_options = "XkbOptions" }) do
        input[key] = conf:match('"' .. opt .. '"%s+"([^"]*)"')
    end
    if input.kb_layout then hl.config({ input = input }) end
end
-- No "Hyprland updated" news window after an update
hl.config({ ecosystem = { no_update_news = true } })
-- Wayland's commit timing stays on, NVIDIA too. Turned off there (its driver timed a frame after a game's pause from
-- the pause's length: Overwatch showed one frame until something drew over it), Hyprland 0.57.2 crashed as the first
-- Flatpak app opened (its list of what a sandboxed app may use reads the commit timing protocol without checking it's
-- there), taking the whole session down

-- The functions other programs call through hyprctl eval 'dots.<name>(...)' (the dock, the switcher, game-focus...),
-- kept in one table instead of loose globals; docs/how-it-works.md lists them ("Lua API")
dots = {}

-- Only a check (hypr-config-check: Hyprland --verify-config): loaded, nothing done on the side. No "failed to load"
-- notification (agros-check gives its own) and no settings file written
local verify = os.getenv("DOTS_VERIFY_CONFIG") == "1"
dots.verifying = verify  -- (for the other files: user/keys.lua's keymap not made then)

-- Settings from the Settings app (~/.local/bin/dots-settings writes them here, every value, defaults included):
-- dots.setting("windows.cascade"). Written again first if missing or made from another list of settings (an update):
-- its second line has the list's md5sum it was made from (a file's time can't tell: a package's is its build's)
local settings_file = os.getenv("HOME") .. "/.config/dots/settings.lua"
local sum = io.popen("md5sum ~/.local/share/dots-settings/schema.json 2>/dev/null")
if sum then
    local want = (sum:read("l") or ""):match("^%x+")
    sum:close()
    local f, made = io.open(settings_file), nil
    if f then
        f:read("l")
        made = (f:read("l") or ""):match("^%-%- schema md5 (%x*)$")
        f:close()
    end
    if want and made ~= want and not verify then os.execute("~/.local/bin/dots-settings lua") end
end
local ok, settings = pcall(dofile, settings_file)
local values = ok and type(settings) == "table" and settings or {}
-- Without it every setting is off and the shortcuts below have no keys (Alt+Tab included): say so, once the desktop
-- is up to show it (at login this runs before Caelestia, with no notification daemon yet: dots-warn waits for it)
if not (ok and type(settings) == "table") and not verify then
    hl.exec_cmd("sh -c 'exec ~/.local/bin/dots-warn"
                .. " \"Desktop settings failed to load\" \"Shortcuts like Alt+Tab and the apps started at login are off."
                .. " Run dots-settings lua in a terminal to see why.\"'")
end
function dots.setting(key) return values[key] end
-- Every setting whose key starts with prefix, by key (the Screens page's: screens.<screen>.<field>)
function dots.settings(prefix)
    local out = {}
    for key, value in pairs(values) do
        if type(key) == "string" and key:sub(1, #prefix) == prefix then out[key] = value end
    end
    return out
end
-- My binds, by name: their keys are settings too (Settings app, Shortcuts page; keys.<name>, defaults in its schema), a
-- list of none, one or more. Returns the binds made (to turn them off and on: set_enabled)
function dots.bind(name, action, opts)
    local made = {}
    for _, keys in ipairs(values["keys." .. name] or {}) do made[#made + 1] = hl.bind(keys, action, opts) end
    return made
end

-- No mouse acceleration by default: the pointer moves exactly as far as the hand ("flat"; games under XWayland get the
-- accelerated movement otherwise). On in the Settings app: libinput's default for mice ("adaptive")
if dots.setting("input.mouse_accel") ~= true then hl.config({ input = { accel_profile = "flat" } }) end
-- The rest of the Settings app's Mouse and keyboard page (its defaults Caelestia's; one missing leaves Caelestia's)
hl.config({ input = {
    sensitivity = dots.setting("input.sensitivity"),
    natural_scroll = dots.setting("input.natural_scroll"),
    repeat_rate = dots.setting("input.repeat_rate"),
    repeat_delay = dots.setting("input.repeat_delay"),
    touchpad = {
        natural_scroll = dots.setting("input.touchpad_natural_scroll"),
        tap_to_click = dots.setting("input.tap_to_click"),
    },
} })

-- Reduce motion (the Settings app's Mouse and keyboard > Accessibility): no window or workspace animations
-- (Caelestia's own: ~/.local/bin/accessibility)
if dots.setting("access.reduce_motion") == true then hl.config({ animations = { enabled = false } }) end

-- Each on its own: one that errors (a Hyprland update renamed something it uses) loses only itself, not the ones after
-- it, and says so (a notification once the desktop is up; hyprctl configerrors has the rest)
local function load(name)
    local ok, err = pcall(require, name)
    if ok then return end
    if not verify then
        hl.exec_cmd("sh -c 'exec ~/.local/bin/dots-warn"
                    .. " \"Part of the desktop config failed to load\" \"" .. name .. ": see hyprctl configerrors\"'")
    end
    error(name .. ": " .. tostring(err), 0)  -- (after the rest has loaded: below)
end
local failed = {}
for _, name in ipairs({
    "user.monitors",    -- screen layout and refresh rates
    "user.crossing",    -- the pointer between screens, edges matched end to end (LittleBigMouse's way)
    "user.workspaces",  -- workspaces synced across screens (Super+N)
    "user.keys",        -- Super+Tab / Alt+Tab switchers, Scroll Lock, my binds
    "user.windows",     -- floating by default, minimise / maximise, the clicked window to the front
    "user.apps",        -- Lutris, games, Spotify, Proton VPN, Solaar: rules and login starts
    "user.desktop",     -- widgets, login screen, keyring, Bluetooth, update and health checks
    "user.titlebars",   -- title bars on floating windows (a plugin; off unless it's installed)
}) do
    local ok, err = pcall(load, name)
    if not ok then failed[#failed + 1] = err end
end
-- still an error for Hyprland to show (configerrors, its banner), once everything that could load has
if #failed > 0 then error(table.concat(failed, "\n"), 0) end

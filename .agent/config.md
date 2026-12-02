# .config/: rules for the desktop's settings

- Shipped to new accounts through `/etc/skel` by `agros-hyprland-settings`; existing accounts get an update's version
  only where their file is still AgrOS's byte for byte (`agros-links`), else it's left beside as `<file>.agros-new`.
- User-owned, only copied in when missing, never updated: Caelestia's `shell.json`, the dock's pins, `mimeapps.list`,
  `autostart/`, VSCodium's, Legion Control's, `caelestia/user/hosts/`. A change there reaches new accounts only.
- Hyprland is configured in Lua. Never edit Caelestia's own `~/.config/hypr`; AgrOS's settings are
  `caelestia/hypr-user.lua` (loaded after Caelestia's), `caelestia/hypr-vars.lua` (Caelestia's variables) and
  `caelestia/user/<topic>.lua`: `monitors`, `crossing`, `workspaces`, `keys`, `windows`, `apps`, `titlebars`,
  `desktop`; `user/hosts/<hostname>.lua` = one machine's screens.
- Shortcuts: `dots.bind(...)` in `user/keys.lua`, `user/windows.lua` or `user/apps.lua`, with its default in
  `.local/share/dots-settings/schema.json`. No two binds share keys (`tests/dots-settings-keys.sh`).
- Every program a config runs must be installed by `agros-desktop` (`tests/config-programs.sh` checks it).
- `quickshell/`: QML apps (switcher, widgets, sidedock) and `common/` (colours: `Scheme.qml`, window icons). No ES2019+.
- The Lua API (`dots`) is documented in `docs/how-it-works.md`, section "Lua API (`dots`)".

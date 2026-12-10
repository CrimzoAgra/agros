# shellcheck shell=sh  # (sourced by uwsm into the session environment)
# The pointer for X11 apps (XWayland: Steam, and Proton and Wine games): Bibata, the desktop's (hypr-vars.lua's
# cursorTheme). Caelestia sets these in Hyprland only (env.lua), and nothing hands them on to the apps (uwsm's finalize,
# which would, isn't run): an X11 app with no theme named took "default", Adwaita's black arrow (Overwatch loading)
# Its size: Settings' Pointer size (Mouse and keyboard > Accessibility: Caelestia's cursorSize variable), 24 unless set
XCURSOR_SIZE=$(jq -r '."caelestia-vars.cursorSize" // 24' "$HOME/.config/dots/settings.json" 2>/dev/null)
case $XCURSOR_SIZE in '' | *[!0-9]*) XCURSOR_SIZE=24 ;; esac
export XCURSOR_THEME=Bibata-Modern-Ice XCURSOR_SIZE

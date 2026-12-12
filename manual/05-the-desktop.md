# The desktop

## The bar

The bar runs along the bottom of the screen (**Settings → Panels → Taskbar** moves it to another edge). From left
to right:

- **The AgrOS logo**
- **Workspaces**: the dots. Hover one to preview it, click to go there
- **The dock**: pinned apps and the ones that are open. Minimised windows are dimmed. Right-click an app to pin it,
  unpin it or force-quit it
- **The tray**: click the arrow to open it
- **The clock**, then **status icons** (sound, network, Bluetooth, battery) that open their panels on hover
- **The power menu** (its button): log out, sleep, restart and shut down, and restart into Windows if it's on this
  computer; **Ctrl+Alt+Del** opens it too (**Super+L** locks the screen)

Right-click an empty part of the bar for the Task Manager and the floating/tiling switch.

## The app menu

Press **Super**, type, and press Enter. Typing what an app is finds it too ("term" for the terminal, "files"), after
the apps whose name matches. Pinned favourites come first, then every app from A to Z. The button next to the search
bar checks for updates.

Every app's icon, in the menu, the dock and Alt+Tab, is drawn the same way, in your wallpaper's colours: the icon in
two tones on a rounded tile, as Android's themed icons. They change with the wallpaper, a few seconds after the rest,
and apps you install later get theirs too. To go back to the apps' own icons, set `"iconThemeDark": "Papirus-Dark"`
and `"iconThemeLight": "Papirus-Light"` under `"theme"` in `~/.config/caelestia/cli.json`; they apply at the next
colour change.

Apps are named for what they are where their own name doesn't say (**Files**, **Photos**, **Task Manager**), with the
app's own name at the start of its description (Thunar, gThumb, Mission Center); typing either finds it.

AgrOS's own actions are there too: **AgrOS manual** (this manual), **Save accounts to a pen drive**, **Restore
accounts**, **Install hardware apps** and **Check my system**.

## Notifications

Pop-ups appear in the corner. To see older ones, move the pointer to the top edge of the screen above them, or press
**Super+N** (**Super+K** opens them with every other panel). Click a notification to go to the app that sent it.
**Ctrl+Alt+C** clears them all.

## Desktop widgets

Behind your windows sit a clock, the weather with a 3-day forecast, a calendar, system meters and a music player. To set
the weather's town, hover the town name on the weather panel, click the pencil, type, and pick it from the list.

## Wallpaper and colours

Open **Settings → Look & feel → Wallpaper & style** and click a picture, or right-click a picture in Thunar and pick
**Set as wallpaper**. Colours across the desktop and the apps (Discord, Spotify, VSCodium, LibreWolf...) follow the
wallpaper; the same page sets light, dark or AMOLED black. (Typing `>wallpaper` in the app menu works too.)

## Lock screen

**Super+L** locks the screen. It also locks itself before the computer goes to sleep. When the computer wakes, the
screens come back on by themselves, on the lock screen (no key press needed). While it's locked, it only says how many
notifications came in, not what they say: unlock to read them (**Settings → Panels → Lock screen** can show them
there).

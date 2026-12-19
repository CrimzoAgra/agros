# Gaming

AgrOS comes with CachyOS's gaming packages (Proton, Wine, MangoHud, Gamescope), Steam and GOverlay.

There's one Wine, CachyOS's: the `wine` command, `winetricks` and Lutris's system Wine all use it. A Windows program
you double-click (an `.exe`) opens in Faugus Launcher, which runs it with Proton. If a program needs .NET or Internet
Explorer's engine, Wine offers to download them the first time. For a Windows program you'd rather keep apart, with
its own Wine and settings, use **Bottles** (in the app menu): each program gets a "bottle" of its own.

## Playing a Windows game

Windows games run through Proton, without you setting anything up:

- **On Steam**, install and play as on Windows. A game Steam hasn't marked as working on Linux may show no Play
  button: in its **Properties**, **Compatibility**, tick **Force the use of a specific Steam Play compatibility
  tool**.
  Steam is a Flatpak (Flathub's, in App Store), with AgrOS's HDR and MangoHud in its games. On a PC that had the
  system's Steam, your games, settings and login move into it at the first login after the update, with Steam closed.
- **On Epic**, use the Epic Games Launcher (a Flatpak, in App Store): sign in, install and play. Its games get
  AgrOS's HDR and run on the latest GE-Proton (MangoHud can't load in it). It installs to the Games folder in your
  home, or to a games drive. Your Epic games are in Lutris too: Play and Install there open them in the Epic Games
  Launcher.
- **On another store** (EA, Ubisoft, GOG, Battle.net, Rockstar), use Lutris, below.
- **A game with its own installer** (an `.exe`): double-click it, and it runs through Proton. Once it's installed, the
  game is in the app menu like any other app (from the shortcut its installer makes).

Most games run. Those whose anti-cheat refuses Linux (Valorant, Fortnite and some other online games) don't, whatever
you try: look a game up on [ProtonDB](https://www.protondb.com) before you buy it.

## Lutris: one library for every store

**Game Library** (Lutris, in the app menu) lists every game you own, on every store, in one place: Steam, EA, Ubisoft, Epic, GOG, Battle.net and
Rockstar (Epic's install and play in the Epic Games Launcher). Installed games come first, the rest below; opening one you haven't installed installs it through its store.
A Steam game played while Steam is closed starts Steam first, in its tray; the game can take up to a minute
longer while Steam finishes starting.

The store launchers (EA app, Ubisoft Connect, Battle.net, GOG Galaxy, Rockstar) are under **Launchers** in
Lutris's sidebar: open one there to install it. To add Battle.net or Rockstar games, sign in to them from Lutris's
sources. A Rockstar game installs in the Rockstar Games Launcher, which Lutris opens for it; once it's installed,
**Play** in Lutris starts the game (through the launcher).

To have Lutris start in the tray when you log in, add it in **Settings → Startup** (**Add an app**).

## While you play

- **Sound follows focus**: a game's sound mutes while you're in another window, and comes back when you return.
- **Alt+Tab** away from a fullscreen game minimizes it, like on Windows. It comes back fullscreen, also when you
  switch between it and a fullscreen video.
- **Store launchers tidy up**: when you close a game, its launcher closes too (after it has uploaded your saves), and
  so does Steam if its window wasn't open.
- When a game wants your attention, you get a notification. Click it to go back.
- Updates and background checks wait until you've finished playing.
- **HDR**: a game you start on a screen that supports HDR can offer HDR in its own settings (turn it on there). On
  any other screen it runs as usual. To keep one game in SDR, add `PROTON_ENABLE_HDR=0 %command%` to its launch options
  in Steam; to turn this off for every game, Settings has "HDR for games on an HDR screen". So that Steam's overlay
  (Shift+Tab, in-game purchases) works in those games, Steam's default Proton is GE-Proton, which AgrOS installs and
  keeps up to date, each release once it's 3 days old and never one its maker marked "do not use" (a Proton you
  picked yourself, as the default or for one game,
  stays as it is). The overlay is as bright as your desktop in an HDR game (Steam alone draws it much dimmer, greyed
  out on a bright screen); to leave it as Steam draws it in one game, add `AGROS_OVERLAY_WHITE=0 %command%` to its
  launch options. Games outside Steam use the latest GE-Proton too: Lutris's games (one set to CachyOS's Proton or
  to an older GE-Proton is moved to it; pick another Wine to keep one off it) and a Windows program you double-click
  (Faugus).

## MangoHud

To show FPS and temperatures over every game, turn on **Settings → Features → MangoHud in every game**; it shows from
the next game you start. For one game only, leave that off and add `mangohud %command%` to the game's launch options
in Steam (or turn MangoHud on in Lutris's game options); `MANGOHUD=0 %command%` keeps one game without it while the
setting is on. GOverlay sets up what it shows.

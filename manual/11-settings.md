# Settings

## Settings

Open **Settings** from the app menu. Changes apply straight away. The search box at the top finds a setting on any
page.

- **Home**: the settings most looked for
- **Look & feel**: **Wallpaper & style** (the wallpaper, with a ring around the one in use, color scheme, light, dark
  or AMOLED black, fonts, gaps, borders, rounded corners and transparency), **Windows** (floating or tiling, focus on
  click or hover, cascading new windows, title bars) and **Panels** (the bar, dashboard, sidebar and quick settings,
  the app menu, the lock screen, idle and sleep, the power menu)
- **Devices**: **Display** (each screen's resolution and refresh rate, scale and position, which one is the main
  screen, HDR, night light, and turning one off), **Audio**, **Mouse & keyboard** (mouse DPI, acceleration and speed,
  natural scrolling, the touchpad, key repeat, and the keyboard layout: it asks for your password, as it's the whole
  PC's, the login screen's too; mouse DPI sets Logitech mice through Solaar, and says so when there's none),
  **Connected devices** and **Network**
- **Apps & shortcuts**: **Apps**, **Startup** (which apps start when you log in: none until you add them with **Add an
  app**; switch one you added off to take it out again. Lutris, Proton VPN, Solaar and ArtCraft start quietly, in their
  tray) and **Shortcuts** (every shortcut: click **+** next to one and press the new keys; one used twice shows in
  red; the fixed ones at the bottom can't be changed, but show so you don't pick their keys)
- **System**: **Updates** (see [Updates](12-updates.md)), **AgrOS** (check your system, see [Troubleshooting](14-troubleshooting.md); save or restore your accounts, see
  [Your accounts](13-accounts.md); install the hardware apps or VMware Workstation; each runs right there, its
  progress below, and a dialog asks for a password or passphrase), **Features** (low input lag in games, how games and their
  launchers behave, and each of AgrOS's changes to the desktop and Lutris, which you can turn off one by one: click
  a list's heading to open it), **Services** (notifications, the media player, volume, the battery warning),
  **Language & region** (the weather place and units, the date, time and time zone), **People** (the accounts on this
  PC: an administrator adds or removes a person, makes one an administrator), **Manual** (this manual), **Advanced** (every other option the
  shell has) and **About**

A setting you've changed has a ↺ button that puts it back as AgrOS set it; not the ones kept by the system or by
Caelestia (the window mode, the keyboard layout, the wallpaper and colors): pick those again. A note under a setting
says where AgrOS relies on it.

## Screen off, sleep and power off

**Settings → Power & sleep** sets how long the PC waits, untouched, before it turns the screens off (10 minutes at
first), before it sleeps (30 minutes) and before it shuts down (**Never** at first; it counts only when it's sooner than
sleep, and not while sound plays). A laptop has two more for when it's on battery (5 and 15). Pick **Never** to keep
one from happening. Whether it locks before sleeping, and stays awake while sound plays, are there too. The full list
of idle steps is under **Advanced**, as JSON.

## Quick settings and the time zone

Quick settings (the screen's bottom-right corner, or **Super+K** with the other panels) hold sound, network and
Bluetooth.

On **Settings → Language & region**, turn on **Set the time zone automatically** and the time zone follows the
weather location (or your internet connection, when that's automatic), set at every login without asking for your
password.

## Hibernate on a laptop

Out of the box a laptop's sleep only suspends, which slowly drains the battery: left asleep in a bag, it can run flat
and lose what was open. On a laptop, Settings has **Hibernate before the battery runs out** (under **Panels**, **Idle and
sleep**). Turn it on and a terminal asks for an administrator's password, then sets it up: a swap
file as big as the memory (it needs that much free space on the disk, and 5 GB more). From then on a sleeping laptop
saves everything to the disk and turns off before its battery is empty, and starts where it left off. Turning the switch
off takes the swap file away again. In a terminal: `agros-hibernate enable`, `disable` and `status`.

## Night light

Off by default. Turn on **Settings → Display → Night light** and the screens turn warmer after sunset, where your
weather place is (or, with none, where your PC finds you on the network). When it can't tell where you are, the switch
says **Location unknown**: set **From** and **To**, or a weather place. **Warmth at night** sets how warm (lower is
warmer), and **From** and **To** set fixed hours instead of sunset and sunrise (like 21:00 and 07:00). Changes show
straight away. To set your location by hand, see
`~/.config/gammastep/config.ini`.

## Screens

Every screen runs at its own resolution and its fastest refresh rate, without you doing anything. To change that, use
the **Display** page of Settings. To arrange your screens, drag them into place in the picture at the top of the
page, as on Windows: one to the left of or above another is fine, AgrOS moves the whole layout so none ends up at
negative coordinates (where Proton games aim the mouse somewhere else than the pointer). A screen you haven't placed
goes to the right of the others.

When you change a screen's resolution, scale or orientation, Settings asks **Keep these display settings?** at the
bottom. Press **Keep** within 15 seconds, or it goes back as it was by itself (also when the screen shows nothing, or
Settings is closed). **Revert** puts it back at once.

### HDR

A screen that supports HDR has an **HDR** option among its settings on the Display page (click it to open it):

- **HDR**: *Automatic* keeps the desktop in SDR and switches to HDR while a fullscreen game or video in HDR asks for
  it. *Always* shows the whole desktop in HDR.
- **Desktop brightness in HDR**: how bright the desktop is with HDR always on. The screen changes as you move the
  slider. (The monitor's own brightness buttons are usually locked in HDR.)
- **White** and **Black**: what your screen can really show, its brightest and its darkest. Games and HDR video are told
  these, so they don't blow out highlights or crush shadows. Set them the way a game's HDR screen does: with HDR on
  Always, press **Calibrate**, and move the slider until the AgrOS logo is barely visible, first on white, then on
  black. Press Done to keep them, Esc to cancel.
- **Gamma in HDR**, **Color range in HDR**, **Tone match in HDR** and **Color in HDR**: how the desktop's dark
  tones and colors are shown in HDR.

## Default apps

**Apps** in Settings has two lists. Caelestia's **Default applications** are what the shell itself opens (its
terminal, its media player for recordings, its file manager). **Default apps for files and links** below them are the
whole desktop's: which app opens a web link, an email link, a video, music, a picture, a PDF or a text file, from the
file manager and from every other app. Each lists the installed apps that can open it.

## Accessibility

**Mouse & keyboard → Accessibility** has a bigger **Pointer size**, a bigger **App text size** for GTK and Qt apps
(each app as it opens again; the shell's own text size is under **Wallpaper & style**) and **Reduce motion**, which
turns the animations of windows, workspaces and the shell's panels off.

## Keyboard layout

Your layout is the one you picked in the installer. Change it under **Mouse & keyboard** in Settings: pick it from
the list by name. To type in two languages, pick a **Second layout** too: **Alt+Shift** switches between them, as on
Windows.

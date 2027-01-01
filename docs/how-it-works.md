<p align="center">
  <img src="../.local/share/icons/hicolor/scalable/apps/agros-logo.svg" alt="AgrOS logo" width="160">
</p>

# How AgrOS works

AgrOS is a whole desktop installed in one go, on top of CachyOS. You get Hyprland (Lua config) with the
[Caelestia](https://github.com/caelestia-dots/shell) shell, patched with a dock and other changes, and a
Caelestia-style login screen. It comes with fixes for games, tray apps and the keyboard, every app below with its
settings. It's made for two machines: a Lenovo Legion Pro 7 (Gen 10) laptop and a
desktop (RTX 2060, external monitor). Things that depend on the hardware check for it, so the same install works on
both. The files are laid out like `$HOME`; `packages/` turns them into pacman packages.

**What's not in this repo:** your personal data, meaning logins, keys, your browser profile and bookmarks (they travel
encrypted on your USB stick, see below), and wallpapers: the default is Caelestia's own. The logo, three leaves drawn in
one line width, is `agros-logo` (#bec4ee, `.local/share/icons/hicolor/scalable/apps`), installed with the icons in
`/usr/share/icons`, so every install has it.

Laptop settings and lighting are in a separate repo: **legion-control-linux**.

## Install AgrOS

1. **Boot the AgrOS ISO** ([agros-iso](https://github.com/CrimzoAgra/agros-iso): CachyOS's installer, with AgrOS's
   package list) and install as usual. There's no desktop to pick: the installer installs `agros-desktop`, AgrOS's
   meta package, from the `[agros]` repo, alongside CachyOS's base. pacman puts in exactly the final set of packages
   in one go; nothing is installed only to be taken away again, and nothing is built during the install.
2. Reboot and log in. At your first login, `caelestia-prepare.service` (`caelestia-start --prepare`) builds
   Caelestia's overlay and sets its wallpaper and colours before Hyprland starts, so the shell comes up at once
   (`agros-welcome`, which waits for the shell and then for `caelestia-start` to let go of the overlay's lock, does
   both if that failed, and moves the shell onto the overlay). `agros-welcome` does the rest of
   what's per user: LibreWolf's settings, the Flatpaks (Nuvio and ArtCraft, the everyday apps'), VSCodium's
   extensions and Claude Code's plugins. One notification of its own says so as it goes: "Setting up your apps…" (low
   urgency) as it starts, replaced (`notify-send -r`, only while the same notification server is up: Caelestia numbers
   its notifications from 1 again when it restarts) by "AgrOS is ready", or by what didn't finish; nothing at a later
   login that only makes the offer again. LibreWolf's step comes first (opened in the first minutes, its settings
   waited for the next login); offline (`nmcli networking connectivity check`, as the installer's), the downloads wait
   for the internet, said in that notification, checked every 5 s for up to 10 minutes and going on the moment it's
   back; LibreWolf open, its step runs again once it's closed (up to 15 minutes). Still offline or open after that: at
   the next login.
3. **The one thing you run:** its notification offers *Restore accounts*: its buttons open Settings → AgrOS, where
   **Restore accounts** runs `agros-personal` (plug in your USB stick first; [Your accounts](#your-accounts)). The offer comes back at each login until it's answered
   (`~/.local/state/agros/offered`); an account set up before it did (its `done` there, without the `offer-sent` mark
   the offer leaves) isn't offered it again.

The same notification offers *Hardware apps* (`agros-welcome --system`, Settings → AgrOS's **Install hardware apps**). It installs the apps for
the hardware that's plugged in: Boxflat (Moza), OpenRazer + Polychromatic (Razer), Solaar (Logitech),
OpenTabletDriver (tablets), the Legion's camera switch and, with an NVIDIA card, `agros-nvidia`. In a terminal it then asks whether to build VMware Workstation from the AUR too (its license forbids passing it on;
no by default); from Settings, VMware has its own **Install** row there (`agros-welcome --vmware`).

Before reinstalling, put this PC's accounts on the USB stick: `agros-personal --save` (encrypted with a passphrase
you pick; never in the repo).

Already on CachyOS (only CachyOS: `agros-desktop` needs packages from its repos, such as `cachyos-gaming-meta`, `paru`
and `vscodium`): add the `[agros]` repo, trust `ci/agros.asc` and install `agros-keyring agros-desktop`, as in the
manual's [Installing](../manual/02-installing.md#already-running-cachyos). `agros-greeter` takes over the display
manager (the one it replaced is noted, and turned back on by its removal).

More people: each account made with `useradd -m` (uid 1000 and up, a login shell) gets `/etc/skel` and is one of
AgrOS's users (`agros-each-user --list`): the pacman hooks and the boot's update serve each, the login screen lists
them, and its first login runs `agros-welcome`. Only `wheel` members are offered the system's part (`agros-welcome
--system`, Settings' Updates page's "Update now"): another account can't sudo. An account made before AgrOS was
installed (CachyOS with AgrOS added) takes `/etc/skel` with `agros-adopt-settings`: each of its files that one replaces
backed up first in `~/agros-settings-backup-<date>/` (`--list` names them, nothing changed)

### How it's packaged

The same structure as CachyOS, EndeavourOS or Garuda: a signed pacman repo of AgrOS's own packages, built by CI from
this repo (`ci/build-repo.sh`, `.github/workflows/ci.yml`) and published on GitHub Pages:

```ini
[agros]
SigLevel = Required DatabaseRequired
Server = https://crimzoagra.github.io/agros/$arch
Server = https://pub-f1a3a482900748e8b69cd81361ab96e1.r2.dev/repo/$arch
```

Its database is signed too, and required to be (`DatabaseRequired`: pacman's default takes an unsigned one, so a
server could list packages CI never put together).

A package whose version hasn't changed keeps the file already published. An AUR package rebuilt against other
libraries than the published one (a library it loads renamed: sndio's `libsndio.so.7` to `.so.9`) goes out as the next
release of its version instead (`1.0.0-1` to `1.0.0-1.1`, its package repacked, not built again): under the same name,
machines that had it kept the old build, as pacman installs no version it already has. Each later build of that
version is compared with that release and kept as it, and the AUR's next version starts plain again. Machines don't
take a library's update that would break one of these before its rebuild is out (the upstream gate's `soname-hold`,
below). A published build listed in `ci/republish.txt` (one known to be wrong) goes out again the same way, rebuilt.

Everything is built for any x86-64 machine, with Arch's flags (`-march=x86-64 -mtune=generic -O2`): the build
container has CachyOS's packages, and its `makepkg.conf` builds for the CPU it runs on (`-march=native`, Rust's
`target-cpu=native`). `build-repo.sh` puts Arch's flags back and stops if a native one is left. On 26 November 2026
the runner's AVX-512 got into `agros-hyprbars`, and Hyprland crashed loading it on CPUs without it (most of Intel's).
A project's own build files can still ask for the build machine's CPU, so each package built in that run (not yet
signed) also has its programs and libraries disassembled, in parallel: one with AVX-512 in it is taken out and the
published one kept, as for a failed build.

The second server is a mirror on Cloudflare R2 (the bucket agros-iso's ISO is downloaded from, under `repo/x86_64`), so
a GitHub Pages outage doesn't stop every machine's updates: pacman tries Pages first and the mirror only when Pages
fails. `.github/workflows/mirror.yml` fills it after each CI run on `main`, also one that failed after Pages was
deployed (and by hand): `ci/mirror.sh` downloads what Pages publishes (the database and `agros.files` with their
`.tar.gz` copies, every package the database lists, `agros-approved`, `agros-arch-ok`, each with its `.sig` where
published), checks every signature against `ci/agros.asc` alone (the database's required), then `rclone` uploads the
packages first and the database last, and only then removes what the repo no longer has: a mirror mid-update never lists
a package it doesn't have. Only the current set is kept (R2's free 10 GB; the repo is about 190 MB). It needs the same
four secrets as agros-iso's ISO upload, `R2_ACCOUNT_ID`, `R2_ACCESS_KEY_ID`, `R2_SECRET_ACCESS_KEY` and `R2_BUCKET`, set
on this repo too (secrets are per repo); without them it says so (a warning) and does nothing. `update-gate`'s approved
list, the boot's copy of `agros-arch-ok` and agros-iso's gate try each of `[agros]`'s servers in turn (Pages down: the
mirror's).

agros-iso's `pacman.conf` files have both the `SigLevel` line and the mirror. On a machine installed before them,
`agros-system`'s install adds each under `[agros]` where it's missing (a `SigLevel` of yours stays; a `#Server =` line
of yours for the mirror counts, not added again), and its removal takes them out.

#### Two rings: testing first, then everyone

Pages holds the repo twice. Every build CI puts out goes to the **testing ring**, `x86_64-testing/`; the **stable
ring**, `x86_64/` (every machine by default, new installs, the ISO), gets a testing set only once it has been there 24
hours with no newer build replacing it, or when the owner promotes it by hand. A push that reverts a bad build is a
newer build: its 24 hours start over, and the bad one never reaches the stable ring.

- **Which ring a machine is on** is pacman.conf's: `[agros]`'s `Server` lines end in `$arch` or `$arch-testing` (pacman
  makes that `x86_64-testing`). Settings > Region and services > Updates, "Get updates early (testing)" (off by default;
  `updates.testing` in the schema), runs `agros-ring set true|false` through `pkexec`, which moves Pages' and R2's lines
  to that ring and leaves any other server line as it is (`agros-ring get` is the row's value). Everything that reads
  the servers follows it: pacman, `update-gate`'s approved list, the boot's copies of `agros-arch-ok` and
  `agros-aur-maintainers`, the pause below. `agros-system`'s `agros_repo` adds the mirror in the ring the Pages line is
  in and takes either out at removal; `auto-update`'s `conf_repair` and `pacman-rotated` don't look at the path. A
  pacman.conf merged whole from a `.pacnew` comes back on the stable ring. Back to stable, what's installed stays until
  the stable ring catches up (pacman never goes back a version).
- **CI** (`ci.yml`) reads its own records back from the testing ring (`ci/rings.sh latest`, its `*ring` step: the
  approved list, the day Arch passed, the AUR maintainers, the kept packages, `ci/newer.sh`'s "never over a newer
  commit"), falling back to the stable ring while there is no testing ring yet. The release writes
  `agros-testing-since` (`ci/rings.sh since`: "<epoch> <fingerprint>" of the set's package file names and approved list;
  the time published before kept while the set is the same, so the daily run of an unchanged commit doesn't restart
  the clock), signed with the rest. The publish job (`ci/rings.sh publish`) puts this run's signed set out as the
  testing ring and the stable ring beside it as published, fetched with `ci/mirror.sh fetch` (every signature checked
  against `ci/agros.asc`; a new repo with none yet: the testing set), testing's `agros-arch-ok` and `agros-pass-time`
  over the stable ring's (whether AgrOS's checks pass on Arch is CI's word, not a build's: `agros-check`'s 10 days, the
  ISO's day).
- **Promotion** is `.github/workflows/rings.yml`, every 2 hours: `ci/rings.sh due` looks at the two rings'
  `agros-testing-since` (cheap: the deploying job, an environment deployment each time, runs only when one is due), then
  `ci/rings.sh promote` fetches both rings with every signature checked, requires testing's `agros-testing-since` signed
  and 24 hours old (`AGROS_SOAK_HOURS`), and puts testing's set out as the stable ring too, byte for byte: nothing is
  signed, so nothing is re-signed that the sign job didn't sign. `ci/newer.sh` with `AGROS_COMMIT` (testing's commit)
  refuses it when the stable ring is a newer commit's. By hand: Actions > Rings > Run workflow, `promote`, with testing's
  commit (7 characters or more: the set is promoted only if testing still has that commit's, whatever its age). The
  ISO's start (`iso`, which was CI's) follows a promotion: agros-iso builds from the stable ring; its own day check
  (`agros-pass-time`) is what stops an ISO while an Arch update breaks the tests.
- **One deploy at a time**: every Pages deploy puts the whole site out, so CI's publish job and the rings workflow's
  jobs share the concurrency group `pages` (none cancelled) and each reads the site just before its deploy, never
  putting back a site from before the other's change.
- **The mirror** copies both rings, to `repo/x86_64` and `repo/x86_64-testing`, after each CI run and each rings run.
- **The weekly status** reads CI's records from the testing ring, says a failed rings run (its `iso` job alone: the
  ISO's start), and says when the stable ring's build came to testing a week or more ago while testing has newer ones
  (each push restarts the 24 hours: then promote by hand).

#### Pausing AgrOS's updates for every machine

Actions > Rings > Run workflow, `pause` (days, 1 to 14, and why), or `unpause`. The pause job writes `agros-pause`
("<until, Unix time>" and the reason, a line each), signs it with AgrOS's key in its one signing step
(`ci/sign-repo.sh --file`, nothing but the checkout before it), then puts the site out again as published with it in
the stable ring (or without it). It is the stable ring's alone: a promotion keeps it, and the testing ring never has
one, so a fix can still be tried there. On a machine (`agros-ring paused`): fetched from `[agros]`'s servers in turn
and kept (`/var/lib/agros/agros-pause`, or `~/.cache/agros-pause` for an account's own checks), a server's 404 taking
it away and none answering keeping the copy; honoured only with a good signature by AgrOS's key (`gpgv` against
`agros-keyring`'s key alone, as `update-gate`'s list) and until its end. A forged or unsigned one is said and passed
over; a genuine one replayed later is past its end, so no one can stop updates for longer than the owner did. While it
holds, `update-gate` adds every `[agros]` package to `IgnorePkg` and keeps the gate's Include (Hyprland's set held), its
dry run holding what would break with them, and says "AgrOS's own updates and Hyprland's (AgrOS paused them ...)";
`update-first` doesn't install AgrOS's update code first. Arch's and CachyOS's updates, security fixes among them, go
on: the pause is for a bad AgrOS build, not a stop of everything. The boot's download and Settings' Updates look it up
first (`agros-ring paused`), the shutdown's install reads the copy (`--offline`, no more than the boot saw).
`agros-check` notes it, Settings' Updates says it under its title, `agros-report` puts it in `system.txt`.

| Package | What it is |
|---|---|
| `agros-desktop` | The meta package: every package the desktop is made of (Hyprland, Caelestia, the apps, PipeWire with its JACK, gvfs for File Explorer's drives, USB sticks and Recycle Bin, fonts, themes). Hardware apps are optional |
| `agros-hyprland-settings` | The settings every new account gets (`/etc/skel`): Caelestia's own configs (its dots, pinned), AgrOS's over them (everything in `.config`), launcher entries, LibreWolf settings, the wallpaper, and every version each of these has had (`/usr/share/agros/skel-versions`, from the repo's and Caelestia's git history); fonts and icons system-wide |
| `agros-scripts` | The programs in `.local/bin` and the data they use, in `/usr/lib/agros`, linked into each home (by links in `/etc/skel` for new accounts; `agros-links` adds new ones at every login, before the desktop starts, and for each user right after an update of `agros-scripts` or `agros-hyprland-settings` (a pacman hook), and copies in once each config file, launcher entry, LibreWolf setting and wallpaper an update added to `/etc/skel` (or an account not made from it lacks), and updates the settings you never edited; `agros-drives` mounts the games drives and adds their Steam libraries at every login) |
| `agros-system` | The update at every boot (downloaded and AUR apps built at boot, installed at shutdown with firmware), pacman hooks that bring AgrOS's new settings to each user and rebuild each user's Caelestia overlay and hyprbars and check the Hyprland config, Bluetooth and the screens back on after sleep, the ananicy rule, the keyring, the night light's, Maps' and time zone's permissions (geoclue, polkit), an admin mounting an internal drive without the password (polkit, for `agros-drives`), folder icons that follow the colour scheme (a sudoers rule for `papirus-folders` alone), mDNS from Avahi alone (resolved's off: the two clashed over the computer's name), UFW's logging off (once), the upstream gate (Hyprland's updates held until AgrOS's CI has checked them, and a pacman run refused that would take away a library a held one loads), the files never unpacked (NoExtract), the packages AgrOS dropped removed after an update, AgrOS's name in `/etc/os-release`, a VMware VM's screen following its window (VMware's tools) |
| `agros-greeter` | The Caelestia-style login screen for greetd, its PAM service following the system's, `login-reset` |
| `agros-boot` | The hidden boot menu in AgrOS's GRUB theme (`grub-theme/`, its pictures and fonts made by `make.sh`), AgrOS's splash set, with shutdown titles, no text at boot or shutdown (behind the splash), screens in their best mode from boot |
| `agros-splash` | AgrOS's boot splash (Plymouth): its leaves drawn and gone again, the frames made from the installer's animation by `frames/make.sh`; on the live ISO too |
| `agros-hyprbars` | The title bar plugin, hyprbars, with AgrOS's patch, built in CI for the Hyprland there (one CI's tests hold back: its last build, for the approved one, kept), in place of the AUR's plain one: the live USB's, and an installed system's until its account's own build is made |
| `agros-nvidia`, `agros-camera-switch` | NVIDIA driver loaded early; the Legion's camera switch |
| `agros-welcome` | The first-login step above |
| `agros-keyring` | The repo's signing key |
| `agros-vmware` | In a VMware VM, the desktop on its virtual graphics card: a shim that lets Hyprland and the login screen use its buffers (only there, only with `vmwgfx`; Hyprland gets it from a drop-in for its uwsm unit, `wayland-wm@hyprland.desktop.service.d`, so no app started through uwsm loads it) |
| `agros-overlay-white` | Steam's overlay as bright as the desktop in an HDR game: a Vulkan layer that changes the one number Steam's own layer draws its white with (203 nits, fixed) for the screen's desktop white; `game-hdr` copies it into Flathub's Steam and names it for the Proton games it starts in HDR |
| `agros-apps` | AgrOS's own apps, in Rust with GTK 4, in place of GNOME's: Calculator (`agros-calculator`, libqalculate's maths as in Caelestia's launcher, through a small C++ bridge; the answer as you type, a history to click answers back from, the keypad's decimal key in your language's sign; Basic, Scientific (degrees or radians) and Programmer (hexadecimal, decimal, octal and binary at once, bitwise operators) modes, the last one kept in `~/.local/state/agros/calculator`; a portrait window, floating at its own size in either window mode, `user/apps.lua`), Weather (`agros-weather`: now, the next 24 hours and 10 days from Open-Meteo, through libsoup, every 15 minutes; for Caelestia's own place, its `services.weatherLocation` and units, a `lat,lon` named by the town OpenStreetMap's Nominatim finds there, and for the places you add by name, kept in `~/.config/agros/weather-places.json`) Clocks (`agros-clocks`: the time here and in places you add, from the system's time zones; alarms, each a systemd user timer it writes, `~/.config/systemd/user/agros-alarm-<id>.timer`, so they ring with the app closed and after a restart, as `agros-clocks --ring`: the alarm sound over and over and a notification with Stop and Snooze, never a window, which would take a fullscreen game's focus; a stopwatch with laps; a timer, a transient `systemd-run` timer, ringing the same way; 12 or 24 hours as Caelestia's `services.clockFormat`; a portrait window, floating, as Calculator's), System Logs (`agros-logs`: the journal through `journalctl --output=json`, newest first, 500 at a time: important (errors and worse), all, your apps' (`--user`), the system's, the kernel's, or security's (auth and authpriv); this boot or an earlier one; searched with journalctl's `--grep`, any case; a row opened shows the whole message, when, its priority, process and unit; what your account may read: an administrator's, `wheel`, the whole system's), Text Editor (`agros-text-editor`, plain text's default: files in tabs of one window, as Open With and the command line give them; saved over the old file only once the new one is whole, its permissions kept; find and replace, any case or this case; long lines wrapped or not; the cursor's line and column; text that isn't UTF-8 read as Latin-1, saved as UTF-8), Archives (`agros-archives`, File Roller's arguments too: an archive's folders browsed, 7-Zip's listing or bsdtar's for a tar; all of it extracted where you pick, through `agros-extract --to`, or the items picked with their paths; a file in it opened in its app from `$XDG_RUNTIME_DIR`; a password asked for when its names or files are locked; Compress packs files as zip, 7z (names hidden too when locked), tar.gz or tar.xz), Scanner (`agros-scanner`: the scanners SANE finds, `scanimage -L`, network ones through `sane-airscan`; a page at the mode, resolution and source picked, every page from a feeder; pages taken out; saved as one PDF, cairo's, each page its scanned size, a photo kept as the JPEG it was scanned as inside it, or as images), Camera (`agros-camera`: GStreamer's cameras, PipeWire's kept over V4L2's own of the same one; a photo, PNG, in `~/Pictures/Camera`, the picture shown rendered; a video, VP8 and the microphone in Opus in WebM, in `~/Videos/Camera`, its end written when it's stopped or the window's closed; cameras plugged in picked up; `AGROS_CAMERA_SOURCE` a stand-in), Maps (`agros-maps`, laid out as Google Maps: OpenStreetMap's map through libshumate, the whole window, no frame; a floating search bar, suggestions as you type from Photon (komoot's OpenStreetMap search, nearest the view first), that opens into a side panel; a place's page: what it is, its address, and from Nominatim its opening hours, phone, website, Wikipedia; Directions, Save, Share (an openstreetmap.org link copied) and OSM; right-click or long-press drops a pin, its address looked up; directions by car, bike or on foot from OSRM (FOSSGIS's servers, openstreetmap.org's own), the alternatives in grey, every turn listed, from "Your location" by default; nearby chips (restaurants, cafés, groceries, fuel, pharmacies, hotels, parking, ATMs) through Overpass in the part of the map you see, Photon's tag search when Overpass is busy (only places with the word in their name, said so); looks: Standard, Satellite (EOX's Sentinel-2 cloudless), Terrain (OpenTopoMap), Cycling (CyclOSM), Humanitarian; your location from geoclue, which `agros-system`'s geoclue config lets it ask; saved places in `~/.config/agros/maps-saved.json`, stars on the map; the view and look kept in `~/.local/state/agros/maps`, else Caelestia's `weatherLocation` when it's a `lat,lon`) and Disks (`agros-disks`: udisks2 over D-Bus; drives, disks udisks has no drive for, as an NVMe it doesn't tie to its drive, and disk images; each one's volumes and free space; SMART health and temperature; mount, open, unmount, unlock and lock LUKS, format, delete, a partition made in free space, a whole disk formatted as one GPT partition, safely remove; anything that erases asked about first, Cancel the default; udisks' polkit rules ask for the password; kept up to date by udisks' signals; GNOME's Disks retired) and File Explorer (`agros-files`, as Windows 11's: folders in tabs (Ctrl+T, Ctrl+W, middle-click a folder or a tab, dragged to reorder; files held over a tab for half a second show it, dropped on it go into its folder, as Windows) and windows (Ctrl+N); back, forward, up and the clickable path (Ctrl+L, Alt+D or F4 to type one: `~`, a path or a URI; Home and This PC by name), searching the folder and every folder in it as you type (a thread walks them, `*` and `?` wildcards; a Folder column); Home (Quick access: your Documents, Downloads... and the folders you pin, GTK's bookmarks as Thunar's; Recent: GTK's recent files) and This PC (your folders, the drives with how full each is, mounting and ejecting them through gvfs); Details (Name, Date modified, Type, Size, sorted by a click, folders first), Medium or Large icons with thumbnails (tumbler's, through its D-Bus `Thumbnailer1`, cached as the freedesktop spec has them); the details pane (Alt+P: a picture, a text file's start, its type, size and dates); New folder or text document named at once, cut, copy and paste (the clipboard as GNOME's `x-special/gnome-copied-files` and a URI list, so other file managers' copies paste here and back), drag and drop (Ctrl copies, Shift moves, across drives copies; a press on a file drags it, a box selection only from the empty space between, as Windows: under Hyprland GTK started both), Replace, Skip or Keep both when a name's taken, "name - Copy" pasted into the same folder; each copy or move a card with its progress and Cancel; delete to the Recycle Bin (gvfs's `trash:///`, Restore, Empty, Original location and Date deleted columns), Shift+Delete for good, asked about; Ctrl+Z and Ctrl+Y undo and redo copies, moves, deletes, renames and new items; Properties (size and what's inside counted on a thread, dates, Read-only, the app it opens with and Change…), Open with (the apps for its type, always or once); Compress to ZIP file (7-Zip) and Extract all (`agros-extract --no-open --to`), Set as desktop background (`caelestia wallpaper`), Open in Terminal (foot), Copy as path; apps' "Show in folder" and "Open containing folder" (`org.freedesktop.FileManager1`: ShowItems, ShowFolders, ShowItemProperties, owned by the running one, else D-Bus starts it); the view, sort, hidden items (Ctrl+H), extensions and the pane kept in `~/.config/agros/files.json`; files changed by other apps (a download finishing) shown afresh: GtkDirectoryList sees files come and go only, so a directory monitor's "changes done" re-reads that row). One Cargo workspace in the package's folder; `agros-theme`, the apps' shared crate, turns Caelestia's colours (`~/.local/state/caelestia/scheme.json`) and fonts (`shell.json`) into GTK CSS and follows both live, falling back to the switcher's dark colours, with the Settings app's AMOLED black (`look.amoled`, as the shell's and `amoled-apps`') followed live too, laid out as Caelestia's Settings app (Nexus) is, from its tokens: a page framed by the window, text in its point sizes, filled icons, rows grouped 4 px apart with 28 px round ends; no GTK title bar (hyprbars draws it). Its Rust tests run in the PKGBUILD's `check()` as CI builds it, with Rust, GTK 4, libqalculate, libsoup, libshumate and GStreamer installed for the build (gst-plugins-base and -good: Camera's test records a test picture and sound to WebM) |
| `agros-wine` | One Wine: CachyOS's (`wine-cachyos-opt`, in `/opt`) first on the PATH (`profile.d`, fish's `vendor_conf.d`, `environment.d`), standing in for Arch's `wine` that `winetricks` needs (provides it, no conflict: a machine that has Arch's keeps updating, with it unused; `agros-desktop` lists this before the gaming packages, so new installs never get Arch's, ~600 MB, nor its Mono and Gecko, ~430 MB). Wine fetches Mono or Gecko itself when a program needs them; a double-clicked `.exe` opens in Faugus Launcher (Proton) |

The AUR packages AgrOS uses (`aur/packages.txt`: Caelestia, darkly, ...) are built into the same
repo. Quickshell is built first, on its own, with AgrOS's fix (`packages/agros-system/aur-patches/quickshell-git.patch`,
added by `aur-agros-patch`, its pkgrel a `.<rel>` above the AUR's, raised when what it adds changes; stripped, as Arch's
own packages are). Without it, a window that closed while Quickshell was asking Hyprland for the window list came back
from the late answer and stayed listed for good (a game quit, its icon left in the dock); and a window capture (the
dock's previews, the window peek) asked for a window that had just closed (a force quit, a game quitting) got the whole
shell dropped by Hyprland 0.57.2, which made no frame for it and then took Quickshell's destroy() of that frame for a
request on an unknown object: the bar, wallpaper and all gone until restarted (Hyprland's own fix, 8517a7a, is in no
release yet). Quickshell now destroys a frame only once Hyprland has answered it. The boot's rebuild on a new Qt
(`auto-update-aur`) adds the same fix, and a patch that no longer applies fails the build rather than going out without
it. Its AUR build files, then its own sources (Quickshell's git server, `makepkg --verifysource`), are fetched before
the build, each tried three times a minute apart; one still failing holds it saying which, not that the fix failed.
CachyOS's installer is built there too: `cachyos-calamares-next` rebuilt with AgrOS's changes (the live ISO installs it
from `[agros]`; among them, an EFI partition already on the disk checked against the minimum size, agros-iso's 64 MB,
not the 512 MB a new one gets, so it installs beside Windows' 100 MB one): its version is CachyOS's with a `.N` after
the pkgrel (`calamares_rel` in `ci/build-repo.sh`), raised with any change to AgrOS's changes or to the pins below,
beside their new checksum (`calamares_sum`, over both), or CI fails. A build whose settings name a module it wasn't
built with (CMake leaves one out unsaid when its library is missing, and the installer stopped at that step) is held,
the published one kept. CachyOS's recipe for it is taken at a fixed commit of CachyOS-PKGBUILDS (`calamares_pkgbuild`),
and the installer's code at a fixed commit of its `cachyos-dev` branch (`calamares_src`), not their newest: their changes
reach AgrOS's installer only once looked at, the pins moved on and `calamares_rel` raised; the weekly status says when
either has moved. (On 2026-11-17 CachyOS moved the recipe from `cachyos-dev`, as `cachyos-calamares-next`, to `cachyos`;
that branch's installer installs every package-list group, `platform:` or not, so AgrOS's list lost its handheld kernel
group first. On 2026-12-24 they moved it back to `cachyos-dev`, as `cachyos-calamares-next` with
`cachyos-installer-libs-next`, and AgrOS followed on 2026-12-29; the live ISO asks for `calamares`, which both provide.) Most of AgrOS's own packages are
versioned by the repo's commits (one built again from the same commit with other contents fails CI: a build that isn't
reproducible); `agros-vmware`, `agros-overlay-white` and `agros-apps`, compiled, by the commits that touch
their own folder (`2.r<count>.<commit>`, `1.r<count>.<commit>`: the `2.` keeps `agros-vmware` above the `1-1`
published before, with no
epoch, whose `:` would go in the file's name); `agros-boot` by the commits that touch what it's made from (its folder,
`system/boot-video-mode`, the login screen's `screenmode.py`: `1.r<count>.<commit>`, the `1.` keeping it above the whole
repo's `r<count>` it had before), as each new version makes every boot image again (it ships a file mkinitcpio's pacman
hook watches); `agros-splash` the same way, by its own folder (`r<count>.<commit>`); `agros-hyprbars` by the
Hyprland it's built for, then the commits that touch it (`<hyprland version>.r<count>.<commit>`: a build for another
Hyprland is a new version); `agros-desktop`, `agros-welcome`,
`agros-keyring`, `agros-nvidia` and `agros-wine` have a fixed `pkgver`, raised by hand in their `PKGBUILD` with any
change to them: CI fails when one changed under a version already published. A version already published keeps the
published file (a rebuild under the same name read as corrupted in pacman's cache), except a compiled one built against
other libraries, Qt or Python than it (`built_against`): that rebuild goes out, so new installs and the ISO get one that
runs. Quickshell, Caelestia, Calamares and the other AUR packages aren't even built when nothing that would change that
has (`reused` in `ci/published.sh`; for paru's list, `aur_unchanged`, which hands paru only the ones that changed:
building all ~16 every run took 4-5 minutes, to keep the published files anyway). To change AgrOS, change this repo: CI builds and publishes the packages, and pacman updates every
machine. Settings in `/etc/skel` reach new accounts. An account that has them already gets an update's new version right
after it (`agros-links`, run for each user by `agros-system`'s pacman hook, and again at every login) where its file is
still one AgrOS shipped, byte for byte (one you never edited); one you edited is kept, AgrOS's new version put beside it
as `<file>.agros-new` (as pacman's `.pacnew`), and a notification says so once (gone once yours is updated after all,
or is AgrOS's current one: merged by hand). A program an update took away goes from each home too (its link in
`~/.local/bin`), and with Capri's (an app of her own since 2026-11-26) the app menu entry `capri-update` made for it.
All the rest of Capri as AgrOS installed her goes too, once, where that install is (`~/.local/share/capri`'s `current`
link or clone): her build still running first (5 s to close, then ended), her clone and builds (1.8 GB), her app menu and Startup entries that start AgrOS's old `capri`, her
log and its state; her data (chat and voice, her memory, her cache, WebKit's) too, unless her own app is installed (a
package, a Flatpak, an AppImage, or a menu entry of hers that isn't AgrOS's old one), which uses it. Her build tools
(rust, gtk-layer-shell, webkit2gtk-4.1, gst-plugins-good) are in `agros-retired`: removed where nothing needs them.
The settings that are yours to change, mostly through the apps that write them, are never updated, only copied in when
missing: Caelestia's `shell.json` (its settings, the weather location), the dock's pins, `mimeapps.list`,
`~/.config/autostart` (Settings > Startup), VSCodium's, Legion Control's, and `user/hosts/` (one machine's screens). One
machine's own files never reach `/etc/skel` (`package()` leaves out `caelestia/user/hosts/` and Legion Control's saved
`lenovo-profile-*.bin`, the owner's; in the repo for `dotfiles-sync` only; `tests/skel-owner.sh`). A
file `package()` changes at build time only has its current version listed (Caelestia's `execs.lua` has every version,
with the same change made, and with its night light still started, as AgrOS shipped it until 17 November 2026).

The CI needs two repository secrets: `AGROS_GPG_KEY`, AgrOS's key itself without a passphrase, kept only there (no
other copy, and no revocation certificate; the same secret in both repos); and `AGROS_ISO_TOKEN`, a fine-grained token
for `agros-iso` only with **Actions: Read and write**, which starts agros-iso's ISO build after each promotion to the
stable ring (the rings workflow's `iso` job fails without it). It also needs GitHub Pages turned on with "GitHub Actions" as its source. An optional repository
variable, `AGROS_PUBLISHED`, points the build at another published repo to compare with (default: AgrOS's newest ring,
`https://crimzoagra.github.io/agros/x86_64-testing`, or `x86_64` while that has none).

### The apps

With the Windows ones they replace in brackets:

- CachyOS gaming packages: Proton, Wine, Lutris, MangoHud, Gamescope, GOverlay; Faugus (opens an `.exe` double-clicked)
  and Protontricks as Flatpaks
- Equibop (Discord, themed with your colours: a Flatpak, `flatpak-apps`, Caelestia's theme mounted into it)
- Spotify (a Flatpak, `flatpak-apps`, system-wide: one installed for you alone before is moved)
- Every Chromium-based app (Electron's, CEF's) with Chromium's own colour management off
  (`--disable-features=WaylandWpColorManagerV1`): on an HDR screen it drew its own HDR picture over Hyprland's, washed
  out. A Flatpak's in the flags file its launcher reads (`flatpak-apps`, each login: Spotify's, Obsidian's, any from
  App Store found by its `resources.pak`), else on its menu entry's commands (`app-names`: Proton Pass); AgrOS's own
  entries for Equibop and VSCodium carry it; apps on Arch's Electron get it from `.config/electron-flags.conf`
- LibreWolf (a Flatpak, `flatpak-apps`: its profile carried over, the package install's claim on it dropped so the
  Flatpak takes it; AgrOS's overrides copied where it reads them at each login; `agros-welcome` sets up a new one's
  after the Flatpaks, started headless with `flatpak run --die-with-parent`); Nuvio and ArtCraft Launcher (Flatpaks
  from their GitHub releases)
- Bazaar (Microsoft Store): Flathub's apps to browse and install, Flatpaks only (the system's packages stay with pacman
  and AgrOS's update gate; what it installs is updated with the other Flatpaks, at boot). Its service only runs when
  it's opened (D-Bus activated); it opens `.flatpakref` files and `appstream://` links
- Proton VPN (a Flatpak, `flatpak-apps`: its account carried over, its start at login moved to it)
- With the device plugged in (`agros-welcome --system`): Boxflat (Moza Pit House), OpenRazer + Polychromatic (Razer
  Synapse), Solaar (Logitech G Hub, Logi Options+), OpenTabletDriver (tablet app)
- File Explorer (AgrOS's own, `agros-apps`' `agros-files`; Super+E, Caelestia's `config.json`'s `apps.fileExplorer`; folders'
  default, `mimeapps.list`, and the dock's pin, both moved from Thunar in a home from before once by `agros-links`,
  Thunar picked again staying; apps' "Show in folder", `org.freedesktop.FileManager1`, its too: D-Bus starts it,
  `org.agros.Files.FileManager1.service`). Thunar, Caelestia's file manager, is left out: `agros-desktop` no longer
  brings it, its archive plugin or AgrOS's Thunar plugins (`agros-thunar-usage`, gone from the repo), and
  `agros-retired` takes them off a machine from before
- Archives (AgrOS's own, `agros-apps`) + 7-Zip (WinRAR, 7-Zip; File Explorer's right-click menu: Extract all is
  `agros-extract --no-open`, Compress to ZIP file 7-Zip's). An
  archive opened (double-click: zip, rar, 7z, tar and its compressed kinds, `mimeapps.list`) goes to `agros-extract`
  instead (`.local/share/applications/agros-extract.desktop`), as Windows' Extract All: beside itself, one folder inside
  kept as it is, else the files in a folder named after the archive (" (2)" when the name's taken), then opened
  (`gio open`: folders' app, File Explorer). 7-Zip for most: it reads every RAR (libarchive, File Roller's Flatpak's, can't read RAR5's larger
  dictionaries); bsdtar for a tar. A password asked for (zenity) when one's needed. Open With → Archives still browses
  one first
- VSCodium, VS Code's open-source build (with your extensions)
- Calculator, Weather, Clocks, System Logs, Text Editor (Notepad), Archives, Scanner, Camera, Maps, Disks, Files,
  Media Player and Photos: AgrOS's own (`agros-apps`, Rust and GTK 4 in Caelestia's look), in GNOME's apps', VLC's and
  gThumb's place: the Flatpaks of them `flatpak-apps` installed in a home from before taken away, once
  (`replaced_flatpaks`; recorded in `~/.local/state/agros/flatpak-replaced`, so one you install again yourself stays, their names kept on its done list, so the run before the update doesn't install them again; their settings in `~/.var/app` kept), a plain text,
  folder, video, music or picture default (and VLC's or gThumb's dock pin) moved to AgrOS's app once (`agros-links`),
  and GNOME's Disks retired (`agros-retired`)
- Media Player (`agros-media-player`, VLC's place): GStreamer's playbin (`gst-libav`, the bad and ugly plugins, VA's
  hardware decoding), the picture through `gtk4paintablesink` (in `glsinkbin` where the sink has GL); a queue (files
  opened together, dropped, a folder's media in name order), shuffle and repeat, speed through `scaletempo` (pitch
  kept), audio tracks and subtitles (playbin's `current-audio`/`current-text` and its `text` flag; a `.srt`/`.ass`/`.vtt`
  of the same name beside the video as `suburi`), a cover from tags or the folder (`cover.jpg`...). MPRIS
  (`org.mpris.MediaPlayer2.agros-media-player`, DesktopEntry `org.agros.MediaPlayer`): the shell's media controls and
  the media keys; tag covers written to `$XDG_RUNTIME_DIR/agros-media-player` for its artUrl. Idle inhibited while a
  video plays (GTK's inhibit); full screen hides the queue, and the controls after 3 s still
- Photos (`agros-photos`, gThumb's place, after Windows' Photos): gdk-pixbuf reads the picture in a thread (glycin's
  loaders: HEIC, AVIF, JPEG XL, SVG; EXIF's orientation applied), the others in its folder in name order; zoom at the
  pointer (wheel, pinch, + and -, 0 fits, 1 is 100% of the screen's pixels), dragged when bigger; GIFs animate; details
  pane; Recycle Bin, copy, desktop background (`caelestia wallpaper set`), Show in folder (FileManager1's ShowItems),
  Open with. Its editor turns, flips and crops (a frame on a 1600 px preview, free or at a shape), adjusts exposure,
  brightness, contrast, saturation and warmth, resizes; saved at full size in a thread, into a hidden file beside the
  target then moved over it (Save asks first: gdk-pixbuf keeps no EXIF), or as a copy (PNG for a kind it can't write)
- As Flatpaks, system-wide (`flatpak-apps`: App Store the one place for your own apps): LibreOffice (Microsoft
  Office), Obsidian (OneNote), qBittorrent, Pinta (Paint), LocalSend (Nearby Sharing), Proton Pass, Mission Center
  (Task Manager), pwvucontrol (Sound Mixer), GOverlay, Steam, the Epic Games Launcher, Faugus, Protontricks, Bottles
  (Windows programs, each in a Wine of its own) and mpv (the camera test's, hidden in the menu), and Bazaar (Microsoft
  Store) itself
- VMware Workstation (`agros-welcome --vmware`, or a yes to `--system`'s question: the AUR package, its installer from a copy on archive.org, as Broadcom
  gives it only to signed-in users; checked against the package's checksum)
- Printing (CUPS, Print Settings) and scanning: Scanner (`agros-apps`) brings SANE's driverless backends
  (`sane-airscan`, eSCL: what network and most recent USB scanners speak), and `ipp-usb` (IPP over USB, started by udev
  when such a device is plugged in) lets it and CUPS reach USB ones with no driver. No printer maker's driver (HP's,
  HPLIP, went: it was one HP Deskjet's)
- balenaEtcher (Rufus), and Phone Link: scrcpy, your Android phone's screen on the computer (USB debugging on, phone
  plugged in; its screen off while mirrored, kept awake, 20 Mbit/s)
- WhatsApp, Outlook, Teams and OneDrive: use the web versions

### Your accounts

`agros-personal` covers LibreWolf's Firefox account, bookmarks, passwords, cookies and extensions; Discord (Equibop),
Spotify, Nuvio, Proton VPN (and the login keyring they keep their keys in); Lutris's store logins and the store
launchers installed in it (each one's Wine folder, so they come back installed and signed in); Steam's login and
settings; VSCodium's extensions' own data; Claude Code's account, settings, skills and memories; GitHub's login;
SteamGridDB's key (`lutris-covers`); and the weather widget's place.
`agros-personal --save` puts them, apps closed, in `dotfiles-personal.tar.gpg` on your USB stick (the removable drive
plugged in, mounted if it isn't, or the folder you name after it), encrypted with a passphrase you pick (gpg, AES-256):
a lost drive gives nothing without it. `agros-personal` decrypts it straight into place (nothing unencrypted written
anywhere else) and backs up what it replaces; the keyring opens with your old login password. It refuses while an app
whose files it brings back is open, but closes Lutris and Proton VPN when they're only in the tray (where they start at
login once you add them to Startup), asking first in a terminal. Proton VPN's start at login (your autostart entry for
it) isn't in the file: a restore that brought its account back says where to add it. It's never in the
repo (`--save` refuses a folder inside a git repo): saved logins get past your password and 2FA, and git keeps every
version. With no drive, it opens each app for you to sign in instead (LibreWolf's Firefox account brings bookmarks and
passwords through Sync) and asks the weather widget's place. Save again now and then: logins expire.

## Credits and licenses

AgrOS is GPL-3.0-or-later (`LICENSE`). It builds on [Caelestia](https://github.com/caelestia-dots) (GPL-3.0): its dots
are installed as they are, and the overlay in `.local/share/caelestia-overlay` changes its shell. It also builds on
[hyprland-plugins](https://github.com/hyprwm/hyprland-plugins)' hyprbars (BSD-3-Clause), patched by
`.local/share/hyprbars/hyprbars.patch`, and [Lutris](https://github.com/lutris/lutris) (GPL-3.0), changed by
`.local/share/lutris-overlay`. The Bangers font is under the SIL Open Font License 1.1 (`.local/share/fonts/OFL.txt`).
The default wallpaper is Caelestia's own (`assets/wallpaper.webp` in its shell).

## Layout

| Path | What's there |
|---|---|
| `packages/` | The PKGBUILDs of AgrOS's packages (and their system files: units, hooks, the boot update) |
| `aur/packages.txt`, `ci/` | The AUR packages built into `[agros]`, and the script that builds the repo |
| `system/` | Files the system packages install (Bluetooth after sleep, the screens on after sleep, the boot video mode, the ananicy rule, the night light's and Maps' location (geoclue), the time zone's and internal drives' permissions (polkit), resolved's settings, the `papirus-folders` sudoers rule, File Roller's first window wide enough for its file names, a gschema override) |
| `.config/caelestia/` | Hyprland settings (`hypr-user.lua`, `hypr-vars.lua`, `user/`) and Caelestia settings (`shell.json`; `config.json`: its command's, the screen recorder's) |
| `.config/quickshell/` | The switcher, desktop widgets, their shared colours (`common/`), and the dock's pins |
| `.local/share/caelestia-overlay/` | My changes to Caelestia's own code, patched in by `caelestia-overlay` |
| `.local/share/caelestia-greeter/` | The login screen |
| `.local/bin/` | Scripts (on user services' `PATH` through `.config/environment.d/10-local-bin.conf`, on the desktop's through `.config/uwsm/env.d/local-bin.sh`) |
| `.config/environment.d/` | `~/.local/bin` on user services' PATH; compiled game shaders kept for good (`shader-cache.conf`: the NVIDIA driver trims its cache otherwise, and Mesa keeps 1 GB only) |
| `.config/uwsm/env.d/` | `~/.local/bin` on the desktop's PATH (uwsm replaces environment.d's PATH with the login's); Qt's harmless Wayland text-input warnings silenced; `nvidia-vaapi.sh`: hardware video decoding in LibreWolf on the NVIDIA card, only when that card drives a screen; as its trade-off it sets `MOZ_DISABLE_RDD_SANDBOX=1`, so web video is decoded outside LibreWolf's RDD sandbox (the sandbox blocks the NVIDIA driver) |
| `.config/systemd/user/` | User services: game-focus, tray-keeper, the update check, lutris-library, and `service-failed@` (a notification when game-focus or tray-keeper keeps crashing) |
| `.local/share/applications/` | Launcher entries (and fixed copies of a package's own, e.g. Steam's) |
| `AGENTS.md`, `packages/AGENTS.md`, `tests/AGENTS.md`, `.agent/` | Guides for coding agents: AgrOS's rules, where things are, how to check a change (`.agent/config.md` and `local.md` for `.config/` and `.local/`, which can't hold one: they ship to users' homes). `.agent/repo-map.py` writes `.agent/REPO_MAP.md`, every file with its header's first line (not kept in git: made after each pull). An agent keeps a long task's notes in `.agent/notes/` (not in git either), so what it decided survives its context being summarised |

## Settings

Caelestia's own settings window (Nexus), with AgrOS's settings in it, in its style (app menu: the gear left of the
updates button, or "Settings": `desktop-settings.desktop`, which runs Nexus itself). It opens on Home: the settings most looked for on four cards (Look, Screens,
Windows, Sound & network), each with a button to its whole page.
- **`.local/share/caelestia-overlay/`**'s `nexus_pages` (in `patch.py`) puts AgrOS's pages among Nexus's own: Home
  (`AgrosHome.qml`), Display (`AgrosDisplay.qml`: the screens dragged into place, each one snapping to a side of
  another; the main screen, night light, each screen's mode, scale, rotation and wallpaper), Mouse & keyboard,
  Features, Startup, Windows and Shortcuts (each a page of the schema, `AgrosPage.qml`), and Updates
  (`AgrosUpdates.qml`, in Nexus's placeholder: what's waiting and "Update all", run as a systemd user unit so a shell
  restart doesn't stop it), AgrOS (`AgrosTools.qml`: the system check, save and restore accounts, the hardware apps and VMware for an
  administrator, each run there as Updates' is: in a systemd user unit of its own, `agros-tools`, its output in
  `$XDG_RUNTIME_DIR/agros-tools.log`, followed; with no terminal, `agros-welcome --system` asks the password in a
  dialog, `askpass`, and gpg its passphrase in its own) and Manual (`AgrosManual.qml`: the manual's chapters, offline,
  from `~/.local/share/agros-manual`, which agros-scripts installs; a link to another chapter opens it there). What's left of the schema's other pages, what Nexus doesn't set itself, is added at the end
  of Nexus's Wallpaper & style, Panels and Services pages (`AgrosSections.qml`). One control per kind of setting
  (`AgrosRow.qml`): a switch, buttons for a few short choices or a menu for more, a spin box or a slider, a text field,
  shortcuts as chips (+ records one, over the whole window: `AgrosKeyCapture.qml`), pictures. Changes are saved at
  once and applied together a moment after the last one; one that restarts the shell (a Features switch) waits until
  the window is closed (`AgrosSettings.qml`)
- Settings in AgrOS's words (`plain_terms`): the Panels page's Taskbar, Launcher and Utilities are **Bar**, **App
  menu** and **Quick settings** (their panels' titles too), the pages' descriptions say what's on them, the idle
  inhibitor card is the **Keep awake button**; and in US English throughout (`us_spelling`: every `Tr.tr` text of its
  pages, word by word, colors, favorites, behavior, visualizers, wherever Caelestia has them)
- Nexus's own parts the overlay corrects: its window titled "Settings — <page>", as the launcher and the manual call
  it, and "Settings — Search" while the search's results show (`nexus_title`); on Wallpaper & style, the wallpaper set
  ringed and its name in the scheme's primary colour, as is the featured one when set, or the folder holding it among
  the local ones (`wallpaper_current`). The page list's search keeps each page a result is on, a setting found by its
  key ("gaps") too, as the results find them (`AgrosSettings.matches`, `AgrosSearch.qml`)
- **`.local/share/dots-settings/schema.json`**: every setting, its kind, default, and how a change applies (reload
  Hyprland...). A new setting is added here, then read where it's used; a new kind of setting is added to
  `dots-settings` and `AgrosRow.qml` once, for every page
- **`.local/bin/dots-settings`**: saves your choices (only those that differ from the default) to
  `~/.config/dots/settings.json`, for this machine only, and writes them to `settings.lua` for Hyprland, where
  `dots.setting(key)` reads them (written again at Hyprland's load when the schema's md5sum isn't the one it was made
  from: an update); scripts use `dots-settings get KEY` or `values`. One saved that an update's schema no longer takes
  (an option gone, another kind, out of a narrower range, not in its form) is its default, kept in the file. Where a setting lives elsewhere it
  says so in the schema, and `dots-settings` reads and writes it there:
  - `caelestia-shell.<option>` / `caelestia-tokens.<option>`: one of Caelestia's own options, in its `shell.json` /
    `shell-tokens.json`, written through `json-edit`. Caelestia watches those files, so the change shows at once (no
    restart). The schema only gives these a label and a description: their kind, choices and default come from the
    Caelestia installed (`.local/share/dots-settings/caelestia-options.qml`, run offscreen by Qt's `qml` tool, asks
    Caelestia's config plugin for each option's type and default; its choices' names come from the plugin's
    `caelestia-config.qmltypes`). The list is kept in `~/.cache/dots-settings` until Caelestia (or that reader) changes
    (a read that failed isn't kept: tried again), so a new option in an update shows up by itself, and one an update
    removes drops out of the page that named it. Back to the
    default is AgrOS's own value where `/etc/skel/.config/caelestia/shell.json` has one, else the option is left out of
    your file (so Caelestia's default, and an update's new one, apply). A few options AgrOS relies on carry a note
    (`caelestia-managed` in the schema), shown under the row's description; the app menu's pins can only be changed
    from the app menu
  - `idle.screen`, `idle.sleep`, `idle.poweroff` (and `idle.screen_battery`, `idle.sleep_battery` where there's a battery),
    on a page of their own, **Power & sleep** (`power`, the `bedtime` page in Nexus's System): plain rows for the
    screen-off, sleep and power-off times (power off: `systemctl poweroff`, not while sound plays, Never at first), read from and written into Caelestia's list of idle entries
    (`general.idle.timeouts`; an `idle` setting, `dots-settings`' `idle_value` / `idle_with`): the first entry that
    turns the screens off (`dpms off`) or sleeps (suspend or hibernate), on battery the ones that wait while charging
    (`inhibitWhenCharging`). Never turns that entry off (`enabled: false`); one missing is added as AgrOS ships them.
    The list itself is still a JSON field in All Caelestia options (`tests/dots-settings-idle.sh`)
  - `defaults.<kind>` (browser, mail, videos, music, pictures, pdf, text; a `mime` setting): the desktop's default app
    for that kind of link or file, read from `mimeapps.list` as xdg-open finds it (yours, then the system's; an app not
    installed skipped) and set with `xdg-mime default` for the kind's first type and every other of its types the app
    says it opens (`dots-settings`' `MIME_KINDS`). Offered: the installed apps whose `MimeType` has one of them. On
    Nexus's Apps page after Caelestia's own "Default applications", which only set what the shell opens
    (`general.apps`; `nexus_pages` folds the `defaults` page in) (`tests/dots-settings-defaults.sh`). AgrOS's
    `shell.json` gives the shell's media player (`general.apps.playback`, its recordings') as AgrOS's Media Player,
    which `mimeapps.list` opens videos and music with (Caelestia's own is mpv; `agros-links` moves mpv, the vlc
    package's and VLC's Flatpak to it)
  - `caelestia-vars.<variable>`: one of Caelestia's Hyprland variables (gaps, border, rounding, blur, touchpad), set
    through `hypr-vars.lua` like its shortcuts, only once changed
  - `screens.<description>.<mode|scale|transform|position|enabled>` and `screens.main`: read by `user/monitors.lua`
    (below). The page's drag view (`arrange` row) saves every screen's position. A new mode, scale or orientation is
    put back by itself unless kept, as on Windows: `dots-settings set` keeps the old value (the first one's, changed
    again before it's kept) in `~/.local/state/agros/screen-confirm.json` with a token; its `apply hypr` starts the
    15 seconds there and a timer of its own (`sleep`, then `dots-settings revert <token>`, in a session of its own:
    Settings closed or showing nothing on that screen, it still runs), which puts that change back, reloads and says
    so (notification from "AgrOS"); not with a game open (the reload waits for it). Nexus's banner
    (`AgrosSettings.confirmUntil`, the file read as changes apply and every few seconds) shows "Keep these display
    settings?" with Keep (`dots-settings keep`) and Revert (N) (`dots-settings revert`). One left unkept by a session
    that ended is put back at the next login (`dots-settings migrate`, `agros-links`) (`tests/dots-settings-confirm.sh`)
  - a screen that takes HDR (PQ in its EDID's HDR static metadata, read by `dots-settings`: Hyprland doesn't say) has
    an option of its own among its settings, "HDR", which opens them under it (a setting's `sub`, `AgrosSections.qml`):
    `screens.<description>.hdr` ("on": the desktop always in HDR, 10-bit;
    else Hyprland's own, HDR only while a fullscreen game or video asks), `.brightness` (the desktop's white in nits,
    a slider applied as it moves), `.gamma`, `.saturation`, and `.peak` / `.floor`: what the screen can really show,
    its brightest and its darkest in nits (0: its EDID's claim). `user/monitors.lua` gives Hyprland these as the
    monitor's `max_luminance` / `min_luminance`, which it tells games and HDR video, maps HDR past, and sends on to the
    screen; the desktop's own SDR picture goes from true black (`sdr_min_luminance` 0: any floor leaves every black
    grey) to `.brightness`. The two are calibrated as a game does it (`AgrosHdrCalibrate.qml`, each row's Calibrate
    button, with HDR on Always): over the whole of that screen, a box with the AgrOS logo and a slider to move until
    the logo is barely seen. White: the box at the signal's maximum, the logo at the slider's nits (it fades once that
    passes the screen's real peak). Black: the box at no signal, the logo at the slider's nits. The box's levels are
    exact PQ signal values by `~/.local/bin/hdr-pattern`: a screen shader (`decoration.screen_shader`), which Hyprland
    runs last, on the picture already in the screen's signal, and sends on untouched; the shell's window only draws
    the logo's shape for it to go by. (An SDR window couldn't: Hyprland scales a logo and its ground together.)
    `.gamma` 2.4 to 2.6 (a screen whose HDR mode shows the signal's lower levels too bright, leaving colours
    whitish) and `.wideness` (colour range, %: sRGB's colours stretched toward the screen's own primaries, its EDID's,
    each keeping its hue, as its SDR mode shows them; KDE's colour intensity) and `.tone` (pairs of grey levels, the
    one its SDR mode shows as bright as its HDR mode shows the second: a screen whose HDR mode shows the desktop's
    mid-tones lighter than its SDR mode, given that curve back): Hyprland decodes SDR as 2.2 or sRGB in
    sRGB's primaries only, so `user/monitors.lua` decodes it as 2.2 and writes a screen shader of its own
    (`$XDG_RUNTIME_DIR/agros-hdr-gamma-*.frag`, `dots.hdr_gamma`) taking each pixel below the desktop's white on to
    that gamma and through that screen's widened matrix, for those screens alone, and not while a window started in
    HDR (tagged `hdr`) is shown on one; hdr-pattern's `hide` gives it back after a calibration.
  - a `get` / `set` shell command (the window mode, the wallpaper and colour scheme through the `caelestia` command,
    the keyboard layout through `localectl`); `options_cmd` lists a choice's options from a command (fonts, schemes,
    wallpapers, the screens); `only_if`, a shell command: the setting is there only while it exits 0 (hibernation's
    switch, `agros-hibernate battery`: only on a PC with a battery)
- Pages:
  - **Windows**: floating or tiling, focus on click or hover, cascading, title bars
  - **Mouse and keyboard**: mouse DPI (the mouse's own, through Solaar: `.local/bin/mouse-dpi`, also at login; Solaar
    in the tray puts it back on reconnect, added to Startup by `mouse-dpi` once a DPI is set, `dots-settings
    startup-add`; the mice it can set listed in `~/.local/state/mouse-dpi-mice`, none found said in the row's note),
    acceleration, pointer speed, natural scrolling, the touchpad (tap to click,
    off while typing, scrolling speed), key repeat (`hypr-user.lua` sets them), and the keyboard layout (picked from
    X's list, `evdev.lst`, by name), a second layout (Alt+Shift switching, `grp:alt_shift_toggle`, added unless the
    options have a `grp:` of their own), variant and options: the system's, as the installer set it, through
    `localectl` (it asks for the password; the login screen and Scroll Lock's keymap follow it, from the Hyprland
    reload). The rows run `.local/bin/agros-keymap` (`get`, `set`, `set2`, `variant`, `options`, `variants`), the one
    reading of `00-keyboard.conf` (Scroll Lock's keymap uses it too): each layout keeps its own variant ("pt,us" with
    "nodeadkeys,"), the variants offered are the first layout's (`tests/agros-keymap.sh`). Accessibility: the pointer's
    size (Caelestia's `cursorSize` variable, so its `env.lua` gives Hyprland's apps `XCURSOR_SIZE`; uwsm's
    `env.d/cursor.sh` reads it from `settings.json` for X11 apps at login), the apps' text size (`access.text_scale`)
    and Reduce motion (`access.reduce_motion`: `hypr-user.lua` turns Hyprland's animations off).
    `.local/bin/accessibility` (`user/apps.lua`, at Hyprland's start and every load, as the night light) applies what
    the config can't: `hyprctl setcursor` and GTK's `cursor-size` at once, GTK's `text-scaling-factor` and qtengine's
    font sizes (`~/.config/qtengine/config.json`, each from its size at 100%), and Caelestia's
    `appearance.anim.durations.scale` (0.01 while on, taken out again when off). Each only when its setting changed
    since it last ran (`~/.local/state/agros/accessibility`): at the defaults nothing is touched
    (`tests/accessibility.sh`)
  - **Screens**: each connected screen (Hyprland's list) by its full description (by its connector's name for one
    with none: a VM's screen has no EDID, so VMware's Virtual-1 has no make, model or serial): on or off, resolution
    and refresh rate, scale (only those giving the mode a whole size in pixels, as Hyprland needs), position, and the
    main screen. Empty is AgrOS's own choice (the host file's rule, the fastest rate)
  - **Look**: the wallpaper (pictures in `~/Pictures/Wallpapers`, `caelestia wallpaper set`), the colour scheme, light
    or dark and its style (`caelestia scheme set`), the shell's fonts and text size, window gaps, border, rounded
    corners, blur and shadows (Caelestia's Hyprland variables), the shell's transparency, rounding and screen frame
  - **Bar**, **Panels** (dashboard, sidebar, quick settings, the volume pop-up, desktop clock and visualiser),
    **App menu**, **Notifications** (and toasts), **Lock and power menu** (lock screen, idle, the power menu), **Region
    and services** (weather place and units, clock, data units, media player, volume step): the Caelestia options most
    often changed, with plain labels
  - **Features**: low input lag in games (tearing allowed for games only; while one is open the pointer is drawn into
    the picture, as Hyprland allows no tearing with the graphics card's cursor layer showing one: `user/apps.lua`), each
    of game-focus's four behaviours, store launchers starting minimised, each Lutris change, and
    each change to Caelestia (listed from `caelestia-overlay`'s and the Lutris overlay's `patch.py --list`, so new ones
    show up by themselves; both lists start folded, the schema's `"folded": true`; not Settings' own working, its AgrOS
    pages and its opening at a page, `ALWAYS` in `patch.py`: always on, no switch). A Caelestia change turned off is left out of the rebuild (`Off:`, not a warning); one that
    others need says on its switch what turning it off turns off too (`--list`'s `also_off`: the notification sidebar
    without the utilities panel takes the shell in four windows (and the bar dock and workspace previews both off do), and with it the bar's place on the right, top or bottom, which
    falls back to the left). The shell in four windows is one switch with its panels' behaviours (the safe triangle,
    edge-only hover, the sidebar from the top and its shape, window peek, snapping preview, the tray on click, the bar's
    menu...: `SPLIT` in `patch.py`): those live only in its `drawers/`, no copy for one window, so they're applied all
    or none, tried first in a throwaway copy; one that doesn't fit leaves Caelestia's own panels, said in one warning
  - **Startup**: your apps started at login (`~/.config/autostart`; not the system's own, `/etc/xdg/autostart`: the
    keyring, accessibility, the print queue applet), none preset, each with its icon, **Minimised** or **Open
    normally**, and a button that removes it; below them a dashed "Add an app" row opens the list of installed apps (not
    terminal ones, nor one listed already), whose entry is copied into `~/.config/autostart`, marked
    `X-AgrOS-Startup=true`, its mode in `X-AgrOS-Startup-Mode` and its own command in `X-AgrOS-Exec` (to switch back).
    Minimised: Lutris, Proton VPN, Solaar and ArtCraft start in their tray (`dots-settings`' `LOGIN_EXEC`),
    once the tray is up (`gdbus wait` for `org.kde.StatusNotifierWatcher`: Proton VPN looks for it once, and started
    before it, showed its window and quit when closed); any other app gets `AGROS_START_MINIMISED=1`, and
    `user/apps.lua` minimises its windows of its first minute to the dock (counted from the start of the app the login
    started: what it starts later, a game from Steam, inherits the variable but isn't minimised). Removed: one added
    here is deleted, any other (an app's own entry) hidden with `Hidden=true`. One added whose program is gone (its
    `TryExec`) is neither listed nor started, and its app is offered again (installed elsewhere since: Capri's own
    app). `dots-settings migrate` (`agros-links`, at login) gives minimised entries added with an older quiet start the
    current one, and gave accounts from before this page's rework their old switches (`startup.<app>`) as entries,
    once; an entry from before the choice counts as minimised when AgrOS had a quiet start for it
  - **People**: the accounts on this PC (`.local/bin/agros-users list`: UID 1000 and up with a login shell, as
    `agros-each-user`), each with an **Administrator** switch (`wheel`, changed by `pkexec
    /usr/lib/agros/bin/agros-users admin`, the system's root-owned copy; never the last administrator out), then
    **Add a person** (a login name, then a terminal, `agros-users add`: their full name, optional, `useradd -c`;
    administrator or not, `useradd -m`, their password typed there with `passwd`, never through Settings) and **Remove
    a person** (a terminal, `agros-users remove`: not yourself nor someone logged in, their name typed to confirm,
    `userdel -r`); both only for an administrator (anyone else sees one line, "An administrator adds people", and
    `agros-users` refuses them before asking anything)
  - **Shortcuts**: my shortcuts (`dots.bind` in `user/keys.lua`, `user/windows.lua` and `user/apps.lua`; defaults in the
    schema), Caelestia's (its `kb*` variables, by its sections, minus the ones `hypr-vars.lua` turns off; your changes
    go back through `hypr-vars.lua`), and the fixed ones neither can change (Caelestia's arrows, media keys...:
    Hyprland's list of binds, `hyprctl binds`), shown so a clash with them shows too. + records a new one: Hyprland
    switches to an empty submap (`dots-capture`) meanwhile so every key reaches the app, and Esc always leaves it. A
    shortcut used twice shows in red. A new shortcut of mine is a `dots.bind` with its default in the schema: no other
    code
  - **All Caelestia options** (Settings' **Advanced** page): every option of the Caelestia installed (about 420), by area (closed until opened),
    named from the option's own name, each with the control its type needs (a JSON field for lists)

## Desktop and Caelestia

Caelestia's own Hyprland config (`caelestia install` puts it in `~/.config/hypr`) is never edited, as Caelestia's
README asks: everything goes in the files Caelestia leaves for you, so its updates apply cleanly.

- **`.config/caelestia/hypr-user.lua`**: my Hyprland settings, loaded after Caelestia's own: keyboard layout, no mouse
  acceleration (unless turned on in the Settings app), the Settings app's pointer speed, scrolling, tap to click and
  key repeat, the `dots` table ([Lua API](#lua-api-dots)), and the modules in `user/`
- **`.config/caelestia/user/`**: the rest of my Hyprland settings, by topic (saving one reloads Hyprland):
  - `monitors.lua`: layout and refresh rates; `hosts/<hostname>.lua`: one machine's own screens
  - `crossing.lua`: the pointer between screens of different sizes, at the same height on the desk (each screen's
    size from its EDID; one with none, its shared edge matched end to end)
  - `workspaces.lua`: workspaces synced across screens
  - `keys.lua`: the switchers, Scroll Lock, lock badges and my binds
  - `windows.lua`: windows like on Windows
  - `apps.lua`: Lutris, games, Spotify, Proton VPN; store launchers a game starts (EA App, Ubisoft Connect, Epic) open
    minimised
  - `titlebars.lua`: title bars on floating windows
  - `desktop.lua`: widgets, login screen, what runs at login (Bluetooth on, update and health checks)
- **`.config/caelestia/hypr-vars.lua`**: Caelestia's variables I change
  - No special workspaces (music, communication, todo...): apps open on the normal ones, and the touchpad's 3-finger
    swipes up and down open none (`user/workspaces.lua`)
  - Caelestia's own Alt+Tab (window cycling), Print (full screenshot), float and maximise keys off, as `user/` binds
    those keys
  - Sleep (Super+Shift+L) suspends when the PC can't hibernate (CachyOS's default zram-only swap), not nothing;
    with `agros-hibernate` on (below) it suspends, then hibernates
  - Super+W opens LibreWolf (Caelestia's is Firefox, which AgrOS leaves out); the Bibata pointer (Caelestia's
    sweet-cursors isn't installed)
  - In a VMware VM (`vmwgfx` loaded, as the login screen and the shim's drop-in tell it) without `agros-vmware`'s
    shim (the live ISO), the apps drawn on the CPU (the virtual GPU refuses their buffers), Hyprland not: put into
    the user's systemd and D-Bus environments as the config loads (for what uwsm starts: autostart, `uwsm app`, D-Bus
    services; before `graphical-session.target`, which waits for Hyprland's `WAYLAND_DISPLAY`; uwsm's start of
    Hyprland lists what reaches that environment before `WAYLAND_DISPLAY` and unsets it at logout), and into the
    environment of what Hyprland starts once it's up
  - Then the Settings app's changes: shortcuts (`caelestia-keys.*`) and the other variables (`caelestia-vars.*`: gaps,
    border, rounding, blur, the touchpad)
- **`.config/caelestia/shell.json`**: Caelestia settings (AgrOS's; each account's copy changes from the Settings app,
  which puts AgrOS's value back as the default)
- **`.config/caelestia/config.json`**: the settings of Caelestia's command (`caelestia`): after it themes the apps,
  `amoled-apps` (AMOLED black in them too, below). Its screen recorder
  (`caelestia record`: Ctrl+Alt+R and the quick settings' recorder) runs gpu-screen-recorder with
  `-fallback-cpu-encoding yes` (`record.extraArgs`): without a hardware video encoder (a VM's graphics card, VMware's)
  it refused to start ("Recording failed"); with the option it encodes on the CPU there, and still on the graphics
  card where it has one. A setting, not a wrapper around gpu-screen-recorder: `caelestia record` finds and stops the
  recorder by its process name
- **`.local/share/caelestia-overlay/`**: my changes to Caelestia, patched in by `patch.py`. A change whose code no
  longer fits a new Caelestia version is skipped, not broken; one that still fits but whose QML no longer loads (a
  renamed Caelestia component) is reported by `agros-check`. The changes are written against Caelestia 2.6.0's
  names. On a later Caelestia, whose colours are C++ (`Caelestia.Scheme`, no `services/Colours.qml`), `read()` shows
  them its files in those names (`palette.primary` as `palette.m3primary`), and `write()` turns them back, adds
  `import Caelestia.Scheme` where they're used and renames `Wallpapers.actualCurrent` to `currentCommitted`
  (`legacy`/`modern`). On 2.6.0 both do nothing. There AMOLED black can't change the scheme as it loads (C++), so it
  wraps the background colours wherever the shell uses them (`AgrosAmoled.black`/`.dark`), and runs after every
  other change so their anchors still match. The split windows (`drawers/`) don't fit Caelestia's main yet: they wait
  for its release
  - Bar:
    - On any edge, the bottom by default (Settings › Panels › Bar › Position and Home's Look card, `bar.side`;
      `bar_side` in `patch.py`, the shell rebuilt;
      `caelestia-overlay`'s build checksum includes it): on the right, the split windows' layout (`drawers/`, `barEdge`)
      is the left one mirrored: the bar and its popouts on the right, the volume pop-up, quick settings, power menu and
      notification sidebar against the left edge, the pointer's rules worked out as with the bar on the left
      (`Controller.qml`'s `mx`/`vx`). Along the top or bottom (`bar_across`): the same bar turned a quarter (its own
      layout, hit tests and popout places unchanged: its y is the screen's x), each icon and text turned back upright;
      its popouts under or over it; its window a strip along that edge, above the right one (whose part has the bar's
      far end), holding that edge's middle panel too: the dashboard drops down under a top bar's clock (in its
      calendar's place), the app menu rises over a bottom bar, each shown from the bar's edge (not slid in behind
      it); a bottom bar's window as tall as the app menu at its fullest from the start (`launcherFull`: grown as it
      first opened, the bar jolted). The panels the bar's edge pushes away go to the left
      border's window (`PanelsLeft.qml`; `PanelsRight.qml`'s own copies kept shut, its `away`): a top bar's notification
      centre and its pop-ups at the bottom-left (opened from the bottom edge there), a bottom bar's keep-awake panel
      (utilities) at the top-left (from that corner); the others stay where they are, after the bar. The controller
      works in the bar's terms there (`bu`/`bv`: across it, along it). The wallpaper's
      frame, the border's exclusive zones and the clock's and visualiser's margins follow the bar on every edge. A
      panel moved to another edge keeps its larger spacing on its inner sides (`fromTop`, `fromBottom`, mirroring:
      `split_windows`). Over a bottom bar the open launcher keeps the bar's popouts shut (they'd run into its shape)
      Panels along the top that would overlap there (a portrait screen) don't stay open together: the one opening
      closes the others (`makeRoom`, `Controller.qml`)
    - A dock (`Dock.qml`, `DockMenu.qml`): pinned apps and open windows, Force quit; minimised windows dimmed; a click
      on a window or its preview brings it to the front; a pinned app with none on this workspace is said to be running
      in its tray, or open on another workspace, when it is (not "Pinned, not running"). Turned off, its place is kept
      (the workspaces, tray and clock stay put). It sits on the bar's middle whatever is beside it (shorter and
      scrolling if they crowd it); a new icon grows in, the dock with it, and a closed one shrinks away (not on a
      workspace switch). Along the top or bottom the open windows are right of the pinned apps. Its switches are on
      Settings › Panels › Bar › Dock (`AgrosBarDock.qml`). A game starting from Lutris (its tray, its window, the game
      entries in the dock and the app menu) shows its icon dimmed with a spinner on its ring until its window opens, 3
      minutes at most, on the focused screen's dock (a pinned game's own icon spins), and a click on it then doesn't
      launch it again: Lutris notes each launch (lutris-overlay's `dock_launching`, `$XDG_RUNTIME_DIR/agros-launching`,
      "<its launcher entry id> <time>"); done once a window of it opens, or any new game window (one looked up to
      another app). A game through Steam started from closed took half a minute and more with nothing showing the
      click had done anything
    - The tray, opened, grows from its end over the dock on the bar's own colour, with the dock's padding and more before
      its first icon, its place in the bar the closed tray's: nothing beside it squeezed (`tray_over_dock`)
    - AMOLED black (Light or dark's third choice, on Home's Look card and Settings › Wallpaper & style in place of the
      Dark theme switch; `look.mode` sets the hidden `look.amoled`, `amoled`; on by default): in dark mode the scheme's backgrounds pure black, the bar, its border and the panels, the surfaces on them darkened
      to match; read live from `settings.json`, and with the scheme before the shell's first frame (it started in
      Caelestia's default dark for a moment)
      The apps Caelestia themes (GTK and Qt apps, the terminal, Discord, Spotify, btop, fuzzel, Zed...) the same:
      `.local/bin/amoled-apps`, Caelestia's command's `theme.postHook` (`config.json`), themes them again with those colours
      after each theming, and so as AMOLED is turned on or off (the mode set again), through a file scheme of the
      blackened colours in its custom schemes, switched to with `caelestia scheme set` (the scheme it replaced
      remembered, and put back with AMOLED off); the folder icons' colour (`sudo -n papirus-folders`, from the
      primary colour, which black keeps) set by that `scheme set`, not twice.
      Two apps whose colours GTK's and Qt's don't reach get the scheme from it too, AMOLED on or off: LocalSend (its
      settings file: dark or light, its black OLED colours with AMOLED, else the primary as its custom colour; a colour
      picked in it since kept) and Obsidian (a CSS snippet in each vault, `agros-caelestia.css`, turned on once)
    - Nothing redrawn while a panel just sits open: a text field's cursor stops blinking 10 s after the last key,
      click or focus, solid till the next (`cursor_blink_rest`: each blink redrew the open app menu's window ~13
      times, and the shell's other windows once), and the dashboard's gauges jump changes under 5 points
      (`gauges_settle`: each reading glided into the next, the open dashboard never still). Nor a window with nothing
      in it changing: a bottom bar's utilities panel, shut in the left border's column, takes at once the width it ends
      up at while the notification sidebar slides (`utilities_still`: Caelestia's width for it follows the sidebar's,
      and the whole column was redrawn every frame of the sidebar's every opening and closing, ~50 to 80 frames, for a
      shape above the screen, only its blob's faint edge along the top showing it; settled, the same width)
    - A window's icon found by one lookup for the bar, the dock and Alt+Tab (`.config/quickshell/common/WindowApps.qml`:
      Quickshell's, else `.local/bin/app-for-window`: the class's last part, a game's Wine prefix, a Flatpak's id, the
      window's program)
    - Right-clicking the empty bar between the workspaces and the tray (not on the dock) opens a menu (`BarMenu.qml`)
      with Task Manager (Mission Center) and the floating/tiling switch; it closes when the mouse moves away along the
      bar
    - Hovering a workspace shows a live preview of it: its windows where they are, over the wallpaper
      (`WorkspacePreview.qml`)
    - Window peek, like Windows' Aero Peek: resting the pointer on a preview for a moment shows what it shows alone on
      the desktop (widgets included), until the pointer leaves it: a window's (the dock's) that window, a workspace's
      (the workspace picker's) every window on it. The other windows fade out, their blur with them, and fade back
      (`dots.peek_screen` in `user/windows.lua`, tags and their rules); nothing is moved or focused (`WindowPeek.qml`).
      Windows on a workspace not being shown: live pictures of them instead (`PeekLayer.qml`)
    - An HDR window's previews (the dock's, the workspace previews', window peek's) as the window looks: Hyprland's
      capture is SDR, each channel's light from 0.2 to 80 nits in sRGB's curve, what a game shows above 80 cut off
      (a window in PQ: rolled off into the top half instead, its "limited" tone mapping), which the shell then showed
      like the rest of the desktop, 80 nits at the screen's SDR brightness: a game some 2.5 times too bright, its darks
      lifted. A shader over the preview (`hdr-preview.frag`, compiled to the `.qsb` the shell loads; `HdrPreview.qml`,
      `AgrosHdr.qml`) shows the game's white as the desktop's and the rest in step: read with sRGB's curve, the cut-off
      top stretched up to 203 nits (taken as the game's white: Hyprland doesn't say how a capture was mapped, and what
      it cut off stays plain white), and written so the desktop's own gamma and tone points (`user/monitors.lua`'s
      screen shader, which the game shown itself doesn't get) leave it there. The game's light as it is, tried first,
      left the picture grey and dark: its white is a third of the desktop's. For windows tagged `hdr` (started in HDR:
      `user/apps.lua`) on a screen in HDR. Each preview in an item of its own: a layer's effect is its item's sibling,
      one child too many for the clipping box
    - The clock's hour and minute digits line up in columns: each digit, drawn as normal, centred in a slot as wide as
      the widest (not Caelestia's per-line stretching, nor the font's same-width digits, whose 1 is drawn wider)
    - Workspaces and the tray arrow light up under the mouse like the power button; clicking the workspace you're
      on does nothing (Caelestia opened a special workspace); a window's icon there no longer throws "Value is
      undefined" as the window opens, before Hyprland has given its details
    - A workspace shows its minimised windows' icons too, dimmed as in the dock (they wait on `special:minimised-N`,
      so they had left it: a game left with Alt+Tab never showed, the bar hidden whenever the game does)
    - A collapsed tray that opens on a click (not hover) and closes on a click elsewhere on the bar or when the pointer
      leaves the bar for a window (no input grab: windows still scroll while it is open), the Super menu open over a
      bottom bar too (moving along the bar under it shut the tray, as if the pointer had left); tray icons A-Z;
      Spotify's tray icon shown; Steam's tray menu shows installed games only; right-clicking a tray icon with no
      standard menu (Wine apps: the Epic launcher) opens the app's own (`.local/bin/tray-menu`)
    - A "safe triangle" for bar popouts: moving towards an open popout doesn't switch to the buttons on the way
    - Bluetooth pairing from the Bluetooth popout
    - Open settings in the network popout too (Wi-Fi and Ethernet), as in the sound and Bluetooth ones: Settings'
      Network page (`network_settings`)
    - A Scroll Lock icon (`ScrollLock.qml`, `LockStatus.qml`); Caps/Num Lock icons re-read the keyboard after login
      and on keymap changes (no Caps Lock shown on at boot; Caelestia's own fix, PR #1899, only covers remapped Caps
      keys, so this stays); the Caps and Num Lock binds Caelestia makes for them at every shell start made once, each
      key's own taken off first, whichever keys it binds (2.6.0's `code:66`, Caps Lock by keycode, too) (`lock_keys_once`:
      they piled up, another of each per restart, all run on every press)
    - The logo does nothing (no click)
  - app menu (launcher):
    - Pin buttons; favourites at the top, then everything A-Z
    - Search finds an app by what it is too (its launcher entry's generic name and keywords: "term" finds foot, a
      "Terminal"), after the apps found by name (`launcher_by_kind`); among those, a generic name, then keywords, with
      a word starting with the text ("files": a File Manager) first, so Enter opens foot, not Micro (its keyword
      "terminal")
    - A "check for updates" button next to the search bar: its icon spins while checking, then a notification says
      the result (also if the menu was closed meanwhile) and opens Settings' Updates with that list, not checking
      again (`qs -c caelestia ipc call nexus updates false <file>`, as the 6-hourly check's "Update now" with `true`;
      a list older than 15 minutes is checked anew)
    - The keyboard back to your window as it (or the power menu) closes: open, they take it (typing, the arrows, Esc),
      and Hyprland, the window still its active one, didn't give it back (typing went nowhere until Alt+Tab): the
      active window focused again a moment after (`Drawers.qml`'s `keyboardBack`)
    - The keyboard to the panel that takes it (`panel_keys`): the app menu, the power menu (Esc, the arrows, Enter)
      and the notifications opened with Super+N (Esc). Hyprland's focus grab gave it to whichever of the shell's four
      windows was under the pointer, else any, and the pointer crossing a window that took it on demand had that one
      take it: the power menu opened from the bar's button had the bar's window take it, and Super+K then a click on a
      dashboard tab left typing and Esc going to the notifications' window. Only the window holding the panel takes it
      now, the grab started on that window alone (the others added a moment later). Esc there closes every panel
      open, Super+K's four too, hovered or not
    - Opens over fullscreen games and videos too (`general.showOverFullscreen` in `shell.json`; notifications and
      toasts stay off fullscreen windows), with the whole shell (bar, border) while it's open, hidden again as it
      closes; so do the other panels, from their keys (dashboard, power menu, sidebar, utilities, Super+K) or from the
      shell once it shows, the shell hidden again as the last one closes
  - Panels that open on hover (dashboard, app menu, sidebar, volume, the bottom-right
    panel) open only from the screen's last 3
    pixels (not the last alone: Caelestia's dots' `cursor:hotspot_padding` keeps the pointer a pixel short of every
    edge), not the border's whole width, and not while a mouse button is held or a window is dragged; once open, one
    stays while the pointer is over it; nor do the bar's popouts (the dock's...) on hover while a window is dragged
    over the bar, one dragged to the left edge to snap it (`edge_triggers`)
  - Notifications:
    - The sidebar slides down from the top when you hover the top edge above it, with notifications only (no
      divider, as tall as its notifications, at most half the screen, a shadow at its bottom while it scrolls:
      `sidebar_fit`); Super+N (the letter) opens it alone, and Super+K (Caelestia's
      "show all": the launcher, dashboard, volume slider and bottom-right panel, Caelestia's utilities: quick settings)
      opens it too, merged with the bottom-right panel. Esc closes them all; the launcher closing otherwise (an app
      opened) closes them unless hovered (Caelestia's left the bottom-right panel open)
      (a Caelestia with its own shortcut mode for the sidebar, as main has, keeps it: its choice of which opening counts
      as by the key is replaced, as its own counts the top edge's, and as on v2.5.0 the pointer on the sidebar puts it
      back under hover control and the launcher closing closes it unless hovered)
      It closes without bouncing back, and hovering the edge doesn't open it while a notification pop-up is on screen
      (nor afterwards for a pointer that stayed there: move away and back)
    - One neutral colour whatever their urgency
    - A click (pop-up or in the sidebar) runs the notification's action, like its button, and brings the app that
      sent it to the front
  - Lock screen: like the login screen (blurred, dimmed wallpaper, each screen's own, a text cursor, its elements coming down onto the
    screen from in front of it, out of focus and sharpening, from the centre outward); a wrong password said at once
    (its own PAM config, `assets/pam.d/passwd`, with nodelay on pam_unix and pam_faillock; pam_faillock still counts
    and locks out); sleep, restart and power off buttons, bottom right like the login screen's; notifications only
    counted, not shown (`lock.hideNotifs` in `shell.json`: what they say, a one-time code, stays off a locked screen;
    `agros-links` adds it once to a `shell.json` from before, where it has none)
  - Settings (Caelestia's, Nexus) > Language & region: the weather location picker (the desktop widget's, one
    setting for both) and the system clock: time, NTP, date and time by hand, time zone (`timedatectl`, through polkit;
    `nexus-weather-block.qml`, `nexus-time-block.qml`)
  - Other: brightness only on built-in screens; a CPU or GPU temperature with no sensor (a VM) "—", not 0°C
    (`no_sensor_temp`); the dashboard's calendar and weather in the system language
    (`LANG`; Caelestia's own locale dates, PR #2213, follow `LC_TIME` for a language it has no translation for, so this
    stays); no volume
    pop-up when the shell starts or the sound device changes; a critical battery, and the session menu's Hibernate
    (unless `shell.json`'s `session.commands.hibernate` sets another command), hibernate where the system can and
    suspend where it can't (`systemctl hibernate || systemctl suspend`): an AgrOS install has no swap to hibernate into
    (zram only) until `agros-hibernate` is on, where Caelestia's call did nothing and the laptop died; no warnings about a missing account picture
    (`~/.face`). The power menu top to bottom Log out, Sleep, (its picture,) Restart, Shut down, Shut down in its own
    colour and the others alike (the focused one took it: Log out, focused as it opens, read as coloured; the focus
    shows as a rounder shape), and on Restart and Shut down a download mark while an update the boot downloaded waits to
    install as they run (`auto-update`'s `/var/lib/auto-update/ready`, how many, written when its download finishes and
    gone once installed; or its firmware list), looked at every half minute (`power_menu`)
- **`.local/bin/caelestia-overlay`**: builds `~/.config/quickshell/caelestia` (Caelestia + the patches); also run by the
  pacman hook after every `caelestia-shell` or `agros-scripts` update. Nothing it's built from changed since the last
  build (Caelestia's files, the script, the patches, the Settings app's `caelestia.*` switches: one checksum, kept in
  the folder's `.agros-built`): left as it is, the shell not restarted. With a Caelestia running from the overlay (an
  update from Settings' Updates page, inside the session) it hands over to `caelestia-restart --rebuild`, which stops the
  shell, rebuilds and starts it again: swapped under a running shell, the folder got it dropped by Hyprland. It checks
  under the overlay's lock (`~/.config/quickshell/caelestia.lock`), which `caelestia-restart` and `caelestia-start` hold
  from the shell's stop to its new start, so a rebuild waiting on one finds the shell up and hands over too. A game
  open: the restart waits until it closes (`after-games`, in the background); a session that ends first loses it, and
  the next login's `caelestia-start` makes it. Skipped patches go to `~/.local/state/caelestia-overlay-skipped`
  (reported by `agros-check`). `patch.py` that didn't get to its end (a crash, a kill: any exit but 0 or its 3, some
  skipped), or QML that doesn't parse: Caelestia as it comes, said, not marked built
- **`.local/bin/caelestia-start`**: starts Caelestia at login (Caelestia's `execs.lua` runs it, so set by
  `agros-hyprland-settings`), running `caelestia-overlay` first (at every login: it rebuilds only what's out of date,
  so one an update left waiting for a game is made then; Caelestia's CLI failing, a Python update it isn't rebuilt for
  yet: `qs -c caelestia` directly). `caelestia-start --prepare` (`caelestia-prepare.service`,
  `agros-scripts`' user unit in `graphical-session-pre.target`, which uwsm starts Hyprland after) does that build, and
  a first login's wallpaper and colours, before Hyprland starts (at most a minute: then Hyprland starts and the run
  there does what's left), so the run at Hyprland's start starts the shell at once (built there, the live USB's
  installer window came up before the bar). Colours set there, before Hyprland, are set again by the run at Hyprland's
  start, beside the shell's start (`scheme-again`): with no Hyprland to ask, Caelestia's CLI takes the config for a
  `.conf` one and writes the window borders' colours to `current.conf`, which the Lua config doesn't read. The folder
  icons' colour (the CLI's forked `sudo -n papirus-folders`) is left to that last scheme run alone, through a `sudo`
  stand-in for the others (`~/.local/state/agros/folders-later`): the wallpaper's and the scheme's raced, and the
  prepare unit's end killed them half-way. That stand-in is removed once the first wallpaper and colours are set: one
  still there marks a first time cut off between the two (the prepare unit's time limit, a power cut), so Caelestia's
  `path.txt`, which the wallpaper wrote, isn't taken for a wallpaper you picked, and both are set again. Each start
  logged in
  `~/.local/state/agros/caelestia-start.log`. A shell that never loads its config on the overlay's changes (Quickshell
  stays running with nothing on screen when a part can't be created: AgrOS's changes on a Caelestia or Quickshell other
  than the one CI checked) is started again without them (`caelestia-restart --without-changes`, below), not left with
  no bar, notifications or lock screen
- **`.local/bin/caelestia-restart`**: restarts Caelestia with a clean environment (also Ctrl+Super+Alt+R), keeping
  Spotify hidden. `--rebuild` (the Settings app's Caelestia changes) rebuilds the overlay while the shell is stopped:
  rebuilt under the running shell, Hyprland dropped it. Exit 3 when that build failed (the shell started again on what
  was there); the changes it skipped are said once the new shell is up (Caelestia is the notification server: said
  during the build, they went to nobody). Each start waits for the shell's config to load (it answers `qs ipc show`,
  30 s at most): one that never does, on the overlay's changes, is stopped and started again on Caelestia as it comes
  (`caelestia-overlay --without-changes <why>`: links only, why written down for `agros-check` and said once the
  shell is up, not marked built, so the next login or update tries the changes again), exit 3; `--without-changes`
  does that at once (`caelestia-start`'s). A shell that won't close in 5 s is killed outright. With a game open, any
  restart (the Settings app's, a rebuild handed over, the shortcut) waits until it closes (`after-games`, in the
  background), and a notification says so. Run outside the desktop (SSH, a text console) or without the desktop's
  environment (no `XDG_CURRENT_DESKTOP`: the shell would start with no Qt theme), it has Hyprland run it instead, once
- **`.local/bin/caelestia-pin`**: pin apps to the launcher or dock from a picker
- **Night light** (`.config/gammastep/config.ini`): off by default. Caelestia's `execs.lua` started gammastep at every
  login; `agros-hyprland-settings` takes that line out (`_execs_sed`) and Settings > Display > Night light
  (`nightlight`, with `nightlight.warmth`, `.from` and `.to`) runs it instead, through `.local/bin/nightlight`
  (`user/apps.lua`, at Hyprland's start and at every load after: a change in Settings, which reloads, follows at once):
  gammastep started with a copy of `config.ini` in `$XDG_RUNTIME_DIR` with the night's warmth and, both hours set,
  `dusk-time`/`dawn-time` (a half hour's change after each; no location needed then), restarted only when that copy
  changed, stopped when it's turned off. geoclue's demo agent (Caelestia's `execs.lua`, both in `agros-desktop`) gives
  it the location. It turns the screens warmer after sunset (6500 K by day, 4000 K at night by default, faded in). Its location comes from geoclue (Arch's: Wi-Fi networks and then the IP, looked up on BeaconDB, its
  default since Mozilla's service closed; nothing to set). `agros-system`'s `/etc/geoclue/conf.d/90-agros.conf` lets
  gammastep (and Maps, for "your location") have it without the agent asking at every login. Without a location (offline, nothing found) gammastep
  waited, untinted, saying nothing; so where the weather has a place (Caelestia's `services.weatherLocation` as
  `lat,lon`, or the place its last forecast was for with that same setting, `~/.cache/caelestia/agros-weather.json`'s
  `data.latitude` / `.longitude`: a town's, or the connection's when it's automatic) the copy has
  `location-provider=manual` and a `[manual]` section with it instead of geoclue (a weather place changed applies at
  the next reload or login). With neither, the row says "Location unknown: set From and To..." (`nightlight
  --unplaced`, the schema's `description_cmd`). Your own `location-provider=manual` in `config.ini` always wins
- **`.local/bin/timezone-auto`**: Settings > Language & region > "Set the time zone automatically" (Caelestia's
  Settings app, `nexus-time-block.qml`; on while `~/.local/state/agros/timezone-auto` is there; off by default). Its
  zone comes from Caelestia's weather location: `lat,lon` through Open-Meteo's forecast (`timezone=auto`), a town
  through Open-Meteo's geocoding, empty (automatic) by IP through ipinfo.io (HTTPS: an attacker on the network can't
  pick it). Not geoclue: it says only coordinates, and the weather location is what you picked. Run at login
  (`user/desktop.lua`), when turned on, and when the page sees the weather location change; set with `timedatectl` only
  when it differs. `agros-system`'s polkit rule (`/usr/share/polkit-1/rules.d/50-agros-timezone.rules`) lets an admin
  (wheel) at the machine change the time zone without the password, so the one at login never asks; for anyone else it's
  left as it is (`--no-ask-password`). No network or no answer: nothing changes. While it's on, the Time zone field only
  shows it
- **`.config/quickshell/widgets/`**: desktop widgets, designed around AgrOS's old Spider-Verse wallpaper and kept as
  they are on Caelestia's (the default now)
  - Comic panels with halftone dots and the film's red/cyan misprint glitch, laid out where the sky was around the
    falling Miles
  - A clock, weather with a 3-day forecast (each day's low, then high, as Caelestia's dashboard), a calendar, "Sixth
    sense" CPU/RAM/GPU/SSD meters (they shake when the PC runs hot), and a now-playing card with controls
  - Weather follows Caelestia's `services.weatherLocation` in `shell.json` (a city, or `lat,lon`; empty finds you by
    IP, as on a fresh install). The pencil by the weather panel's tab (with the mouse over it) types it there, as does
    Settings > Language & region (one picker for both, `.config/quickshell/common/PlacePicker.qml`); it's
    this machine's own, so an update keeps yours and `dotfiles-sync` doesn't copy it into the repo; media shows the same
    player as Caelestia's dashboard
  - The forecast is Caelestia's, the dashboard's: its weather service (every half hour, each minute while it has none:
    `weather_shared` in the overlay) writes what it fetched to `~/.cache/caelestia/agros-weather.json`, shown here while
    it's under 75 minutes old and for the same setting (each fetched its own at its own times, and side by side they
    disagreed); without it (that change off, Caelestia not fetching, the place just changed) the widget fetches its own,
    and says OFFLINE once a fetch gets no answer, until one does (it said LOADING for as long as the network was down)
  - A place Open-Meteo can't find (misspelt) is asked for again each minute, its forecast emptied
    (`weather_geocode_retry`): Caelestia's asked again at once, in a loop, for as long as the shell ran
  - A dimmed skeleton until the first forecast or player arrives; kept updating while windows cover them, so they're
    current whenever the desktop shows; the glitches and the meters' shake only while that screen's workspace has no
    window but floating ones (under a window they were drawn at the screen's rate all the same: ~400 wakeups a second,
    ~120 without them)
  - Started by `widgets-start` once Caelestia has loaded; `user/desktop.lua` blurs behind the panels
  - The GPU meter on an AMD card reads its load and heat from its own files (`gpu_busy_percent`, the hwmon's
    `temp1_input`: FileViews, reloaded with the other meters every 2 s; where they are found once a minute), not a
    process every 2 s
  - Font: `.local/share/fonts/Bangers-Regular.ttf` (Google Fonts, SIL Open Font License)
- **`.config/quickshell/sidedock/pins.json`**: the dock's pinned apps (`caelestia-pin dock`; the folder is named after
  a separate dock it once had)
- **`.config/quickshell/common/Scheme.qml`**: Caelestia's colours for the Settings, Updates and switcher apps (its
  `scheme.json`, followed live; Caelestia's dark scheme until it loads). Each app loads it at run time (a `Loader`):
  Quickshell blocks imports from outside a config's folder, and an app doesn't reload when only this file changes
- **`.local/share/caelestia-greeter/`**: Caelestia-style login screen for greetd (cage + Quickshell)
  - Picks each screen's best mode (`best-mode`, with the rule in `screenmode.py`'s `best()` it shares with
    `system/boot-video-mode`), and lays them out and turns them as the desktop has them; a screen that comes up late
    (amdgpu's HDMI link) is set up as it comes, and its blurred wallpaper made again at its new size (the blur kept
    the first size's picture, squeezed into a part of the turned screen)
  - Once the wallpaper shows, its elements come down onto the screen from in front of it (bigger and out of focus,
    shrinking and sharpening into place): the password bar first, then the rest from the centre outward
  - The wallpaper and colours are copied to it at every login (`greeter-theme-sync`), and each screen's own wallpaper
    (Settings', `screens.<its description>.wallpaper`) beside them as `wallpaper-<connector>`, shown on that screen
  - The login card on the main screen (Settings', else workspace 1's), found by connector and model, by its model, then
    by its connector alone (cage may give its model otherwise); what it saw of the screens and where the card went kept
    in `/var/lib/caelestia-greeter/caelestia-greeter-screens.json` (nothing else of the login screen's is left after a
    login)
  - It shows the last account that logged in (before anyone has, as on a new install: the first account, from
    `agros-greeter`'s `run`, as its install, which runs before the installer makes the account, couldn't name one);
    with more than one account (uid 1000 and up, a login shell), or the last one gone, the person
    pill by the session's opens a list of them (the wallpaper and colours stay the last one's). Each shown by its full
    name (GECOS's first field, `accounts`) where it has one, logged in with its login name. "Caps Lock is on" under the
    password while any keyboard's Caps Lock light is (`/sys/class/leds/*::capslock`, read as it comes up and after each
    key in the password). The session pill opens
    the sessions' list the same way: above the pill, the current one ticked, picked with a click or the arrow keys and
    Enter, closed by Esc or a click elsewhere. Only the sessions that work are listed (`sessionList`): the ones uwsm
    starts and another desktop's own; plain Hyprland, which exits straight back to the login screen, left out, its
    uwsm twin named "AgrOS" (one session: no list to open, no arrow)
  - A wrong password said at once: its PAM service, `/etc/pam.d/greetd`, is made by `greetd-pam` from `greetd.pam` and
    the system's own stack as it is (its auth lines, with nodelay on pam_unix and pam_faillock, which still counts and
    locks out; the passwords keyring unlocked at login, from the template's lines, not for the login screen's own
    `greeter` account), and made again after each `pambase` or `pam` update (a pacman hook), so it follows the system's
    changes. A stack it can't follow leaves the file as it was, said (never one that can't log in; on a first install,
    greetd's own, so the keyring isn't unlocked at login and apps ask for its password). sudo and the text consoles keep
    theirs
- **`.config/hypr/xdph.conf`**: screen sharing without asking each time

## Windows and keys

- **Workspaces** (`user/workspaces.lua`): synced across screens. Each screen has its own 10 workspaces, in screen
  order (the main screen set in Settings 1-10, then top to bottom and left to right 11-20...; another main screen
  chosen, each screen's windows renumbered with it), and every screen always shows the same one of its 10 (a column):
  - Super+N shows N on all of them at once; anything else that changes a screen's workspace (the touchpad's swipe, a
    window moved and followed, the bar, a script) brings the others to the same column a moment later
  - Next/previous (Super+scroll, Ctrl+Super+Left/Right, Super+PageUp/PageDown) stay within the focused screen's 10 and
    stop at its 1st and 10th (no wrap: a scroll a notch too far doesn't fling you from the 10th back to the 1st); the
    swipe past the last one stays there too
  - Moving a window to N (Super+Alt+N, Super+Shift+N without following it, Super+Alt+PageUp/PageDown) puts it on the
    same screen's N; Ctrl+Super+N and Ctrl+Super+scroll go to screen N, or the next/previous screen, same column, and
    Ctrl+Super+Alt+N moves the window there
  - With one screen, Caelestia's own workspaces and keys, unchanged
  - Every key with a number (Super+N, Super+Alt+N, Super+Shift+N, Ctrl+Super+N, Ctrl+Super+Alt+N, Caelestia's on one
    screen too) is bound by its place on the keyboard, the number row's (`code:10` to `code:19`), not by the digit it
    types: AZERTY types its digits with Shift, and Super+1 never came. The same keys on pt and us. The Settings app's
    Shortcuts page counts those as the "mod + 0-9" shortcut's, not as fixed ones (`dots-settings`' `binds_group`)
  - A screen unplugged (or the laptop lid closed, below): each of its workspaces with windows (minimised windows with
    theirs) goes to the next empty workspace of the first screen left, in order, not among the windows already there
    (onto the same number once there are no empty ones). Plugged in again, its windows go back to their own workspaces
    on it, the ones still where they were put (one you've moved since stays). It's remembered by the screen's make,
    model and serial, so a different screen gets nothing, and survives the config reloads screen changes make (in
    Hyprland's runtime folder, `dots-screens.lua`: window addresses only mean something in this session). A screen
    back while the config is still the one loaded for these screens (it left and returned with no reload between: the
    PC waking with a game open, whose close the reload waits for) gets its windows back at once, with no reload: the
    Samsung's window stayed on the MSI's workspace 2 until Overwatch closed. Screens that
    stay take their windows along when their number changes (the 2nd becoming the 1st, and back). Windows parked for a
    screen stay that screen's while they wait: both screens waking from screens-off disconnect in turn (the Samsung, then
    the MSI), and the Samsung's windows, parked on the MSI when it left too, were kept as the MSI's and went to it.
    Hyprland's stand-in while no screen is connected (`FALLBACK`) isn't a screen to it: with both off nothing moves,
    and the first screen back alone, the Samsung, keeps the MSI's windows where they are, kept as the MSI's (they were
    kept for the stand-in, which never returns, and all went to the Samsung when the MSI came back)
- **Laptop lid** (`user/monitors.lua`): closed with another screen connected (docked: logind doesn't suspend), the
  laptop's panel turns off and its windows go to the other screen as above; opened, it's back with them. Closed with no
  other screen: logind suspends as usual. Booting or reloading with the lid closed keeps it off
- **Switchers** (`.config/quickshell/switcher/`, in Caelestia's style; releasing Super/Alt (the modifiers of their
  shortcuts as the Settings app has them: Ctrl for Alt+Tab moved to Ctrl+Tab, not a "previous" one's Shift;
  `user/keys.lua`'s `pick_codes`) or clicking picks, Tab and the arrow keys move, the mouse over a preview only
  highlights it, Escape cancels):
  - Super+Tab: live previews of the workspaces with windows, the current one first, then the last used first (as
    Alt+Tab orders windows), Tab cycling on from the current one
  - Alt+Tab: the current workspace's windows, most recently used first, each preview in its window's shape. The
    ones you minimised (the key, the button, the app's own request) or minimised as they opened come last, the
    latest minimised at the very end, as on Windows (the tag `minimised_last`, set by `dots.minimise_window`); a
    fullscreen window or a game left behind keeps its turn, so Alt+Tab again goes back to it. That one is second
    whatever Hyprland's order says (the tag `minimised_next`, until you focus another window than the one you went
    to): as it's moved away Hyprland hands the focus to a third window of the workspace for a moment, which then
    counted as used after it, and Alt+Tab between a fullscreen video and a game went to the browser instead
  - A × on the selected preview and the one under the mouse: Alt+Tab's closes that window (Hyprland's close, as its
    close key), Super+Tab's moves that workspace's windows, silently, to the nearest other workspace with windows, the
    previous one on a tie (`dots.clean_workspace`); none where there's nothing to move or nowhere to move it. The
    switcher stays open
- **See-through windows**: every window alike, 99.6% opaque, the blur behind just showing (`windowOpacity` in
  `hypr-vars.lua`, over Caelestia's 95%, at which web pages and documents read see-through); the terminal by its own
  background (99.6% in AMOLED: `amoled-apps`; foot's own 78% otherwise)
- **Windows like on Windows** (`user/windows.lua`):
  - Floating by default, with a floating/tiling switch in the bar's right-click menu (remembered in
    `~/.local/state/window-mode`), also on Super+Alt+Space, for every workspace. Switching to floating places windows
    like new ones: maximised windows stay maximised, the rest cascade from the middle at the standard size
  - New windows open in the middle at one standard size: 60% of the screen's height, in a maximised window's shape
    (dialogs and pop-ups keep their own size: Hyprland floats those with a parent window, `user/windows.lua` every
    modal one, by a rule, as one shown before its parent window has appeared has none); several opened in a row
    cascade down and right from there, one title bar apart, as on Windows
  - An app opens on the screen it was started from, not the one the pointer went to while it loaded (Hyprland opens
    a window on the focused screen, which follows the pointer): `user/windows.lua` keeps the screens focused in the
    last 2 minutes (`monitor.focused`) and moves a program's window to the one focused as its process started, or
    the first of its wrappers (a script, Flatpak's `bwrap`: each started in the 30 s before the next, in the same
    cgroup, with no window of its own). Not a program running for over 2 minutes (back from its tray icon: it opens
    where you are), not once one of its windows is on another screen (you moved it), not one a rule put on another
    workspace. Games go by their launcher's screen instead (below)
  - A Steam game shows in the dock under its own name and icon (Steam's shortcut for it), as in the switchers
  - Super+M minimises: the window stays in the dock, dimmed; clicking it, Alt+Tab or Super+Alt+M brings it back.
    Alt+Tab away from a fullscreen window (a game) minimises it, as on Windows; it comes back fullscreen. So does
    an app opened or focused over a game covering its screen (from the app menu, the dock, the bar).
    Alt+Tab between two fullscreen windows (a game and a fullscreen video) leaves both fullscreen: left, they wait
    on one hidden workspace (`special:minimised-<N>`), where Hyprland keeps one window fullscreen and told the one
    already there to leave it. So a fullscreen app is minimised fullscreen to itself only: Hyprland's own state is
    taken off it before it goes and what its app holds is kept (`fullscreen_state`, internal 0 and client 2, which
    tells the app nothing; `layout_aware = false`, or the window changes handler and its app is told on the way).
    Hyprland keeps both states with the workspace, so the same is set again where it waits (`layout_aware = true`
    there, or the game waiting fullscreen on that workspace is taken out of it); there an app that leaves
    fullscreen itself (a video over) is heard, and it comes back as a window. It waits the size of its screen, so
    it isn't seen growing to fullscreen while the shell's borders go, and gets its place as a window back only as
    it leaves fullscreen (a `window.fullscreen` hook): given before it returned, an X11 app (Nuvio) drew at that
    size first. Brought back, a window tagged
    `minimised_fullscreen` that still holds fullscreen is set fullscreen again, after a fullscreen window on the
    workspace it returns to is minimised. A game isn't tagged: it waits fullscreen as it always did, no app arrives
    fullscreen to take that from it, and it's only ever moved (with Hyprland's state dropped under it and the game
    not told, Overwatch came back in a window).
    A game taken out of fullscreen while you were elsewhere (Hyprland does it for a window on its workspace, a game in
    exclusive fullscreen does it itself) is fullscreen again as you go back to it, by hover, a click or Alt+Tab; one
    you make windowed or borderless in its own settings is left as it is (`user/windows.lua`)
  - Super+Alt+F, the title bar button, a double-click on the title bar or an app's own button maximises inside the
    same gaps as tiled windows; dragging a maximised window by its title bar (the plugin's, or the app's own: GTK
    header bars, LibreWolf's tabs, VSCodium's) un-maximises it round the pointer and the drag goes on; resizing it
    just makes it no longer maximised (both need the title bar plugin's hook)
  - Windows resize by dragging their edges and corners (from the border to 6 px outside it), floating and tiled; an
    edge moves only that edge, a corner both (as far along each edge as Hyprland's corner cursor), and a window with a
    title bar resizes upwards from the bar's top, its top corners there (where the bar meets the app is a side; the
    plugin's patch). Not while a game is shown in a window: the grab area of a borderless game reached the next screen
    and the screen's corners, so a click there started resizing it. A game fullscreen, minimised or on a workspace not
    shown leaves them on
  - Snapping, as on Windows (floating mode; not games or fullscreen windows; needs the title bar plugin's hook): let go
    with the pointer at a screen's top edge, a window is maximised; at its left, right or bottom edge, that half; in a
    corner (the last sixth of an edge), that quarter; on the screen the pointer is on. The edges are inside Caelestia's
    border and bar, where the pointer is held while a window is moved; a side with another screen beyond (across the gap
    between screens too) isn't one (the pointer goes on across). A move takes effect after 5 px: a click on a maximised
    or snapped window's title bar (an app's own too, or Super+click) leaves it as it is. A see-through preview (the
    overlay's `SnapPreview.qml`) shows the zone and follows the pointer between zones. Dragged away, a snapped window
    gets back the size it had; maximised or floated by the switch, it's no longer snapped. Snapped windows next to each
    other (side by side or one above the other) share their seam: a two-way resize cursor over the gap (not while a
    special workspace is open over them), where a press resizes that one edge (the plugin takes the press: not the
    app's, nor a title bar button's); resizing one moves every edge on that seam's line (the whole line with four
    quarters) in the same frame, stopping at either app's smallest size. Snapping, its seams and maximise follow
    Hyprland's gaps and border as they are now (Caelestia's Game mode sets them while it runs), as the plugin's seams
    do. Snapped into a half with the other half empty (no window snapped into any of it there), the switcher (its
    `assist` mode) offers that workspace's other windows for it, as Windows' Snap Assist: the one picked fills it
    (`dots.snap_to`), Esc or a click elsewhere leaves it empty
  - Always within reach: after a move and after a screen change, a floating window's title bar is all below the top
    border and at least 150 px of it inside the other borders (not on a side with another screen beyond). A screen's
    size change (a VM window resized) re-fits windows once, from Hyprland's event: maximised ones fill it again, snapped
    ones their zone, with seams that were dragged kept in proportion; a window minimised meanwhile is fitted the same
    way as it comes back (`refit_window`). Maximised and snapped ones (no others) are fitted again a second after
    whatever can change their box settles: the gaps or border (Game mode on or off, the Settings app), title bars on or
    off, the space Caelestia's bar reserves (back after a shell restart); Hyprland's `config.props_refreshed`,
    `layer.opened` and `layer.closed`, which come for much else too, so each only if its box changed. Each seam is kept
    where it was, the new gap across it; edges rounded to the nearest pixel, so on-and-off doesn't creep. A pop-up
    keeps its own size, but one wider or taller than the screen opens shrunk to fit, in the middle, and one opening off
    it is brought within reach. X11 menus and tooltips are never moved into reach: their apps place them
  - The window clicked, or picked in the dock or Alt+Tab, comes to the front; in floating mode the pointer stays
    where it is, and focus follows the pointer (hover, the default) or a click (Settings › Windows). A window closed
    passes the focus to the one used before it on that workspace, as on Windows: with focus on a click always
    (`focus_on_close` "mru"); on hover to the one under the pointer, and to the one used before it when there's none
    (the pointer on the bare desktop: a moment after, `user/windows.lua`'s `window.close`), so one always has it
  - Clicking a notification brings the app that sent it to the front (or opens it)
- **Title bars** (`user/titlebars.lua`), on floating windows only:
  - Minimise, maximise (a restore icon when maximised) and close, styled like Caelestia, with a hover highlight:
    40 px wide and the bar's full height, side by side at the right edge, no background until hovered
    (a rounded rectangle inside the button: faint white for minimise and maximise, the power button's red for close)
  - The only window buttons there are: GTK apps (LibreWolf included, and any installed later) draw none (the GTK button
    layout, set by `agros-welcome`), VSCodium's are hidden (`window.controlsStyle`); apps that can't turn their own
    off (Steam, Proton VPN) get the bar all the same, so every window looks and maximises alike
  - None on fullscreen windows or games (the `game` tag: Proton's `steam_app_<id>`, Lutris's, the Epic Flatpak's,
    gamescope's and native Steam games; often borderless over the whole screen), X11 menus and pop-ups (Caelestia's `xwl_popup` tag, Wine's
    included)
  - The hyprbars plugin with my patch (`.local/share/hyprbars/hyprbars.patch`, and `hyprbars-next.patch` beside it for
    the next Hyprland, whose plugins renamed what the patch uses: `hyprbars-build` takes it where the first doesn't apply,
    until that release is out and it becomes `hyprbars.patch`; hover highlight, restore icon,
    un-maximise on drag, square buttons; it also hooks Hyprland's drag start, for any window, bar or not: a drag of a
    maximised window by the app's own title bar or edges, and edge resizes moving one edge only; and every drag for
    the snapping: each one's start, after 5 px for a move, the new size then taken up by the drag (`updateDragWindow`),
    each step and its end told to `user/windows.lua`, the pointer held inside the screen's free part while moving, the
    seam cursor and press between snapped windows, `hl.plugin.hyprbars.min_size` and `animate` (a window's close and open
    animations, for minimising and bringing back) for Lua; and a screen in HDR
    switched back on, DPMS on after the PC wakes, sent its HDR signal in that same commit: Aquamarine sends HDR
    metadata only in a commit marked as changing it, the driver's resume had dropped it, and the MSI woke in SDR), built by
    `hyprbars-build` for the running Hyprland into `~/.local/lib/hyprbars/`. It runs
    as Hyprland starts (`--login`): after a Hyprland update or a patch change it rebuilds in the background, with the
    packaged build meanwhile (`agros-hyprbars`: the same patch, built by `hyprbars-build` in CI for the Hyprland
    there, in place of the AUR's plain one; loaded only when built for the running Hyprland, its commit in it and its
    ABI hash in the stamp beside it, `/usr/lib/libhyprbars.built-for`: on any other, a point release or the same one
    rebuilt against other libraries too, the plugin's own check refuses it with a red "Version mismatch" error on
    screen), and a notification if the build fails. No build at all when the packaged one is that very build (its
    stamp has this Hyprland's ABI hash and this patch's sum): a new account's first login, and the update's build for
    each user (`--prebuild`, the pacman hook), which held the shutdown's install up compiling the same plugin. On the live USB (no compiler) only that packaged build, when it matches.
    A build that crashes Hyprland as it loads is loaded no more after two logins in a row it did so (30 November 2026:
    the packaged one, an AVX-512 build, sent Hyprland into its safe mode at every login): its file's hash noted before
    each load (`~/.local/state/agros/hyprbars-loading`) and cleared once Hyprland still answers 3 s after; one left at
    the next login counted (`hyprbars-crashed`), a load that survives clearing it. Left out, it's said in a
    notification, and a new build (another hash) is tried as any (not at one crash: a session ended in those seconds
    looks the same)
- **Keys** (`user/keys.lua`):
  - Ctrl+Shift+Esc opens Mission Center (Task Manager; the open one if there is); Print selects an area to screenshot, the
    screen frozen, opened in Caelestia's editor: `caelestia screenshot region -e`, as Caelestia's own Super+Shift+S
    (Caelestia 2.7.0 dropped the screenshotFreeze shortcut it used, and caelestia-cli 2.0.0 no longer opens swappy)
  - Ctrl+Super+Alt+R restarts the shell
  - Scroll Lock as a real lock with its keyboard light, like Caps and Num Lock (`.local/bin/scroll-lock`: builds your
    layout's keymap with Scroll Lock on a free modifier, which Hyprland loads, and keeps the bar's icon in step with
    the light)
  - Caps/Num Lock badges follow whichever keyboard was used last
  - A VMware Workstation window focused: every key reaches the VM, Super shortcuts too (Hyprland's `vm` submap, with no
    other binds), until another window has the focus or Ctrl+Alt+Esc

## Screens and colours

- **`user/monitors.lua`**: the shared rules and a
  fallback for any other screen (to the right of the others); **`user/hosts/<hostname>.lua`**: one machine's own
  screens, loaded on that machine only (the owner's, kept out of `/etc/skel`: `LegionCachy.lua`: the laptop's OLED and a Samsung LF27T450F; `TerraCachy.lua`:
  the desktop's Samsung C24F390 at its fastest mode). Copy it under your machine's hostname to fix a
  screen's mode or position by hand. The Settings app's Display page goes over both (`screens.*` settings, by the
  screen's full description, serial included: two of one model each keep theirs; by its connector's name when it has
  none, a VM's): what's set there is applied on top
  of the rule that applied to that screen, so a field left empty keeps it. The main screen goes to 0x0 (the first
  screen: workspaces 1-10, and the windows of a screen unplugged) and the others to its right unless given a position
  (there, or by the host file); the last screen on can't be turned off (all set off: the main one stays on, else the
  laptop's panel, else the first by name). A mode the screen no longer has is left out (the rule it had applies). A
  screen's settings stay while it's unplugged. Applied by a Hyprland reload (`hypr-reload`, after any game)

## Games

- **`.config/environment.d/shader-cache.conf`**: keeps compiled game shaders (the NVIDIA driver would otherwise trim
  its cache, and games stutter again; Mesa's, AMD's and Intel's, given 10 GB in place of its 1 GB, which Overwatch
  alone fills)
  - Steam's games keep theirs in the driver's own folder (`~/.cache/nvidia`) however Steam was started: Lutris no
    longer points the Steam it starts at a folder of its own (lutris-overlay's `steam_shader_cache`), where they were
    compiled again apart (a long black screen at a game's start). `agros-links` moves the ones already there in, once
  - A replaced driver's shaders (a folder per driver build, never read again) go once the driver's version changes
    (`agros-links`, at login and after an update: those last written before the driver was installed)
- **`.local/bin/steam-start`**: Steam in the tray, in a scope of its own (listed as an app, with its games inside).
  Lutris starts Steam games through it, so one launched while Steam is closed doesn't open Steam's window. No store
  launcher starts at login: Lutris does, in its tray. Steam's launcher entry (the app menu's, the dock's, `steam://`
  links') is AgrOS's `.local/share/applications/steam.desktop`, the same id, name, icon and actions as Steam's own,
  running `steam-start --window` (its window, not the tray): started from there, Steam got no `game-hdr`. It runs
  before Steam starts and again once it has closed (in its scope, after it), so a game installed meanwhile gets it
  before its next start. Flathub's Steam (`com.valvesoftware.Steam`, AgrOS's: `flatpak-apps`)
  when it's installed, before the system's (one you installed yourself): started the same way through `flatpak run`, its sandbox first let see what
  `game-hdr` reads in there (`flatpak override --user`: `xdg-config/dots`, `xdg-run/hypr`,
  `xdg-run/agros-last-input`, that file made first if it isn't there yet: a file is only seen in there if it was as
  Steam started). A game for Flathub's Steam while it's closed (Lutris's Play): Steam started with it, and the game
  handed to it again while Steam drops it at once (its `gameprocess_log.txt` has it out of the running list
  within 10 s of starting it; 10 s apart, 5 times at most; a game Steam hasn't started within 2 minutes is
  left to it). Only once Steam has started it: till then a second Steam is Steam itself and never returns. Its containers share one library cache, rewritten by each as it starts (Steam's own, then its driver checks
  under Proton, for about a minute), and a game started meanwhile found it unusable and never started (`libdl.so.2`
  not found, exit code 127, ValveSoftware/steam-runtime#878). A game running already isn't started twice. Its own entry is hidden (`com.valvesoftware.Steam.desktop`, `Hidden=true`), so the menu has one
  Steam; `game-focus` closes it and Lutris's Steam entry opens it through `flatpak` too
- **`.local/bin/game-hdr`**: games in HDR on a screen that takes it, and only there. A launch wrapper. A game opens on
  the screen it was started from: the last click in the 5 minutes before that wasn't in an ordinary app's window
  (the bar, its dock and tray menu, the app menu, the desktop: the shell's, on no window; or a launcher's window:
  Steam, Lutris, Faugus, Heroic, a store's launcher), or Super pressed (the app menu): `user/windows.lua`'s
  `dots.note_input` writes it to `$XDG_RUNTIME_DIR/agros-last-input`. A click in another app doesn't count: one on
  the other screen's browser while the game loaded took it, and the game opened under the pointer. Nor does a click
  that opened an app: when an ordinary app's window opens (not a launcher's, a game's or an X11 menu), the clicks on
  its screen in the 10 s before are taken back and the one before them counts again (a browser opened from the other
  screen's dock while Lutris still started Steam took the game there). None: the focused screen. That screen is passed to the game (`AGROS_GAME_SCREEN`),
  and `user/apps.lua` moves the game's window there as it opens (onto that screen's shown workspace, before it goes
  fullscreen), not to the screen the pointer went to while it loaded; a game started otherwise (Faugus, a shortcut)
  goes to the screen a launcher was last clicked on within the 2 minutes before. When that screen takes HDR (its EDID's HDR metadata, read
  as the Settings app does), it
  starts with Proton's Wayland driver and HDR (`PROTON_ENABLE_WAYLAND=1 PROTON_ENABLE_HDR=1 DXVK_HDR=1`; XWayland has
  no HDR); elsewhere as it is. A game whose launch options set either already is left alone (`PROTON_ENABLE_HDR=0`
  keeps one in SDR), so is Steam itself (Lutris's Steam runner: its environment would reach every game), and all of it
  with Settings' `games.hdr` off. `--install` (by `steam-start`, Steam closed: before it starts and after it closes)
  puts it in every installed game's Steam launch options (Flathub's Steam's too: there it copies itself and
  `dots-settings` into the sandbox's home, `~/.var/app/com.valvesoftware.Steam/.local/bin`, where the launch options'
  `~/.local/bin/game-hdr` leads in there; with no `hyprctl` in there it asks Hyprland's socket for the focused
  screen), the wrapper of AgrOS's old `nvidia-shader-fix` taken out (a Cyberpunk 2077 fix for the system's Steam, which
  AgrOS no longer installs: gone, a game naming it wouldn't start), and as Lutris's
  command prefix when there are no Lutris system settings yet (in `~/.config/lutris` when that folder exists, as Lutris
  reads it, else its data folder; the `lutris` wrapper writes it too, for whoever plays only there). It also starts every game with `MANGOHUD=1` while
  Settings' `games.mangohud` is on (off by default), unless the game's launch options set `MANGOHUD` themselves.
  And, with `games.hdr` on, `--install` keeps Steam's default Proton (`config.vdf`'s `CompatToolMapping` `"0"`, Steam
  Play for every game not set otherwise) on the newest GE-Proton in `compatibilitytools.d` that's out
  `AGROS_PROTON_WAIT` days (3, by its `version` file: umu fetches each release the day it's out into the same folder,
  and that had become every Steam game's default at once; never one its maker took back, `update-kinds`'s
  `~/.local/state/agros/proton-withdrawn-*`): its Vulkan layer
  (`WINE_WAYLAND_STEAM_OVERLAY_LAYER`, which GE-Proton sets itself with the Wayland driver and Steam's overlay
  loaded) gives Steam's overlay the mouse and keyboard under Proton's Wayland driver; the overlay takes them through
  X11 only (`gameoverlayrenderer.so` hooks `XNextEvent`...), so under CachyOS's Proton it showed and took no click
  (Shift+Tab, in-game purchases). The layer draws the overlay's pointer as a see-through surface of its own over the
  game, so a game on the Wayland driver is left out of the rule that ignores every window's alpha (`user/apps.lua`,
  `force_rgbx`): with it the pointer sat on a black square. And the overlay as bright as the desktop there: in an HDR
  game Steam's own layer draws the overlay with its white at 203 nits, a number fixed in it (Steam's "SDR content
  brightness" is gamescope's alone), greyed out beside a desktop at Settings' brightness. It hands that to its shader
  in one push constant (16 bytes for the fragment stage, `{203.0, 0, 0, 0}`), and `agros-overlay-white`'s Vulkan layer
  puts the screen's desktop white in its place (Hyprland's `sdrMaxLuminance` as the game starts, in
  `AGROS_OVERLAY_WHITE`), nothing else. `--install` copies the layer into Flathub's Steam's home
  (`.local/lib/agros-overlay-white.so`, listed in `.local/share/vulkan/explicit_layer.d/`), and the wrapper names it
  in `VK_INSTANCE_LAYERS` for a Proton game it starts in HDR: a layer named there loads below every implicit one,
  Steam's too (as GE-Proton's
  `VK_LAYER_GE_hdr_colorspace`, which is what tells Steam's layer the game is in HDR), and one that's missing or of
  the other architecture is only a line in the log. A game whose launch options set `AGROS_OVERLAY_WHITE` (`0`: none)
  or `VK_INSTANCE_LAYERS` is left alone; a Steam that sends its white otherwise gets its own 203 back. Steam's
  default Proton is changed only while it is CachyOS's Proton, none, or the one it set last
  (`~/.local/state/agros/steam-default-proton`): one you picked stays, so does a game's own. The games outside Steam
  the same, the latest GE-Proton: `lutris-library` moves each Lutris game on CachyOS's Proton or a set GE-Proton build
  (an install script's pick), and the Wine runner's default, to Lutris's `ge-proton` (umu keeps it on the newest; a
  game on another Wine kept), after each change to Lutris's library; `agros-links` sets Faugus's `default-runner` to
  `Proton-GE Latest` (Faugus downloads it before a game) at each login while it's CachyOS's (Faugus's own default) or
  none, in its Flatpak's config where that's installed. Faugus's Flatpak keeps its Protons in
  `~/.local/share/Steam/compatibilitytools.d` (by your home's own paths, its games' menu entries in yours too), a link
  into Steam's Flatpak folder its sandbox can't see: `flatpak-apps` (`game_flatpaks`) lets that folder in, else it
  found none there and didn't start. Protontricks' Flatpak is let see the games drives (`/run/media`, `/mnt`), and
  MangoHud's Vulkan layer is installed for Steam's runtime branch (that runtime doesn't download one itself). The Epic Games Launcher's Flatpak (`game-hdr --epic`, by `flatpak-apps` at each login): no launch options, and
  its games get none of its environment; its hook installs the shim `EGL_UMU_SHIM` names as each of its Proton
  runtimes' `proton`, so AgrOS's (`~/.var/app/com.epicgames.launcher/data/agros/egl-shim`, beside copies of `game-hdr`
  and `dots-settings`, marked `egl-umu-shim` or the hook takes it for a Proton of its own) starts the game through
  `game-hdr` in the sandbox, then the Flatpak's own shim (a copy beside it, its hook skipped:
  `EGL_UMU_SHIM_FRESH`), which runs umu; `EGL_PROTON_PIN=GE-Proton`, the latest GE-Proton; let see what `game-hdr`
  reads, `~/Games` (its install folder, otherwise lost in its sandbox) and `/run/media`. No MangoHud there: the Flatpak
  declares no Vulkan layer extension point. Its launcher's window (`EpicGamesLauncher`) counts as a launcher for the
  screen a game is started from. Lutris lists your Epic games as before, through the Flatpak: `lutris-library` makes
  each one the Flatpak has installed (its `installations.jsonl`) installed in Lutris, opening it by Epic's link
  (`flatpak run com.epicgames.launcher com.epicgames.launcher://apps/<namespace>%3A<item>%3A<app>?action=launch`),
  and not installed again once the Flatpak no longer has it; lutris-overlay's `egs_flatpak` makes Lutris's Install
  open its install there (`?action=install`), not Lutris's own Windows Epic launcher, which is no longer offered under
  Launchers (one installed before is Lutris's alone: AgrOS's sync of its games and its tray menu, `epic-tray`, are
  gone). `lutris-library.path` reruns it when the Flatpak's `installations.jsonl` changes. A game's window there has
  the class `steam_app_<its Epic namespace>` (umu's game id): `apps.lua` tags it `game`, which Caelestia's rule (digits
  or `default`) misses, and the dock finds its app by the prefix its menu entry names, before the Flatpak it runs in.
  Its menu entry's icon is taken from the game's own `.exe` (`agros_egs_<app>`): Lutris's for an Epic game is Epic's logo
- **`.local/bin/hdr-pattern`**: the HDR calibration's pattern (`show <screen> white|black <nits> <width> <height>`,
  `hide`): the screen shader described with the Display page's HDR settings above, written under
  `$XDG_RUNTIME_DIR` and set through `hyprctl eval`. Refused on a screen that isn't in HDR; a config reload takes it
  off too (AgrOS's config sets no screen shader)
- **`.local/bin/steam-installed-games`**: installed games, for the bar's Steam menu. Also the one reading of Steam's
  folders (the system's, else Flathub's), its libraries and their games' manifests (Steam's tools left out), loaded as
  a module by `game-hdr`, `agros-drives` and `lutris-library`
- **`.local/bin/app-names`**: the app menu's names and descriptions made uniform, for any app installed: what it is
  as its name where AgrOS knows a plainer one (gThumb "Photos", foot "Terminal", its `KNOWN` list), the app's own name first in its description then ("gThumb · view and edit
  pictures") and among its search words; else its own name. Each
  description one short line: AgrOS's for the apps it knows, else the generic name or the comment's first part,
  capitalised, no full stop. Written as an entry of its own in `~/.local/share/applications` over the app's (marked
  `X-AgrOS-Names` with the app's file: made again when that changes, removed when it's gone, hidden by `NoDisplay` or
  the launcher's `hiddenApps`, or needs none), its names in other languages dropped (they'd show instead). An entry
  there that isn't one of these (yours, AgrOS's own copies, Lutris's and Steam's games) is never replaced; a game's with
  no description gets `Comment=Game` (the menu showed its name twice). Run by `agros-scripts`' `app-names.service` at login and
  `app-names.path` whenever the menu's folders change (packages, yours with Lutris's and Steam's games, Flatpaks)
- **`.local/bin/flatpak-apps`**: the everyday apps as Flatpaks from Flathub, so App Store (Bazaar) is the one place
  for your own apps and the system's packages are the desktop and the apps AgrOS hooks into (Lutris, VSCodium,
  Files, Disks; Steam's controller rules, `steam-devices`, which its
  Flatpak needs). System-wide, as Bazaar
  installs them itself: it lists one installed for a single user but shows no version for it nor updates it; without a
  password for an administrator (Flatpak's polkit rule: `wheel`, the user's session at the machine, a login service's
  too), else for that user (a standard account). Each installed once (listed in `~/.local/state/agros/flatpak-apps`): one
  removed in App Store later stays removed, one installed already counts as done, and one of these installed for the
  user alone is moved system-wide (its data in `~/.var/app` is the user's either way). Right after each install, before
  it can be opened, the package's settings are carried over, never over any it has: folders to its Flatpak's
  (`~/.var/app/<id>/config|data/...`: LibreOffice's profile, Obsidian's vault list, qBittorrent's settings and torrents,
  Pinta's, LocalSend's, Proton Pass's, GOverlay's, Equibop's and Proton VPN's with their logins; Steam's moved, not
  copied, its games being gigabytes: `~/.local/share/Steam` and `~/.steam` into `~/.var/app/com.valvesoftware.Steam`,
  the Flatpak's home, where the links inside lead to the same paths; not installed while Steam is open, as it would
  open fresh in its place, and moved at each run while it's installed and closed, where it has none yet; then
  `~/.local/share/Steam` is a link to its folder: Lutris and umu, which runs Proton for Lutris and Faugus, keep their
  Protons in its `compatibilitytools.d`, shared with Steam, and would make a Steam folder there again; scripts that
  read Steam, `steam-installed-games`, take a link into the Flatpak's home for Flathub's Steam; its overlay's Vulkan
  layer is listed in that home too, `.local/share/vulkan/implicit_layer.d/steamoverlay_{x86_64,i386}.json`, each run,
  only where missing: Steam can't write them in there (flathub/com.valvesoftware.Steam#1591), and a game then ran
  Steam's overlay library without its layer, so no overlay and, the library's input queue never emptied, each key
  and mouse move holding a frame 50 ms after some 40 minutes of play, ValveSoftware/steam-for-linux#11446), and dconf's (`dconf dump`) into its own settings file
  (`config/glib-2.0/settings/keyfile`, GLib's keyfile backend) for Mission Center; the other
  GNOME apps bring theirs themselves (their `migrate-path`). Flatpaks get Caelestia's GTK colours (`flatpak override
  --user` reading `~/.config/gtk-3.0` and `gtk-4.0`) and its GTK theme (adw-gtk3, dark and light, as Flatpaks);
  qBittorrent's Qt doesn't follow. Run by `agros-welcome`'s Flatpak step and `agros-scripts`' `flatpak-apps.service` at
  each login (a home from before: the update took the packages away, `agros-retired`); one that failed is tried again
  at the next. `amoled-apps` themes LocalSend's and Obsidian's Flatpak settings (the package's in a home not moved yet);
  a Flatpak whose menu entry's name isn't
  its package's (LibreOffice's, Obsidian's, LocalSend's, Proton Pass's) is put in its place in your default
  apps (`mimeapps.list`), the dock's pins and the app menu's favorites as it's installed; Task
  Manager (Ctrl+Shift+Esc, the bar's menu) starts by its menu entry (`gtk-launch`: a Flatpak has no `missioncenter`)
- **`.local/bin/flatpak-apps`** also: a runtime installed both for you and system-wide (an app installed for you
  pulled in its own copy) has yours removed at each login (`dedupe_runtimes`: `--force-remove`, your apps run on the
  system's, then whatever that left unused): 3.7 GB on a machine that had them all twice
- **`.local/bin/agros-drives`**: the games drives ready at login, their Steam libraries in Steam. A user service
  (`agros-scripts`' `agros-drives.service`, at every login, in the login session before its apps start
  (`graphical-session-pre.target`), so Steam started with a game at login finds its library. Not at boot: an account
  with lingering on, which Hermes' gateway turns on, starts its user services before anyone logs in, and polkit
  mounts only for an active session. Not on the live USB either, where it mounted the disk AgrOS goes
  on and the installer offered no "Erase disk" for it) mounts each internal partition with a Linux filesystem
  (btrfs, ext4, XFS, F2FS) nothing mounts yet through udisks, at `/run/media/<you>/<label>`, as the file manager would:
  never the system's own, a removable drive, NTFS/exFAT (Proton's games don't run from them) or one `/etc/fstab` lists
  (its own mount, or `noauto`); a btrfs over two partitions is mounted once. `agros-system`'s polkit rule
  (`50-agros-drives.rules`) lets an admin at the machine mount an internal drive without the password, so no prompt
  comes out of nowhere at login. Then each Steam library on those drives (a folder with `steamapps`, up to 3 folders
  down) missing from Steam's `libraryfolders.vdf` is added; one Steam lists under another folder (its `contentid` the
  same: the drive's label changed, or it was mounted elsewhere) gets the new folder, its games kept. Only added to,
  never removed from, and not while Steam is open (it writes its own list over this one when it closes: the next login
  adds them). Flathub's Steam too: it's first let see `/run/media` (`flatpak override --user
  --filesystem=/run/media com.valvesoftware.Steam`, once, as Flatseal would), and given nothing if that couldn't be set
- **`.local/bin/lutris-library`**: Lutris's Games view lists every game you own on Steam, EA, Ubisoft, Epic, GOG,
  Battle.net and Rockstar, installed first and the rest below (opening one installs it through its store). One run at a
  time. Rerun after every store sync by `.config/systemd/user/lutris-library.path`; an open Lutris shows the changes at
  once (the overlay's `library-refresh` action, asked over D-Bus; a plain Lutris once restarted), told only when what
  it shows changed (not an empty category: Lutris deletes those as it refreshes, and that write started the next run,
  every 22 s while Lutris was open). Installed Steam games
  join even when Lutris can't read the Steam library (game details private), with their covers (Steam's own copy when
  Lutris can't download one). A game on more than one store shows once: an installed
  copy, else the Steam one. The other copies go to Lutris's Hidden category. The store launchers (EA app, Ubisoft
  Connect, Battle.net, GOG Galaxy, Rockstar, Steam; not Epic's, its Flatpak AgrOS's) are listed under Launchers in the sidebar (Library, below
  Uncategorized), installed or not: open one there to install it through Lutris (`agros-welcome` lists them too at the
  first login, making Lutris's folders and database first if it has never run). Steam installed on the system is listed
  installed: it opens it. A launcher lutris.net has no cover for gets one from `/etc/skel/.local/share/lutris/coverart`
  (Rockstar's, this repo's `.local/share/lutris/coverart`)
- **`.local/bin/lutris`**: Lutris with the changes in `.local/share/lutris-overlay` (built into `~/.cache` the first
  time after Lutris or the changes update; Lutris starts unchanged, with a notification, if they no longer fit)
  - The grid splits into collapsible "Installed" and "Not installed" sections (`sections.py`), its covers a little
    bigger or smaller so the columns fill the window's width
  - Each game's store icon (Steam, EA, Ubisoft, Epic, GOG) in its cover's bottom-right corner, in light grey
    with the logo cut out of it (Ubisoft's: just the swirl), on the cover darkened
    towards that corner (`patch.py`). EA, Battle.net and Rockstar have no icon in Lutris: theirs are in
    `.local/share/lutris-overlay/icons` (Simple Icons). The sidebar's sources get the same icons, drawn the same way
  - Every cover in the Games view fills the same box, cropped at the edges (Steam's covers are 2:3, Lutris's 3:4)
  - Covers with rounded corners
  - Right-click → "Hide game from library" for uninstalled games too
  - The store launchers only under Launchers in the sidebar (a Library row, below Uncategorized), not among the games
  - A `library-refresh` action (D-Bus) for `lutris-library`: its changes show without a restart (not a setting)
  - Battle.net among its sources (Lutris turns on only Steam, EA, Ubisoft, Epic and GOG); switched off in Lutris's
    preferences, it stays off
  - Rockstar Games among its sources (Lutris has none; `rockstar.py`), like Battle.net with its sign-in (both
    `signin.py`): connect your
    Rockstar account (its own sign-in page) and it lists the games on it, read from inside the signed-in site
    (Rockstar has no public API); each reload signs in again unseen, else keeps the last list. Signed out, its games
    leave the Games view. Installing one installs the Rockstar Games Launcher first if needed, then adds the game and
    opens the launcher, where you install it. Playing it from Lutris then starts it through the launcher: its entry
    runs a batch file of its own in the launcher's prefix (`drive_c/agros/rockstar-<id>.bat`), which reads the folder
    the launcher installed it in from the registry (`HKLM\SOFTWARE\[WOW6432Node\]Rockstar Games\<title>`,
    `InstallFolder`) and runs `Launcher.exe -launchTitleInFolder "<folder>"`; not found there (not installed yet, or a
    title whose key isn't its name: only GTA V's and RDR2's are known), the launcher opens as it is
  - Steam games start Steam through `steam-start` (its Steam runner setting, written if you have none)
  - Started at login in its tray only (`LUTRIS_START_HIDDEN=1`)
  - Games with no proper cover (none, a wide one, or Steam's padded one: its header art on a stretched background, when
    the publisher uploaded no cover) get one from SteamGridDB: `.local/bin/lutris-covers`, run in the background when
    the library or the key changed, one run at a time. Needs a free API key (steamgriddb.com → Preferences → API) in
    `~/.config/dots/steamgriddb.key`, not in this repo; without it nothing happens
  - Its window, closed for a game ("Minimize client when a game is launched"), doesn't come back when the game closes:
    Lutris stays in its tray
  - Opening it while it runs in the tray doesn't redo its start-up (GPU checks that made the mouse stutter, a scan of
    every game folder): once per run
  - The GPU's name and ID (`vulkaninfo`, which also stutters) asked once per boot, at the login start
- **`.local/bin/game-focus`**: a user service (`.config/systemd/user/game-focus.service`)
  - A Steam game's sound plays only while its window is focused (other apps keep playing; a game you muted yourself
    stays muted)
  - In tiling mode, a game that goes fullscreen next to other windows moves to the first free workspace, and you with
    it; in floating mode it stays where it opened (Alt+Tab minimises it), and switching to tiling moves it then
  - When a game asks for attention (what flashes orange on the Windows taskbar), a notification shows until you clear
    it or go back to the game (also while it's minimised); clicking it takes you there
  - Closing a game closes its client: its store launcher (EA app, Ubisoft Connect, Epic...) a minute later (after its
    cloud save upload) unless its window is open: one Lutris started just to launch the game (the same
    `LUTRIS_GAME_UUID`) is minimised as it shows its window again (Epic does, white under the game's Wayland mode) and
    closed all the same. Steam 15 s later if it's only in its tray (its window isn't
    open) and no other game is running or starting. What still runs of a Proton game two minutes after its
    last window closed (a game that doesn't exit, its crash reporter) is ended once it's idle, so Steam doesn't count it
    as running (not while it reads or writes the disk, a save; using CPU alone for about 10 minutes: hung, ended)

## Shared helpers

One problem, one place: the scripts call these (beside themselves, `$(dirname "$(readlink -f "$0")")/<helper>`, so a
helper a package update just brought works before `agros-links` has linked it), never their own copy of the logic.

- **`.local/bin/after-games`**: waits while a game is open; the update check, `lutris-library`, `hypr-reload`,
  `hyprbars-build` and `caelestia-restart` run after it, not while you play. What a game is: `game-focus --game-open`
  (its `is_game`, the one definition: a store launcher's window isn't one; `dots.is_game` in `user/apps.lua` agrees)
- **`.local/bin/store-launchers`**: the store launchers that run under Wine beside their games (EA app, Ubisoft
  Connect, Epic, Rockstar's...), one list read by `game-focus` and `user/apps.lua`: not games, though under Proton
  their windows get the games' class
- **`.local/bin/hypr-reload`**: the one way to reload Hyprland's config: after any game (a reload takes a fullscreen
  game out of fullscreen), Hyprland named (works from an SSH login or a text console). Used by the Settings app
  (`dots-settings`), `vm-screen-follow` and `user/workspaces.lua`. Exit 3: another reload already
  waits for the game and reads the config then (`user/workspaces.lua` waits for that one before putting windows back)
- **`.local/bin/qs-running`**: whether a Quickshell config is running (`qs list --all` read whole: `grep -q` quitting
  early got qs a SIGPIPE, which `pipefail` took for "not running"). Whether Caelestia runs from the overlay:
  `caelestia-overlay --running` (its folder's path resolved too), `agros-welcome`'s and the overlay's own
- **`.local/bin/notify-when-up`**: the one way to notify at login or from a hook: tried again for up to a minute, as
  Caelestia is the notification server and one sent while it isn't up (login, a restart, a rebuild) went to nobody.
  Used by `dots-warn`, `agros-check`, `hyprbars-build`, `agros-welcome`'s offer,
  `caelestia-restart` and `hypr-reload` (each waiting for a game), `update-kinds`' notices, `agros-each-user --notify`,
  `appimage-open` and `claude-notify` (Claude Code waits on its hook:
  2 s of tries, not a minute)
- **`.local/bin/dots-warn`**: the one way to warn that something in the setup needs a look (a critical notification
  from "AgrOS", sent by `notify-when-up`). Used by the Lua config, the overlays (Caelestia's, Lutris's),
  `caelestia-restart`, `agros-check`, `agros-links` (settings kept with AgrOS's new version beside them: marked said
  only once it got through) and `service-failed@.service`
- **`.local/bin/notify-wait`**: a notification that waits for its click (`notify-send -w`) and gives up when Caelestia
  restarts, so a click on a new notification can't reach an old one (used by `game-focus`, `update-apps` and
  `agros-welcome`'s offer, which is sent again once Caelestia is back)
- **`.local/bin/json-edit`**: a JSON settings file changed by a jq filter, under its lock, replaced whole, tried again
  while Caelestia is rewriting it (Caelestia's `shell.json`: the weather place from the place picker and
  `agros-personal`, the app menu and dock pins from `caelestia-pin`; Equibop's theme from `flatpak-apps`). An
  empty file (Caelestia mid-rewrite) is left alone, not started again; a link stays a link (its target replaced), and
  the file keeps its mode. `json-edit --lock <file> <command>`: a command
  under the same lock (`caelestia-pin`'s dock order: its check, the change and its note as one)
- **`.local/bin/nvidia-screen`**: whether an NVIDIA card drives a screen (`--id`: its PCI address), for VA-API on it
  (`uwsm/env.d/nvidia-vaapi.sh`, by its installed path: read before `agros-links` runs) and the desktop widgets' stats
  panel's GPU meter
- **`.local/bin/fail-streak`**: counts a failure that keeps coming back, so it's given up on at the third run in a row
  rather than tried for good (`agros-welcome`'s VSCodium step)
- **`.local/bin/wait-online`**: waits (at most ~2 min) for the network at boot or login (`auto-update`,
  `hyprbars-build`, `timezone-auto`); any HTTP answer is online, an error too: only no connection waits
- **`.local/bin/pacman-lock-holder`**: what running may hold pacman's lock, the one list of what takes it
  (`auto-update`, also before it takes out a stale lock of the boot's download, and `agros-check`); one only reading
  (a query, a search or info, the files database, `paru -G`, what it would do printed, `-p`/`--print`/`--print-format`,
  an upgrade's too, `-Sup`, but not with `-y`/`--refresh` or `-c`/`--clean`, which take the lock) doesn't, nor one on
  another database
  (`-b`/`--dbpath`, or another system's, `-r`/`--root`; a plain pacman is on `/var/lib/pacman`'s). `agros-check` says
  none left behind while the boot's download runs (`downloading`): AgrOS's update code installed first from its lists
  holds pacman's own lock too
- **`.local/bin/battery-low`**: whether the computer runs on a battery nearly empty (off its charger, below 15%; the
  computer's own batteries, not a mouse's): the shutdown's install (`auto-update`) and `update-apps` install nothing
  then
- **`.local/bin/updates-pending`**: the updates waiting from a `pacman -Qu`/`paru -Qua` list, those `pacman.conf` holds
  back left out (`update-apps`, `update-kinds`, `auto-update`, `auto-update-aur`)
- **`.local/bin/update-first`**: AgrOS's own update code to install before an update decides anything: `agros-scripts`
  (`update-apps`, `update-kinds`, `update-gate`, `soname-hold`) and `agros-system` (`auto-update`), each installed
  with a newer version on the lists the update installs from (`--dbpath`: the boot's download; one `pacman.conf` holds
  back left out), as `agros/<name>`. Run by the old code, an update missed what came in it: r622's `update-gate`,
  without `soname-hold`, let sndio 1.11 through before `[agros]`'s `libcava` rebuild (Caelestia didn't start), and
  qView's removal didn't run in the update that brought it. Both are `any` packages of scripts; none is named when
  installing them alone would take anything else (pacman's own dry run, `-Sp`: a newer library or another package, a
  partial upgrade of the rest of the update), said on stderr, and the update goes on with the code it has. Its callers
  install them and start themselves again: `update-apps` and `auto-update` (the boot's and the shutdown's).
  `agros-hyprbars` goes with a new `agros-scripts` when it takes nothing more (a new Hyprland series: it waits for the
  rest): it's built from the hyprbars patch in `agros-scripts`, and it's what login loads while the account's own build
  is behind that patch. On 30 November 2026 the patch went first alone, and login loaded the older packaged plugin.
  Only when it's built for the Hyprland installed (its version starts with that Hyprland's, `0.57.2_1.r6.<commit>`):
  built for another one (the gate still holding it, or the rest of the update bringing it), login wouldn't load it,
  and the old one, built for the Hyprland running, stays the fallback until the rest goes in
- **`.local/bin/conflict-hold`**: an update pacman refused for a conflict it won't settle by itself, held back only
  where it conflicts. `--noconfirm` answers pacman's "a and b are in conflict. Remove b? [y/N]" no, and a file another
  package owns ("exists in filesystem") fails the transaction too, so one conflicting package (CachyOS's or Arch's
  against `[agros]`'s or the AUR's) stopped the whole system update at every shutdown; the dry runs (`-p`) don't check
  conflicts. From the failed run's output (in English) it holds the packages named (`IgnorePkg`, in the pacman.conf the
  update runs with) and, as `update-gate` does, what a partial upgrade would break (pacman's dry run: one whose update
  needs a held one's new version, a library whose update would break a held one), and says each with the command a
  person runs to settle it (`sudo pacman -Syu`, which asks whether to remove the other package; `--overwrite` with the
  files, once they're known to be safe to replace). Nothing is removed or replaced unattended here. Still not worked out
  without them: said, and the whole update waits, as before (`tests/conflict-hold.sh`)
- **`.local/bin/pacman-answer`**: pacman run unattended as `--noconfirm` runs it (each question answered its default,
  on its stdin; its questions are on stderr, read as they come), but for "a and b are in conflict. Remove b? [y/N]",
  answered yes where b is in a list it's given: the shutdown's install gives it the packages in only as a dependency
  (`pacman -Qqd`), so a dependency swapped for another (jack2 for pipewire-jack) no longer holds the update back; one a
  person installed is still theirs to remove. pacman's own dependency check still refuses a removal that breaks another
  package; the install then runs again answering no, and `conflict-hold` takes it from there
  (`tests/auto-update-install.sh`)
- **`.local/bin/pacnew-merge`**: the `.pacnew` files under `/etc` settled where that's sure, by the shutdown's install
  after every run (as root): one the same as its file removed; otherwise the package's change merged into yours
  (`diff3 -m`: yours, the package's previous version, the new one), where the two don't touch the same lines, yours
  kept first in `/var/lib/auto-update/etc-before-merge/<path>.<time>`. The previous version is the one the package's
  last upgrade replaced (pacman's log, which logs each ".pacnew" warning just before its package), from pacman's cache.
  Left for a person (`agros-check`'s note): changes that overlap, a previous version no longer cached, a `.pacnew` the
  upgrade before left too (a newer one written over it: a merge from the last one would undo that version's changes),
  and the files a bad merge locks you out with (`passwd`, `group`, `shadow`, `gshadow`, `sudoers`, `fstab`,
  `crypttab`, `nsswitch.conf`, `pam.d/`, `security/`, `sudoers.d/`). The merge is written beside the file (its owner
  and mode) and renamed over it: a full disk leaves yours whole, with a "!!" line (`tests/pacnew-merge.sh`,
  `tests/pacnew-merge-atomic.sh`)
- **`.local/bin/soname-broken`**: `[agros]`'s installed packages that no longer load, to reinstall from `[agros]`: one
  of the libraries their own programs load (ELF `NEEDED`, `readelf`, as `soname-hold` reads them) is gone from the
  system (not in `/usr/lib`, not in the loader's cache, `ldconfig -p`, nor among the package's own files), and
  `[agros]` has a build of it other than the one installed (newer, or the same version built again: its Build Date).
  `[agros]`'s `libcava` 1.0.0-1, rebuilt by CI for sndio 1.11's `libsndio.so.9` under the same name (before
  `ci/build-repo.sh` relabelled such rebuilds), was never taken where the build before it was installed: sndio's update
  took `libsndio.so.7` away (`soname-hold` had nothing to hold it for: `[agros]`'s build already needed `.so.9`) and
  Caelestia didn't start. Says each one and why on stderr (one `[agros]` has no other build of yet, left as it is); none
  named when the reinstall would take anything else (pacman's dry run). After each system update, the shutdown's
  (`auto-update`, after the install or one with nothing to install, as root: `pacman -S`) and Updates'
  (`update-apps`, after its `paru -Su`, through paru's sudo) reinstall what it names; that failing never fails the
  update (said, tried again after the next one)
- **`.local/bin/update-kinds`**: the kinds of update, how each is listed (`--list`, what Settings' Updates page shows: system,
  aur, firmware, flatpak, appimage, proton, dev; each kind's check at the same time, mostly waiting on its server, the
  list in that order: 4 seconds, not 13) and run (`update-kinds <kind>...`), and the Qt installed
  (`--qt-now`): `update-apps` and the boot's `auto-update` (as each user, `--boot`) both run it, its updates never as
  root (its queries, `--qt-now` and the runtimes' below, also from root's `auto-update`), one run at a time per user
  (a lock in `~/.local/state/agros`: the boot's and Updates' worked on the same Proton folders at once), and one list
  at a time per user from its sync to its read of checkupdates' copy (another lock there: a second `checkupdates`
  while the first synced that copy failed on its lock, and Updates opened during the 6-hourly check said "Couldn't
  check for updates"). Also
  the one list of runtimes whose new version breaks what's built on them (Qt, Python's minor version) and its queries
  (`--runtime-target`, `--built-on`): what the boot's AUR builds and `update-apps` both rebuild
- **`.local/bin/agros-each-user`**: runs a command as each AgrOS user (pacman hooks, the boot's update): only
  AgrOS's own program, the user's link to it run from `/usr/lib/agros/bin` (a user's own file there held pacman's
  lock, and every update), for 10 minutes at most (`--limit`: the title bar plugin's hook, 5; it builds from AgrOS's
  own patch, never the user's, which their login build takes); `--list`
  lists them; `--as <user>` runs one as that user (or the boot's AUR builds' `agros-aur`) from root with `setpriv`
  (never `runuser`, `su` or `sudo`: their PAM opens a logind session, whose processes leave the calling service's cgroup
  and time limit, and makes the user count as logged in). Either way the command runs in a session of its own, with
  nothing on its input and its output through pipes this opens and waits for: a user's command (theirs to change) never
  reaches root's terminal nor root's own files (auto-update's log); the caller's stop (a timeout, a signal) is passed on
  to that whole session and then taken by `agros-each-user` itself (a run over the users stops, not on to the next one);
  the list of users is read whole first, nothing of it left open for a command to read; `--sessions` the session bus of
  each one logged in to a desktop (a logind session of type Wayland or X11, class user: not the greeter's, a text or SSH
  login, nor a background one; its bus the user's own, not a link; camera switch); `--notify [--user
  <name>]` says something on their desktops, now or once someone logs in (up to 12 h), from a unit of its own
  (`systemd-run`), so the caller doesn't wait, as the user in their account's group (not the bus file's): the system's
  one way (the firmware note, the boot's
  Proton notices)
- **`.local/bin/screens-on`**: the screens Hyprland has switched off (DPMS) switched back on, in each of your Hyprland
  sessions (`hl.dsp.dpms({ action = "enable" })`, as Caelestia's idle sends it); only when one is off (screens on, a
  fullscreen game: nothing sent), no reload; tried 10 times a second apart (just after waking
  Hyprland may not answer yet), each answer waited for up to 3 s: up to ~40 s per session when Hyprland doesn't answer,
  ~70 s when it answers the check but not the switch. Run after waking by `agros-system`'s sleep hook, as each user.
  No pointer moves: moving it across screens just after waking went with an MSI that didn't come back, and the lock
  screen's keyboard returns by itself ~3 s after waking
- **`.local/bin/screens-off`**: the screens switched off (`hl.dsp.dpms({ action = "disable" })`) in each of your Hyprland
  sessions just before the PC sleeps, then Hyprland's fade to black waited for (1.2 s); a Hyprland that doesn't answer
  is left as it is (2 s). Run before sleeping by `agros-system`'s sleep hook, as each user, waited on
- **`.local/share/github-release/lib.sh`**: a GitHub release's x86_64 file and its checksum, when the release has any
  (`appimage-update`, `flatpak-bundle-update`)
- **`.local/bin/app-for-window`**: the app a window belongs to when its class names none Quickshell finds (Java, Wine
  and script apps, a Flatpak's id): by the class's last part, a game's Wine prefix (one `lutris-library`'s entry names),
  the Flatpak's id, then the window's program against each app's `Exec`. So the dock, the switchers and the bar show the app's own icon
  (`.config/quickshell/common/WindowApps.qml`, the overlay's)

## Tray apps and startup

- **`.local/bin/app-launch`**: how the config starts apps (Proton VPN, Mission Center, an app opened from a
  notification): in a unit of its own under uwsm, like apps from the launcher
- **`.local/bin/tray-keeper`**: a user service (`.config/systemd/user/tray-keeper.service`); when Caelestia restarts it
  brings back tray icons apps don't re-add (Proton VPN), by their bus names (`org.kde.StatusNotifierItem-<n>`, a
  Flatpak's `<app id>.StatusNotifierItem-<n>`), and keeps Spotify hidden
- **`.local/bin/spotify-tray`, `protonvpn-open`**: start Spotify / Proton VPN in the tray; opening them from the
  launcher or dock shows them (the launcher entries in `.local/share/applications/` run these). `spotify-tray` clicks Spotify's tray menu entries ("Show Spotify", "Minimize
  to Tray") by their labels in any of Spotify's languages, read from Spotify's own translations (its `locales/*.mo`)
- **`.local/bin/artcraft-silent`**: ArtCraft Launcher at login in its tray only (`user/apps.lua`, Settings > Startup,
  off by default): it shows its window when it restarts after updating itself, so for its first two minutes any
  ArtCraft window that opens is closed, to its tray
- **`.local/share/applications/org.equicord.equibop.desktop`**: Equibop's Flatpak shown as Discord (name, description,
  icon); `agros-links` takes the old one for its package (`equibop.desktop`) away
- **`.local/share/applications/phone-link.desktop`**: scrcpy shown as Phone Link, no terminal, with
  `--turn-screen-off --disable-screensaver --stay-awake --video-bit-rate=20M`; scrcpy's own two entries hidden
- AgrOS's own actions (the system check, saving and restoring accounts, the hardware apps, the manual) are Settings'
  AgrOS and Manual pages, with no app-menu entries of their own (`agros-links` takes an older home's away); the first
  login's notifications and `agros-check`'s point there
- **`.local/bin/keyring-default`**: makes the "login" keyring (unlocked by your login password) the default, moving
  passwords over from another one
- **`.config/xdg-desktop-portal/hyprland-portals.conf`**: no "keep the screen on" portal: GTK's, the only one, needs a
  screensaver service this desktop lacks, so every request failed with log errors; games and video keep the screen on
  through Hyprland
- **`.local/bin/qmllint`**: Qt 6's qmllint first on the PATH (`/usr/bin/qmllint` is Qt 5's, which reports Quickshell
  files as broken)
- **`.config/systemd/user/service-failed@.service`**: when game-focus or tray-keeper keeps crashing (5 times in a
  minute) it's stopped instead of restarting forever, with a notification showing its last error
- **At login** (`user/desktop.lua`): `widgets-start`, `greeter-theme-sync`, `console-clear` (no old
  text under the desktop at shutdown), `cursor-hide-at-shutdown` (the pointer is on the graphics card's cursor layer,
  Hyprland's default, which follows the mouse with no lag; nothing clears that layer when the desktop closes, so this
  hides it at logind's PrepareForShutdown, holding a delay lock until Hyprland has taken that up; a shutdown called off
  after that brings it back; it also has `bluetooth-on --save` note whether Bluetooth is on, at that signal and at
  logout, as BlueZ doesn't keep it), `keyring-default`, `bluetooth-on` (Bluetooth on, as the adapter can come up off,
  unless you left it off: `~/.local/state/agros/bluetooth-off`), `vm-screen-follow` (in a VM), `timezone-auto` (when
  on), the update check timer, and `agros-check` after 30 s (`dotfiles-check`, its old name, runs it too: a home set up
  before the rename keeps its copy of `desktop.lua`, which calls that). Among its checks, the disk almost full: `/` or
  `/home` with less than 10 GB free or less than a tenth of it (either alone), each filesystem once, said with what it knows takes room (the snapshots in `/.snapshots`, Steam's games'
  size) and File Explorer's Properties (a folder's size) for the rest: an update that runs out of room halfway leaves packages half in
- **`.config/autostart/`**: Geoclue's demo agent (Caelestia starts it already) and Polychromatic's own autostart
  off (OpenRazer's service applies the
  lighting). Turning one on or off in the Settings app changes your copy here; `dotfiles-sync` commits it if it's in the
  repo already, else `dotfiles-sync add` it

## Apps

- **`.config/VSCodium/`**: VSCodium (VS Code's open-source build) settings and extension list (`extensions.txt`: every new
  account's, curated by hand, `#` lines its comments; `dotfiles-sync` never writes the owner's own over it), with
  open replacements for the Microsoft-only extensions (basedpyright for Pylance, clangd for the C/C++ tools). Its
  launcher entries (`.local/share/applications/vscodium*.desktop`) show its logo without the white circle
  (`.local/share/icons/hicolor/scalable/apps/vscodiumlogo.svg`).
  It starts on a new empty window, bringing back only the windows that had a folder (`window.restoreWindows`:
  `folders`): a Claude Code tab left in a window without one came back at every start and asked again whether to trust
  your home folder, an answer Claude Code never keeps for home. It asks once per project folder, when you start it
  there. `agros-links` adds that setting once to a `settings.json` from before (yours: never updated), where it has
  none and jq can read it (not one with comments). Its dialogs are drawn in its own window (`window.dialogStyle`:
  `custom`, added once the same way): GTK's are as wide as their longest line, and Claude Code's login link, one line
  with no spaces, made "open the external website?" wider than the screen. It also makes `~/.claude/projects` once:
  the Claude Code Usage extension reads Claude Code's sessions there, and showed a red "Usage refresh failed" error
  until a first session.
  Claude Code's plugins and conversations are in `~/.claude`, shared by both
- **`.local/bin/claude`**: Claude Code in the terminal (the CLI inside the editor's extension; without it, the next
  `claude` on PATH), for what the extension can't do, like `/plugin`. Its plugins (installed by `agros-welcome`,
  `CLAUDE_PLUGINS` in `.local/bin/agros-welcome`): [ponytail](https://github.com/DietrichGebert/ponytail) (minimal code;
  needs Node.js) and Addy Osmani's [agent-skills](https://github.com/addyosmani/agent-skills), their marketplaces pinned to
  a commit (`owner/repo#<sha>`, as `_dots=` pins Caelestia; the pin moved by hand once the new commit is read;
  agent-skills' plugin entry names its own repo with no commit, so that plugin still comes from its head). `.local/bin/claude-notify`: a notification when it finishes
  an answer (its Stop hook, added to `~/.claude/settings.json` by `agros-welcome` too)
- **`.local/share/firefox/`**: the LibreWolf settings Firefox Sync doesn't carry (`settings.js`: privacy, new tab,
  theme, toolbar layout, sidebar; add a `user_pref` line to keep another; its values refreshed from your profile by
  `dotfiles-sync`), the Lagoon theme with the Linux system theme off (a new profile gets Lagoon, and the extensions
  I don't care about cookies, SponsorBlock, BlockTube, Dark Reader and Return YouTube Dislike, installed from
  addons.mozilla.org by `agros-welcome`; its backgrounds made black over it by `amoled-apps` while AMOLED is on), and the
  new tab's background picture (`newtab-wallpaper.png`: the fox and stars over black waves). Your bookmarks
  aren't here: they travel in your LibreWolf profile on the USB stick (`agros-personal`).
  `.local/bin/firefox-bookmarks-export` writes them to a `bookmarks.html` LibreWolf can import, by hand; its `--profile`
  finds the LibreWolf profile's folder for `agros-welcome`, `agros-personal` and `dotfiles-sync` (its Flatpak's,
  `~/.var/app/io.gitlab.librewolf-community/.librewolf`, first; the package's after)
- **`.config/librewolf/librewolf/librewolf.overrides.cfg`** (copied by `flatpak-apps` into its Flatpak's profiles
  folder, where it reads it): LibreWolf keeps cookies, logins and history when it closes
  (it erases them on every quit by default), allows the Firefox account and Sync, and tells sites the desktop's dark
  mode (Firefox's fingerprinting protection, all of it but that, instead of Resist Fingerprinting, which always says
  light). Video decoded on the graphics card (VA-API), and no AV1 where the NVIDIA card decoding it can't (before
  Ampere: PCI device id below 0x2200, e.g. an RTX 2060; `AGROS_NO_AV1`, set by `uwsm/env.d/nvidia-vaapi.sh`, read with
  AutoConfig's `getenv`), so YouTube sends VP9 there. No built-in VPN (`browser.ipProtection.enabled`, its "VPN BETA" toolbar button):
  Proton VPN is the VPN; set with `pref`, not `defaultPref`, so it's off at every start in a profile that had it on too.
  No "PDFs just got easier" bar over PDFs. The default browser
- **`.config/mimeapps.list`**: default apps for file types (pictures in Photos, videos and music in Media Player, text in
  Text Editor, PDFs in LibreWolf, ArtCraft's apps for more)
- **`.local/bin/appimage-open`**: opens AppImages (`.local/share/applications/appimage-open.desktop`): installs the app
  in `~/Applications` with a launcher entry, or replaces the old version, and starts it; so an app's own Update button
  updates it, after one click. One on a drive that won't run it (a USB stick's FAT, a noexec mount) is copied there
  first. A file you open is asked about first (it runs as you; an installed app's new version opened from that app as
  "Update <Name>?": its `APPIMAGE` is inherited by all it starts, a browser's downloads too, so never taken unasked),
  and read without running it where it can be (`unsquashfs`, from `squashfs-tools` in `agros-desktop`), its launcher
  entry (1 MB at most) and icon (4 MB) sized up first (`unsquashfs -lls`: /tmp is memory); one whose launcher entry
  is another app's isn't installed
- **`.local/bin/appimage-update`**: updates those AppImages from their GitHub releases, checked against the release's
  checksums when it has them (some, but none for the file: not installed)
- **`.local/bin/flatpak-bundle-update`**: updates Flatpaks installed from a downloaded `.flatpak` file (no Flatpak repo,
  e.g. ArtCraft Launcher) from their GitHub releases (the repo each was installed from, else its metainfo's own link
  the first time, kept so a later version can't point elsewhere), checked the same way and only when the file is that
  app; `--check` lists the ones with a newer version. A new version asking for more access (its sandbox permissions,
  its metadata read by GLib as flatpak reads it; one GLib can't read counts as more)
  is held at boot, said in Updates' list with what it adds (`--check`), and Update all installs it only once you said
  yes to a question listing that (no: held, said in the list). A file can name a repo URL for its
  `-origin` remote, which `flatpak update` would follow past these checks: the file installed is made again
  (`flatpak build-bundle`) from what flatpak read of it, with no URL nor runtime repo, and every `-origin` remote's
  URL is emptied before each `flatpak update` (`--no-origin-urls`: auto-update's as root, `update-kinds`' as each
  user; one left, that installation isn't updated). A missing runtime comes from Flathub
  (both use `.local/share/github-release/lib.sh`: the release's x86_64 file and its checksum). At boot, each user's
  own are done as that user and the system-wide ones once, as root
- **`.config/legion-control/`**: Legion Control's lighting choices, and the backup of Lenovo's original keyboard
  lighting profile (its "Default" mode puts that back; the owner's laptop's, so not in `/etc/skel`)

## Updates and system

The `system/` files are the parts outside your home: `agros-system` and `agros-boot` install them (a pacman update
brings each change; nothing to run by hand).

- **Updates** (a page of Settings, Nexus: the overlay's `AgrosUpdates.qml`; the app menu's "Update apps" opens it
  through `.local/bin/updates`, `nexus openPage update`, the overlay's `settings_open_at`; it replaced the Updates app,
  a window of its own, whose launcher entry `updates.desktop` stays as a hidden one so a copy in a home from before is
  replaced by it and leaves the app menu):
  - Lists what's waiting, by app with its icon and old → new version (one too long for its column shown whole while
    its row is hovered): system and AUR apps, firmware, Flatpaks, AppImages, Proton builds, developer tools
  - A list that couldn't be made (`update-apps --list` failed, or hung for 10 minutes) says so, not "Everything is up
    to date"
  - "Report a problem" (below the list): `agros-report` makes `~/agros-report-<date>.tar.gz` (`agros-check`'s
    findings, the last 2 runs of `/var/log/auto-update.log` where the account can read it, this start's and the last
    one's `journalctl -p warning`, `caelestia-start.log`, `hyprctl version`, the installed `[agros]` packages, the GPU
    and kernel; none of the home's files), says what it holds, then the page opens the issues page
    (`.github/ISSUE_TEMPLATE/problem.md` asks for that file)
  - With AgrOS's own packages (`agros-*`) waiting, "What's new in AgrOS" under the system's rows: the changes since
    the release installed (`agros-news`: CI's `agros-news` beside the `[agros]` repo, `ci/news.sh`, the subjects of the
    last 200 commits on `main` that change something on a machine, by release; newer than `agros-system`'s
    `r<commits>`, at most 30, plain text). Taken from the repo's servers in turn, only with a good signature by
    AgrOS's key (`agros-keyring`'s, `gpgv`): the sign job signs it with the database, and `ci/mirror.sh` copies it to R2
  - An account that isn't an admin (not in `wheel`: it can't sudo) sees the list with "An administrator has to install
    these updates", and no "Update all"
  - "Update all" runs `update-apps`, showing its progress; shown only while something is waiting, and taking no click
    for a second after it appears (where "Check again" was, under the pointer: a double-click there isn't an install).
    The update runs in a systemd unit of its own (`agros-update-apps`): Settings closed, or Caelestia restarted, it
    carries on (its log: `$XDG_RUNTIME_DIR/update-apps.log`), and the page opened again follows it. Logged out of, its
    pacman carries on (below, `paru-sudo`), the rest of the run ends; the page opened after the next login says "An
    install started earlier (before a logout) is still finishing", waits for it, then lists what's left
  - Each run from there is kept past the logout too: `update-apps`, its output going to a file (not a terminal), copies
    it into `~/.local/state/agros/update-apps.log` as it goes (`tee`), the last 10 runs, each from its `===== <date> =====`
    line to `===== done <date>: exit <status> =====` (written after the run's last line, into that file alone), and the
    status in `update-apps.last-status` beside it ("<status> <date> <time>"). `agros-check` notes a last run that ended
    with problems; `agros-report` takes the last 2 runs and the status. A run in a terminal isn't kept (its output is
    on screen, and paru's progress needs the terminal)
  - Under its title, while AgrOS has paused its own updates (`agros-ring paused`, as the list's check found it): "AgrOS
    has paused its own updates until ... Arch's and CachyOS's updates still install."
  - Its log's errors in red, but not pacman's "failed retrieving file ... from <mirror>" (that mirror lacked it, the
    next one is tried); "failed to retrieve some files" and a failed run stay red
- **Files never unpacked** (`packages/agros-system/agros-noextract.conf` at `/etc/pacman.d/agros-noextract.conf`,
  included by `pacman.conf` the same way, at install and at upgrade): pacman's `NoExtract` for what no one on AgrOS
  uses: docs and help pages (fish's kept, and HPLIP's where it's installed), the Nerd font styles nothing names (JetBrains Mono's Mono, Propo
  and NL, Cascadia's Mono and Propo), Material Symbols' Outlined and Sharp, Hyprland's own wallpapers, the pointer's 11
  Bibata styles but the desktop's and login screen's (`Bibata-Modern-Ice`, ~295 MiB), Thunar's own "Set as wallpaper"
  plugin (Xfce's and GNOME's only, where you install Thunar yourself; File Explorer's sets it through Caelestia). A new install has them left out
  from its first package: agros-iso's `agros-trim.sh` puts the same list in the installed `pacman.conf` (marked `#
  agros-iso`), which agros-system's install swaps for its Include; keep the two lists the same. On a machine installed
  before, a package's go at its next update (Thunar's plugin removed at `agros-system`'s, two in its menu till then)
- **Packages AgrOS dropped** (`packages/agros-system/agros-retired` at `/usr/share/agros/retired`; qView, which gThumb
  replaced): `agros-desktop` no longer depends on them, so an update leaves them behind on a machine installed before.
  After each install, the shutdown's (`auto-update`, once the install is settled) and Updates' (`update-apps`, after its
  `paru -Su`), those of the list that `pacman -Qdttq` names (in as a dependency, nothing needing them; another that can use one,
  optionally, doesn't count: Steam's package for CachyOS's Proton) are removed with
  `pacman -Rns --noconfirm`: one you installed yourself, or that something else needs, stays. A removal that fails is
  said in the log and doesn't fail the update; it's tried again after the next install. Your settings for it in your
  home are left as they are
- **The upstream gate** (`packages/agros-system/agros-gate.conf` at `/etc/pacman.d/agros-gate.conf`, which
  `agros-system`'s install adds to `pacman.conf`'s Include lines, with the file; `.local/bin/update-gate`): Hyprland and
  its libraries (the packages AgrOS's config, title bar plugin and shell patches are written against) are held back from
  every pacman run, a manual one too, and updated by AgrOS's own updates (the boot's, Settings' Updates page) only to versions
  AgrOS's CI has checked:
  - CI's test job runs every test against the newest Hyprland from Arch (the real one loading the whole config,
    `tests/hypr-api.sh`; against Hyprland's own Lua stubs, in handlers too: every Hyprland name and event AgrOS uses,
    the settings it reads by name, and those it makes in one-line `hl.config` calls (a multi-line one only through the
    load); every hypr* library a gated package needs gated too; the plugin built; the overlay applied); when all
    pass, those versions go on the approved list, published beside the `[agros]` repo (`agros-approved`, "name
    version" without the pkgrel, earlier approvals kept). The
    versions are read before anything built is in the test job (its builds run there as root and could make a later list
    say anything) and handed on as a job output, not an artifact; the list read after the tests only takes one out (Arch
    moved on meanwhile), never adds one. Each package's version is approved on its own, not as the set it was tested in
    (decided: pacman's soname dependencies already refuse a mix whose libraries don't fit, and a mirror a little behind
    isn't held for it)
  - `update-gate <pacman.conf> <out>` gives the pacman.conf to update with: without the gate's Include when every gated
    package goes to an approved version (or only a rebuild of the same one, as for a library's new soname), else as it
    is (held together, and said: "waits for AgrOS's check"); a library whose update would break a held one held with it,
    and a package whose update needs one held (one rebuilt for a held library's new version; pacman's
    own dry run says which); and the set, approved too, whose update would break a package not held (`agros-hyprbars`
    built for the last Hyprland series): it waits for that one's rebuild, rather than the whole update failing); and any
    library whose update takes away one an installed `[agros]` package loads, with no newer build of that package in the
    same update (`.local/bin/soname-hold`: sndio 1.11 dropped `libsndio.so.7`, `libcava` built against it, and Caelestia
    didn't start), until `[agros]` has the rebuild: said, "waits for AgrOS's rebuild of <package>". The set held, a
    library whose update takes away one a gated package loads, though Hyprland needs it by name alone and it names no
    soname (glslang, lua, muparser: Arch ships the new soname beside a rebuild of Hyprland, held in the set, and
    Hyprland no longer started), held with them (`soname-hold --held`: the library looked for in its new package's own
    files, pacman's download or the mirror's, read once per build; a same-soname update, mesa's, isn't held), and what
    in the update needs it by name (it may be built for the new soname): said, "waits for hyprland's update". A
    rebuild of a gated package's same version goes through unchecked (that's how Arch's soname rebuilds of Hyprland
    come, and the library with it); held only when the set is. Held,
    it's held by the gate's Include even when `pacman.conf` lost its own (a merged `.pacnew`). Every place that works
    out what to update goes through it, on the lists it uses: the boot's download and AUR builds (one needing a held
    package, or a newer version of one, isn't built: said; one `pacman.conf` itself holds back, `IgnorePkg`, isn't built
    either, nor the others of its build, and isn't counted as waiting; one a new Qt needs rebuilt holds that Qt back,
    said as any rebuild that can't be done), the shutdown's install (deciding again, Settings' Updates page may have synced
    newer lists since, but from the approved list kept at the boot, `--offline`: nothing let through that the boot
    didn't download), Settings' Updates page's list and its update. A held update isn't listed in Settings' Updates page; the update
    log says what waits ("waits for AgrOS's check"). A version older in the repo than installed (a rollback) doesn't
    count: pacman keeps the newer one. The list is fetched from each of `[agros]`'s servers in turn (Pages, then the
    mirror) and kept for when none can be reached; never fetched, nothing new. It's taken only with a good signature by
    AgrOS's key beside it (`agros-approved.sig`, CI's sign job signs it; checked with `gpgv` against
    `agros-keyring`'s key file alone, `/usr/share/pacman/keyrings/agros.gpg`): with none, or a bad one (a mirror or a
    network in between that changed it), that server's is as if it couldn't be reached, said ("no good signature by
    AgrOS's key"), and the next one is tried: none good, the kept list, nothing new let through. agros-iso's build and
    installer check it the same way. A set that has waited 14 days for AgrOS's check (`AGROS_GATE_DAYS`; since when
    each waits, `agros-approved.waiting` beside the list) is let through unchecked, said in the log: CI no longer
    approving (broken, or not run) held Hyprland, and every update that needs it, for good. And with nothing waiting,
    the gated packages with no update of their own are passed to `soname-hold` as held: a library whose new soname came
    before their rebuild waits for it, rather than the soname guard's hook refusing every update until it comes
  - A new Qt, or a new Python series (`update-kinds`' runtimes), waits for the boot and the shutdown when the update is
    Settings' (`update-gate --runtimes-later`, its list's too): Qt's whole release (every `qt6-*` in the update, and by
    the dry run what needs it) held, and every package in the update that depends on a held one (Arch's name them with
    no version, so the dry run let a module built for the new Python, or a library for the new Qt, through), said
    ("installs at shutdown"); the boot's download builds what's built on it (the
    shell's Quickshell and Caelestia) in the background and the shutdown installs them together. Installed from
    Settings, the running shell ran its old Quickshell on the new Qt until a rebuild minutes of compiling later (Nexus
    froze), and was never restarted
  - Checks that stop passing are said on the machine too: the boot's update keeps the day they last passed on Arch
    (`agros-arch-ok`, beside the repo; `/var/lib/agros/agros-arch-ok`, from the first of `[agros]`'s servers that
    answers, taken only with a good signature by AgrOS's key, as the list is), and `agros-check` says after login,
    once it was over 10 days old when fetched: "AgrOS's checks haven't passed for N days: Hyprland updates wait until
    they do" (a broken check, or CI no longer running). No network at login: a copy the boot hasn't refreshed yet is
    counted to when it was fetched, not to today
  - The ISO build (agros-iso's `check_gate`) stops when its Hyprland isn't approved, keeping the published ISO; the
    ISO keeps a copy of that approved set, and a new install gets it rather than the newest unchecked one (agros-iso's
    `agros-gate-install`, an installer step)
  - A manual pacman or paru run, which the gate holds Hyprland back from but not its libraries, is refused before it
    installs anything when it would take away a library file an installed gated package loads, that package not
    updated in the same run (`packages/agros-system/00-agros-soname-guard.hook`, PreTransaction, AbortOnFail;
    `.local/bin/soname-guard`): said, with Settings' Updates page to update from (it holds the library) or to wait.
    Run only when a library file goes from a package (pacman's Path trigger) or a gated package updates; its package
    trigger is `agros-gate.conf`'s list, kept the same (`tests/soname-guard.sh`)
  - The Include comes and goes with the file (`agros-system`'s install adds it, and each upgrade where it's missing: a
    machine from before the gate, a merged `pacman.conf.pacnew`; its removal takes it out): pacman can't read a config
    including a missing file, and the ISO's `pacman.conf` for the installed system is in place before anything is
    installed
  - The boot's update puts it back too, and `[agros]` itself (last, as agros-iso has it) where either is gone (a
    `pacman.conf.pacnew` merged whole: a manual `pacman -Syu` then took Hyprland unchecked, and AgrOS's packages
    turned foreign), before anything else, as root: by `agros-system`'s own install code (pacman's copy of its
    install script: `pacman_includes`, `agros_repo restore`; the install and upgrade never add a missing `[agros]`, a
    chroot's or CI's `pacman.conf`). Said in the log, and once by `agros-check` after login
    (`/var/lib/auto-update/pacman-conf-repaired`, until the next boot)
- **`.local/bin/update-apps`**: updates everything (system and AUR apps with `paru` through the upstream gate, then each
  kind `update-kinds` runs: firmware with fwupd, Flatpaks, AppImages, Proton builds, developer tools), like at
  boot. `--list` is what Settings' Updates page shows (`update-kinds --list`); every 6 hours (`update-check.timer`) it checks,
  and when updates are waiting a notification's "Update now" opens Settings' Updates page and starts; while an update
  waits for a restart to take effect (`restart-needed`: the running kernel's modules gone from `/usr/lib/modules`, or a
  newer build of the same kernel, its `pkgbase`, beside them; NVIDIA's loaded module, `/sys/module/nvidia/version`,
  another version than `nvidia-utils`), each check says so too, a low-urgency notification to every account, until
  the PC restarts; `update-apps` says it last, and Settings' Updates page in its header ("Restart to finish installing
  (new kernel)") with "Restart" its main button, looked at when the page opens and after each update. "Update now"
  is an admin's (in `wheel`: an account that can't sudo isn't offered it, nor `agros-welcome`'s system part, and `update-apps` itself refuses it;
  the boot's update covers it). Not on a snapshot booted from the menu, nor the live USB (said; the check offers
  nothing there). Not on a battery nearly empty (`battery-low`, the boot update's check too: below 15%,
  discharging). AgrOS's own update code first: once its `paru -Sy` has synced the lists, a newer `agros-scripts` or
  `agros-system` there (`update-first`, above) is installed alone (`paru -S --needed`), and the run starts again with
  the new `update-apps`, its password kept, so the new code (its gate, its holds) decides the rest; once only
  (`AGROS_SELF_UPDATED`). That install failing, or needing more than itself: said, and the update goes on with the code
  it has. The keyrings first, on their own, when a newer one waits (as the boot's: a package signed with a key
  the keyring lacks failed the whole update). Power off, sleep and the lid held off while it installs
  (`systemd-inhibit --what=sleep:shutdown:handle-lid-switch`: logind suspends on the lid whatever sleep lock is held,
  `LidSwitchIgnoreInhibited=yes`; where polkit refuses the lid's lock, power off and sleep alone). Run in a
  terminal, it shows each AUR package's build-script changes for review first, and ends on "Done." or, a step having
  failed, "Finished, with problems" (as Settings' Updates page says it); Settings' Updates page's "Update all" builds
  them without that review (it lists which ones first, in its log), leaving out those the boot's builds hold for review
  (`aur-maintainer-changed`'s bases, a signed repository's package now foreign: paru's `--ignore`, said with "run
  update-apps in a terminal"; built unreviewed there, the next boot took the new maintainers as reviewed), and sudo asks
  for the password in a dialog (`.local/bin/askpass`, zenity, as `SUDO_ASKPASS`), once for the whole run: each `paru`
  is a process of its own and sudo, with no terminal, remembers the password per calling process, so `update-apps`
  asks for it and checks it first (again when wrong, three tries; `.local/bin/sudo-password`: by pam_unix's
  helper, `unix_chkpwd`, as the lock screen checks it, then sudo's time stamp made with it: `sudo -S` alone counted two
  failures toward pam_faillock's lock for each wrong one, so two typos locked the account for 10 minutes), keeps it for that run only in a file of yours in
  `$XDG_RUNTIME_DIR` (RAM), which `askpass` gives each sudo (`AGROS_ASKPASS_FILE`), and removes it when the run ends.
  Its pacman runs outside your session, as PackageKit's daemon's does: paru's sudo is `.local/bin/paru-sudo` (`paru
  --sudo`), which runs each root pacman as `sudo systemd-run --unit=agros-pacman --pipe --same-dir` (a system service;
  its output still the log or the terminal, its exit pacman's; power off, sleep and the lid held off in it,
  `systemd-inhibit`, as `update-apps`' own lock goes with your session) and anything else (`sudo -v`) as sudo itself.
  Logging out ends every process of yours, `update-apps`, `paru` and `sudo` too: a pacman under them was cut off
  halfway, packages half in and its lock left behind. Now the install in progress finishes; what's left of the run
  (the next package, an AUR build, the Flatpaks) ends with the session, no lock or package half in. No sudo rule of
  its own: a wheel account's sudo with its password, as before. A run, and `update-check`'s "Update now", wait while
  one carried past a logout is still installing (`systemctl is-active agros-pacman`)
  A conflict pacman won't settle by itself (a package conflict, a file conflict) holds back only what conflicts
  (`conflict-hold`, above; with what needs it), the rest updated: said in its log ("Waits: a conflicts with b (needs a
  person: ...)"), a problem for Settings, and when that still can't be worked out, nothing of it installed, said. Run in
  a terminal, pacman's questions are yours (no `--noconfirm` on its `-Su`: a conflict's "Remove b?" answered by you,
  a file conflict's error shown as pacman's). After its `paru -Syu` it rebuilds
  what's built on a runtime it changed (the boot's list, below), and on a Qt changed since they were last built, once
  the runtime is in: `[agros]`'s own at the version installed with AgrOS's Quickshell fix (through `auto-update-aur
  --fetch`, as the boot's), the AUR's others at their newest; not one that same `paru -Syu` updated (its repo's rebuild
  for it, as the boot's builds skip it). VSCodium's own updater (which only opens the website) is
  off
- **The boot update** (`agros-system`: `packages/agros-system/auto-update`, for every account): updates everything at
  every boot. Then: Flatpaks (system-wide and yours), AppImages, Proton builds and developer tools (`update-kinds
  --boot`, as each user), and the firmware check, at most once in 20 hours (42 s and a 2.3 GB memory peak at every
  boot): their mark (`/var/lib/auto-update/apps-done`) is made only once all of them went through, so one that failed or
  a run cut off is done again at the next boot; Settings' Updates page runs them whenever asked. Downloaded then and installed at
  shutdown, after a Snapper snapshot (installed under the running session, a new NVIDIA driver or kernel broke games and
  USB devices until a reboot): the system, kernel and CachyOS gaming packages, the AUR apps, and firmware. The keyrings
  (Arch's, CachyOS's, AgrOS's) are downloaded alone first and installed first: a key expired on the machine doesn't stop
  the rest's download for good. A sync or a download that fails is tried once more with each mirror list's next mirror
  first (`.local/bin/pacman-rotated`: pacman doesn't go on to the next mirror for a file whose signature fails, and the
  same first one failed every boot; the update check and Updates' own sync try once more with it too, so a mirror
  serving a list its signature isn't for doesn't read as "Couldn't check for updates"). Still failing for a repo whose list a sync before left (its server down: `[agros]`'s Pages and R2
  both): the others' updates go on, Arch's and CachyOS's security fixes among them, that repo's from its list from
  before, said (a repo whose list's signature fails on each server too: `error: <repo>: signature from ... is
  invalid`); an error that names no repo's list, or one naming every repo (no network), stops the download, as before.
  - Not on a snapshot booted from the menu (the root an overlay in RAM): nothing downloaded or installed, said in the
    log
  - **AgrOS's own update code first** (`update-first`): at shutdown, once the boot's lists are in pacman's place and
    before the upstream gate, a newer `agros-scripts` or `agros-system` on them (from a finished download only) is
    installed alone (`pacman -S --needed`, as root, pacman's own lock), pacman's lists are put back as they were
    (`restore`), and `auto-update --install` starts again with the new code (`exec`, the same arguments, its time
    counted on: `SECONDS`), which takes the lists up again and decides and installs the rest; once only
    (`AGROS_SELF_UPDATED`), and the firmware the first run tried isn't flashed again. That install failing, or needing
    more than itself (pacman's dry run: a newer library would be a partial upgrade): said, and the install goes on with
    the code it has, as before. At boot too, once the download's lists are synced (`--dbpath`) and before its gate and
    download, so the new code decides what's downloaded and built for: installed from those lists, under pacman's own
    lock as well (these lists' lock is their own, and the install writes what's installed: `db.lck` made as pacman
    makes it, only where there's none, and removed after; there already, pacman or Updates running, it's left for the
    shutdown's, said), then the boot's run starts again with it. pacman's own installed list is bind-mounted in those
    lists' place for that install, not the link they have otherwise: pacman 7.1, writing through the link, made a folder
    of its own there, its new entries in it and pacman's own half made (an entry with no files, the old version's still
    listed), every pacman after it failing. A folder found there is mended at the start: its complete entries put in
    pacman's own in place of the half made ones, then the link back. The safety snapshot is taken before that install,
    at boot or at shutdown (`pre_update`, its number kept in `/var/lib/auto-update/pre-update` until the shutdown's
    install uses it), so a rollback takes AgrOS's own code back too; the shutdown with nothing else to install still
  arms the boots' watch with it. A snapshot Updates armed (its install's boots not seen yet) is the one the shutdown's
  install watches with too, not a new one with that install in it; snapper set up and its snapshot failing: said ("!!
  No snapshot to come back to"). The splash says "don't turn off the computer" with each percentage
  - **AUR apps** (`packages/agros-system/auto-update-aur`, after the download; an app whose AUR maintainer
    or co-maintainers changed since its last build (a co-maintainer can push its build files too), or one its repo
    dropped (signed, now foreign), isn't built: left for `update-apps` in a terminal, where paru shows its build files
    for review (Settings' Updates page leaves it out), and said by `agros-check`): those with a newer AUR version (not in
    a repo: `paru -Qua`'s), and, when the download brings a new version of a runtime that breaks what's built on it,
    those built on it (from the AUR or `[agros]`, not a `-bin`, not rebuilt by their repo in the same download). The
    runtimes are one list, `update-kinds`' (`runtimes`, which `update-apps` uses too): Qt (`qt6-base`,
    `qt6-declarative`: any new version; what needs them, Quickshell, Caelestia, qtengine, qt6-m3shapes..., uses Qt's
    private parts and won't start on another Qt) and Python (a new minor version, 3.13 to 3.14: the packages with files
    in the old `/usr/lib/python3.13`, which the new one doesn't look in). Qt also when Quickshell's own check
    (`quickshell --private-check-compat`, `update-kinds --qt-mismatch`) says it wasn't built for the Qt installed and
    the download brings none (`[agros]`'s build, made on CI's Qt, on a machine whose Qt differs: Arch's own on a CPU
    without x86-64-v3, or one a day apart): the Qt there taken as new, those built on it rebuilt for it, and a rebuild
    that fails holds nothing back (the shell runs on that Qt already); `agros-check` says it too. Built in their
    dependency order (their `.SRCINFO`'s `depends`/`makedepends` on each other's packages or `provides`: quickshell-git before caelestia-shell),
    else by name. One of `[agros]`'s rebuilt for a runtime is rebuilt at the version installed (CI's, tested), not the
    AUR's newest: a git package's source pinned to the commit in its version, another's AUR files at the commit with
    that version; one not found isn't built, and the runtime waits, as on a failed build. Their
    build scripts are unreviewed (your choice), so they're built as an account of their own, `agros-aur` (a system
    account from `agros-system`'s `sysusers.d`: no login shell, no password, owning nothing but the run's build
    folder), never as root and never as a person (`agros-each-user --as`: `setpriv`, no PAM, so no logind session: the
    builds stay in `auto-update.service`'s cgroup, under its 4 h; its part refuses root), at the lowest priority
    (`nice -n 19`, `ionice -c 3`). Not as the main user, as it was: any process of theirs, needing no password, could
    rewrite a package's build files, sources or the staged system between its fetch and its build, or enter the
    sandbox's user namespace (the same uid), and so get a build of its own installed as root at shutdown. Another
    uid's processes are out of their reach (no ptrace, no signals, no `setns` into its namespaces), and so is its build
    folder (0700, its own, in root's 0755 `/var/lib/auto-update`); the main user takes no part in the builds. Every step
    that touches what the AUR sent runs in a `bwrap` sandbox: git's clone, the keys and sources' download and check
    (`makepkg --verifysource`), reading its `.SRCINFO`, the build, unpacking what it built, reading the packages back.
    The sandbox has its own namespaces (`--unshare-all`), no new privileges (so `sudo` can't work in it), `/usr`, `/etc`
    and `/opt` read-only and nothing else of the system (but pacman's list of what's installed, for the package's
    `.BUILDINFO`): no `/home` (yours neither), `/root`, `/run` (the system bus, the sessions'), `/mnt`, `/media`,
    `/srv`, nor the rest of `/var`; its own empty `/tmp`, `/var/tmp` and home, gone after each step. The network only
    while fetching and building (Go, Rust and Node apps fetch their own dependencies in `prepare()` or `build()`; the
    sources fetched and their signatures checked before, `makepkg --holdver`), and never the host's: a network
    namespace of the sandbox's own, outbound internet through pasta (`passt`, run as `agros-aur`: `pasta --config-net`
    makes the namespace, bwrap starts in it and maps the account back from pasta's root). 127.0.0.1 and ::1 are its own
    loopback and abstract sockets are per network namespace, so the host's local services (CUPS,
    an editor's) are out of its reach; pasta forwards no port either way (`-t`/`-u`/`-T`/`-U none`: its default binds
    the host's listening ports in the namespace) and maps neither the gateway's address to the host's loopback
    (`--no-map-gw`, `--map-guest-addr none`). The host's main address is the sandbox's own (pasta copies it), but its
    others were reachable through pasta, from the host itself, which LAN machines can't do: a second card, `docker0`,
    VMware's `vmnet1`/`vmnet8` and the VMs on them, `virbr0`, a VPN's tunnel, and whatever listens on them or on every
    address. So before bwrap starts, as the namespace's root (pasta's user namespace: nothing in the sandbox can undo
    it), every address the host has and every network its main routing table routes to (`ip -j addr`, `ip -j route`,
    read at each run) gets a `prohibit` route there (`--jail`; iproute2 alone, nftables isn't in a base install): a
    connection to one fails at once. Kept: the default route, and the LAN pasta gave the namespace (its route there
    already), so the gateway and the LAN's machines are reachable as from any machine on it. Not covered: link-local
    addresses (`fe80::`, `169.254/16`: not routed through pasta), and routes in tables other than the main one (a
    VPN's policy routing). One that can't be closed off stops the step (nothing runs open). DNS goes to an address of
    each family of its own (its own `resolv.conf`: `169.254.0.53` and `fd53:a6e4:2c3a::53`) that pasta sends to the
    host's resolver of that family, so an IPv6-only `resolv.conf` resolves too. pasta needs `/dev/net/tun`, and the
    build's `/usr` overlay the `overlay` module: `auto-update` loads both first thing, while the running kernel's
    modules are still there (an update that replaced the kernel took them away, and every fetch failed; an Updates run
    replacing it during the boot's run left the builds without `overlay`). Each base is fetched, checked and built
    on its own, its sources in a folder of its own (two bases' same-named files don't collide). Writable: only that
    run's build folder (`/var/lib/auto-update/aur-build`, `agros-aur`'s alone, made anew each run and removed after: no
    git config, cache or anything else a build wrote reaches the next run, nor a step outside the sandbox). Root opens
    nothing in it: each step's output goes to root's own `/var/lib/auto-update/aur/log/`; right after each build, the
    packages it made are read through the sandbox into root's own folder (on a file descriptor of their own, not its
    output, which `agros-each-user` cleans of control characters: a package read through it came out unreadable, every
    rebuild for a new Qt left out and that Qt held; a regular file only: a FIFO a build left there
    would block the read; each read under a `timeout`), and only those the plan names are kept (their `.PKGINFO`'s name
    and version as their file names them, at least the version planned, the AUR's or the installed one a runtime rebuild
    is pinned to: a `sudo` or `linux` a build left beside them isn't); a dependency a `.SRCINFO` names must look like
    one (`name`, `name>=1.2`) and reaches root's pacman after `--`. Nothing a build wrote reaches a notification as it
    is: the reasons `agros-check` shows are fixed sentences, with a name stripped to `[A-Za-z0-9@._+<>=-]` (and
    `agros-check` keeps only plain characters of anything `auto-update` wrote down, pacman's error included, which
    can carry an install script's words: Caelestia's notifications render Markdown, links and images); a build's own
    output reaches root's log through `cat -v` (no terminal escapes). What's left: an AUR package's own install script
    runs as root when it's installed at shutdown: that's what installing from the AUR is (paru's the same), the build
    scripts unreviewed being your choice; and the builds of one boot share the account and the folder, so one AUR app's
    build can tamper with another's built after it (or with the staged system it sees), all of them trusted the same.
    The sandbox sees the system as the download leaves it: every package the shutdown's transaction installs (`pacman
    -Sup`'s: upgrades, new dependencies, replacements), and what the builds need that isn't installed (downloaded from
    the repos, never installed), unpacked and laid over `/usr` (overlayfs), so they're built against the new runtime
    before it's installed. That download writes pacman's cache, as the boot's main one does: from the
    run's start to the end of its main download, and again around this one, the boot marks it
    (`/var/lib/auto-update/downloading`), and Updates' `update-apps` waits while it's there (not through the Flatpaks or
    the builds) before its `paru`, so both never write the cache at once. That was picked over the alternatives: a
    devtools clean chroot needs root to make and a full base system downloaded; installing Qt at shutdown and rebuilding
    at the next boot leaves a desktop that can't start if that build fails. Collected (read as `agros-aur`, through the
    sandbox) into a local repo, `agros-aur`, and installed at shutdown in the same `pacman -Su` as the repo's
    (`agros-aur/<name>` targets, a reinstall for a runtime rebuild of the same version), each one that built. Each base
    is on its own: one that failed keeps the version it has (as `paru -Syu` leaves it), named by `agros-check` (until
    it's at the version the boot meant to build, Updates having built it; not beside the held update for the same
    failure), and the rest goes in. Only a new runtime waits for what's built on it: one of its rebuilds failed (or came
    out older than what's installed, which pacman would leave), and the whole update waits (a part of it would be a
    partial upgrade, and the shells or the Python apps wouldn't start), built again at the next boot, or by Updates (its
    `update-apps` rebuilds the same ones after its `paru -Syu`). An AUR app pacman refuses at the install (a missing
    dependency; a conflict it names is held back alone, below: it refuses the whole transaction, and every shutdown failed the same way, the
    system never updated) is left out of a second try (`--ignore`; pacman installs nothing of a transaction it refuses),
    unless a new runtime in it needs it (then it fails as one, the lists put back); what's left out is written down
    (`/var/lib/auto-update/aur-install-failed`) and named by `agros-check` until it's installed. A conflict pacman
    won't settle by itself (its "Remove b?" answered no where b isn't in only as a dependency, `pacman-answer`; a file
    another package owns), the repos' too, holds back only what conflicts (`conflict-hold`: with what needs it or its update would break, no partial upgrade),
    the rest tried again (up to 3 times: pacman names one package conflict a run); nothing removed or replaced. What
    waits, why and the command a person runs to settle it is said in the log ("waits: ...") and written down
    (`/var/lib/auto-update/conflicts`) for `agros-check` until it's installed. Still not worked out (or a new runtime
    or its rebuild among what it held): the whole update waits, said, as a failure
    A Qt the shells were rebuilt for is written down (`/var/lib/auto-update/qt-built`), so Updates doesn't rebuild
    them again. Updates' own rebuild skips one whose installed version is `[agros]`'s current rebuild (CI's, for this
    Qt) without counting it as left out: counted, the Qt was never written down, and `agros-check` said at every login
    that Quickshell wasn't built for it
  - **Firmware** (fwupd): its metadata refreshed (LVFS, signed) and checked at boot, at most once in 20 hours with the apps' part (nothing said when offline or
    none). Any waiting is said on each user's desktop ("Firmware update ready... installed when you shut down or
    restart", once someone's logged in to a desktop: `agros-each-user --notify-wait`) and installed at the next shutdown
    only then, before the packages (a flash cut off could leave a device unusable; a package install cut off is taken
    up again at the next shutdown, with the snapshot to go back to), by `fwupdtool update --assume-yes` (fwupd's daemon
    can't be started at shutdown). Never under a time limit of its own (one sent it SIGTERM mid-flash; only fwupd's
    queries have one): the install's unit has 60 min, firmware starts only with 55 of them left, and the packages start
    only with their 30 left, else wait for the next shutdown (counted, as below); a flash still writing at the unit's 60
    min has hung. The install's unit is ordered after udisks2 and the system bus (fwupd finds the EFI partition through
    udisks2, which stopped first before: a UEFI update was "installed" with nothing staged). fwupd's own checks stand
    (on battery below its level, or without AC power, it skips the device); its exit says nothing of a skipped device
    (nor, in 2.1, of a failed flash), so a device still offering the same update after it (`fwupdtool get-updates`)
    wasn't updated: tried at the next shutdown, said by `agros-check` with fwupd's reason (Updates checks the same
    after its `fwupdmgr update`); that note goes once nothing's waiting. One fwupd refuses because the EFI partition is
    too small for it (beside Windows, often Windows' own 100 MB, nearly full; fwupd checks before it writes anything)
    isn't tried at every shutdown nor said at every login: said once on the desktop ("Firmware update can't be
    installed... the boot partition (EFI) is too small for it"), and tried again only for a newer one
    (`/var/lib/auto-update/firmware-noroom`; Updates' list and Update all, `update-kinds`, leave it out too); only
    when it's the one firmware update waiting: beside others, which
    device has no room isn't known, so it fails as any other (kept, tried again, its reason said) until it's alone. A
    UEFI or BIOS update is staged and applied at the next boot. Passim (fwupd's optional LAN cache: a listener sharing
    its metadata over mDNS and HTTPS, which fwupd starts over D-Bus) is masked once by `agros-system` (fwupd works
    without it, only logging that it's not there; removing `agros-system` unmasks it)
  - **Proton builds** (yours, as you) where Steam and Lutris look for them: Steam's `compatibilitytools.d` and Lutris's
    Wine runners (`$XDG_DATA_HOME/lutris/runners/wine`, or `lutris.conf`'s `runner_dir` when named in full: a relative
    one is skipped, as what's removed must be inside it). For each family there
    (GE-Proton from GloriousEggroll's GitHub releases, dwproton from Dawn Winery's at dawn.wine; and GE-Proton in
    Steam's always, once Steam has run, installed if missing: `game-hdr` puts Steam's default on it), its newest release
    out 3 days or more (its `published_at`; drafts and pre-releases never, nor one its maker took back, "do not use"
    in its title as GE-Proton11-18's, each noted in `~/.local/state/agros/proton-withdrawn-<repository>` for `game-hdr`;
    `AGROS_PROTON_WAIT` days: it becomes every
    game's default the day it's installed, so upstream gets time to pull or fix a broken one, as Caelestia's dots wait),
    none when a newer one is there already (one you put in), beside the old ones (which release a folder is: its
    `version` file, else its name), checked against the release's
    `.sha512sum` (none, or not matching: not installed), unpacked in a hidden folder there and moved in whole, marked
    as this one's (`.agros-installed` in it). An old one is removed only when this installed it, or it's a GE-Proton in Steam's
    folder (umu fetches each release there for a Lutris game on `ge-proton` or Faugus's latest, with no mark: 1.6 GB
    each, never removed before; another family's you or Lutris put there is never removed), it's not the newest, no game or default is on it, and it isn't running. In use:
    Steam's `config.vdf` `CompatToolMapping` (each game's and the default); Lutris's `wine:` `version:` in a game's
    config (`games/*.yml`) or the Wine runner's default (`runners/wine.yml`), in `~/.config/lutris` when that's there,
    else its data folder (Lutris's own rule); Faugus's games' `runner` (its Flatpak's `games.json`, or the
    package's). Lutris's own `dw-proton-x86_64` is lutris.net's "dw-proton" runner (a
    fixed name, no version in it): Lutris installs it once and never updates it, so the newest dwproton goes beside it
    and your games stay on it until you pick the new one. Lutris newer than 0.5.22 (its development version) also lists
    Steam's `compatibilitytools.d` and names a GE build without its folder's `-x86_64`: a folder is in use when any game
    of Steam's or Lutris's names it, either way. Running: its real path (Steam's is under the `~/.steam/root` link) in a
    process's command line, as text. A download cut off is removed on the way out, or (a power cut) at a run 6 h later.
    Steam lists its tools at its start: while your Steam runs, a notification says to restart it (never restarted for
    you). A new one in Lutris: a notification says to restart Lutris and pick it in a game's Configure, Runner options,
    Wine version (and, per family, which games' old one is kept). From the boot's run these are handed to root, which
    says them once you're logged in (`agros-each-user --notify`); from Updates, at once. The boot's run and Updates'
    never at once: the second waits (`update-kinds`' lock; the folder moved in with `mv -T`, never into one already
    there)
  - **Developer tools**, yours, only those there: npm's global packages only where its prefix is in your home (`/usr`'s
    are pacman's), `uv tool upgrade --all`, `rustup update`, cargo's programs with `cargo install-update` (without
    cargo-update, a one-line note), `pipx upgrade-all`
  Log: `/var/log/auto-update.log` (its last 20 runs kept; readable by admins, `wheel`, only: it holds every account's
  updates);
  `agros-check` says an install at shutdown that failed or was held back (until one goes through), AUR builds, AUR
  apps the install left out, packages it held back for a conflict (with the command that settles it; each said while
  it's older than the version that waited, not once it's removed), or a firmware
  update that failed, and 3 shutdowns in a row with nothing installed, with the
  last one's reason (the boot's download didn't finish: only a finished one is installed; something else using pacman
  still held its lock; a soft reboot, which keeps the kernel running; its unit stopped outside a shutdown, by hand or
  for rescue or emergency mode; with pacman's error when the download failed; on
  battery, nearly empty: below 15%, discharging; pacman's lists couldn't be kept aside, a full disk). Each says to run
  Updates (and where to read the log) to an admin alone; another account, its Updates without "Update all" and the log
  closed to it, is told to ask an administrator to run Updates. One that failed for a conflict isn't sent to Updates,
  which can't settle it either: "settle the conflict in a terminal (Updates can't): sudo pacman -Syu asks what to do"
  (another account: to ask an administrator to). An install cut off
  has pacman's lists put back, and its lock removed, at the next boot or install (lists that can't be put back, a full
  disk: nothing installed, the kept copies and the unfinished mark left for the next try, never thrown away); a lock another pacman left (an
  Updates run cut off by a power cut), with nothing running that takes it and nothing having it open, is taken out at
  the next boot too, not left for the session's installs to fail on. The boot's run (download, Flatpaks,
  AUR builds and all, everything it started: nothing it runs as a user leaves its unit) stops after 4 h; a Flatpak from
  a file isn't reinstalled with less than 35 min of that left (cut off between its removal and install, the app would be
  gone). Settings' Updates page waits only for its downloads. The install has 60 min (shutdown's own limit is made 75 min for
  it); `paccache.timer` keeps pacman's cache from growing for good, and snapper's number cleanup the snapshots: the
  installer's root config keeps a fixed 50 (15 important; snapper's own template 10), and snapper heeds `FREE_LIMIT`
  (20% of the disk free) only where those limits are ranges (snapper(8), "CLEANUP ALGORITHMS"), so every update's
  snapshot, holding old kernels and drivers, could fill the disk. `agros-system`'s install code (`snapper_limits`, at
  install, at upgrade, and at the boot's update: a new install's snapper config comes after its package step) makes
  them `2-50` and `2-15` once (`/var/lib/agros/snapper-ranges`), only where they're still the installer's values: up to
  as many, down to 2 while the disk is short of space (`SPACE_LIMIT` needs btrfs quota, which isn't on). A value of
  yours, or one set after, stays; removal puts back the ones it changed. Beside Windows (its boot manager,
  `EFI/Microsoft/Boot/bootmgfw.efi`, on the EFI partition AgrOS shares; or on another drive, in the boot menu:
  `/var/lib/agros/windows-entry`, `boot-menu`'s note of os-prober's entry, at the next `agros-system` update after it), the same code (`windows_clock`) keeps the
  hardware clock in local time, as Windows does (`/etc/adjtime`'s `LOCAL`; on a running system the clock written from
  the system's time with `hwclock --systohc`; in the installer its own hwclock step writes it, after the package step),
  once (`/var/lib/agros/rtc-local`): in UTC each system moved the other's clock by the time zone
- **`agros-boot`**: hidden boot menu (GRUB only): straight into the system, Esc in the first second shows
  the menu (Windows and snapshots listed; its entries named AgrOS, `GRUB_DISTRIBUTOR=AgrOS`, and the snapshots' submenu
  "AgrOS snapshots", grub-btrfs's `GRUB_BTRFS_SUBMENUNAME`, on a CachyOS that AgrOS was added to too). Windows in the
  menu (os-prober's entry, `--class windows`): its title noted in `/var/lib/agros/windows-entry` (readable by all; the
  menu is root's), and the power menu shows **Restart into Windows** under Restart (`windows_restart` in the overlay):
  `agros-windows-reboot.service` (polkit's `50-agros-windows-reboot.rules` lets a local, active user start it) runs
  `windows-reboot`, which sets the next boot only, then the button restarts. The firmware's Windows Boot Manager as
  `BootNext` (`efibootmgr -n`), not `grub-reboot`: GRUB can't write its environment on Btrfs, so a one-time choice was
  never cleared and every boot after went to Windows; `grub-reboot` only without one and off Btrfs (BIOS), else refused
  and said. No motherboard wait before the boot loader (`efibootmgr -t 0`; F11 still
  opens its boot menu). An update that changes `boot-menu` applies its settings again, over any of yours (one that
  doesn't change it leaves them): `boot-menu` notes each run in `/var/lib/agros/boot-menu.sum` (its checksum; empty when
  it failed, so the next update runs it again). With the boot loader not set up yet (the installer's package step: no
  `/boot/grub/grub.cfg`) it changes nothing; the installer's own step runs it once GRUB is set up, so
  `grub.agros-orig` is CachyOS's settings, not the grub package's own file. Removing it puts back the settings it
  changed from the copies kept before AgrOS (`grub.agros-orig`: timeout, menu, default entry,
  theme, the entries' name, `quiet`; grub-btrfs's `config.agros-orig`: the submenu's name), takes out the `video=` options it set (in the form it writes, `video=<screen>:<W>x<H>@<Hz>`; your
  others stay), the quiet boot's options below that weren't there before AgrOS, the splash and the motherboard's wait
  (where it noted the one before)
- **`agros-boot`** also: an update that leaves the PC unable to start the desktop undone by itself. The shutdown's
  install (`auto-update`, after a good install) runs `boot-trial arm` with the snapshot taken before it (none: an older
  update's watch cleared), and so does Settings' Updates page's install when it brings a kernel, a boot image's tools,
  a driver, the CPU's microcode or systemd (`update-apps`' `boot_critical`: `auto-update --pre-update`, through `sudo`
  as its paru's, takes the snapshot before its `pacman -Su` (`pre_update`: one the boot took is kept), and
  `auto-update --watch-boots` arms with it once its changes include one; neither while the last update's boots aren't
  confirmed): GRUB's environment file on the EFI partition (`/EFI/agros/trial.env`: GRUB can't write one
  on Btrfs) gets a count of 2, the filesystem, the root's and the snapshot's subvolumes, the kernel, its boot images
  (the CPU's microcode first) and this boot's options (`panic=10` added where they lack it). That snapshot is kept out
  of snapper's cleanup while it's the one armed (`snapper modify -c ''`, no cleanup algorithm, and the userdata
  `agros-trial=yes`: the number cleanup, which deletes down to 2 while the disk is short of space, takes only snapshots
  with one), and handed back to it (`-c number`) by the next boot's or shutdown's `auto-update` once `boot-trial
  snapshot` no longer names it: confirmed, rolled back and cleared, the watch cleared, or a newer update armed. The mark
  is the snapshot's own metadata, in `/.snapshots`, which a rollback doesn't take back. While the count runs or
  the desktop isn't confirmed (`boot-trial pending`), the shutdown's install waits, and so does the boot's install of
  AgrOS's own update code: a snapshot of a failing system would take the place of the one to come back to. A failed
  install is watched too (pacman may have got part of it in). It isn't armed where GRUB's menu doesn't count (no
  `01_agros-trial` in it), where the login screen isn't AgrOS's (greetd's `caelestia-greeter`: a text login would
  never pass), nor where the snapshot can't boot by itself (a separate `/boot`, a boot image missing, or none with
  `boot-rollback` in it: `lsinitcpio`). GRUB's `/etc/grub.d/01_agros-trial` makes the menu's first entry, while it
  runs, one of its own for the updated system, which takes one off as it boots (2, 1; `agros.trial` on the kernel's
  line): Windows, a snapshot picked from the menu, the firmware's settings or the PC switched off at the menu aren't
  counted. At 0 the first entry boots the snapshot's own kernel and boot images with `agros.rollback=<the snapshot's
  path>`. A kernel that crashes restarts the PC after 10 s (`panic=10`, beside the quiet boot's options in
  `boot-video-mode`), so that counts too; a boot that hangs needs the reset button once (CachyOS turns the hardware
  watchdog off). `agros-boot-trial.service` (`boot-trial watch`, after the EFI partition's mount) then, on a counted
  boot, waits for the login screen (the greeter's Quickshell, or a desktop already open; 4 min: else it restarts the
  PC) and stops the count
  ("greeter"), then watches the desktop once someone logs in: Caelestia's shell running for 40 s clears it all. The
  desktop failing is counted apart, the first time tried once more, the second setting the count to 0: a session
  without its shell 3 min in is told (Hyprland's own notification) and never restarted under its apps, the next
  restart doing it; 3 sessions ending within 20 s (a desktop crashing at login; Hyprland's own children, which carry
  its name a moment, not counted) restart the PC. A failure GRUB's file can't take clears it instead. `boot-rollback`,
  in the boot image (the `agros-snapshot-overlay` hook, `agros-boot-rollback.service`, before the root's mounted): a
  writable copy of the snapshot, the root's own subvolumes (`/.snapshots`, `/var/lib/machines`...: the empty folders
  btrfs leaves for them in the copy, inode 2) moved into it, swapped with the root in one step (`mv -T --exchange`;
  two renames where it can't), the old root kept as `<root>.agros-broken-<time>` (deleted 30 days on by `boot-rollback
  prune`, which the boot's update runs: each holds the failed update's whole system), every step undone if a later one
  fails, and then the PC restarted into the updated system whole (the snapshot's older kernel has no modules there).
  It writes `/var/lib/auto-update/rolled-back` (its time UTC: the boot image has no time zone), by which `agros-check`
  says so (for a week) and `auto-update` holds the system's updates (3 days, 7 after a second in a row; the download
  the restored system has ready isn't installed). The next update that boots fine takes the note away. agros-boot's
  upgrade turns the watch on and makes GRUB's menu again once (by `boot-menu`) where it lacks the count
  (`tests/boot-trial.sh`, `tests/boot-rollback.sh`)
- **`agros-boot`** also: a snapshot booted from the menu is made writable in RAM (`agros-snapshot-overlay`, a
  systemd boot image's hook, added by `/etc/mkinitcpio.conf.d/91-agros-snapshot-overlay.conf` on a Btrfs root;
  CachyOS's installer rewrites `HOOKS` without grub-btrfs's, which only busybox images run): read-only, the desktop
  couldn't log in on it. Nothing's added twice. Only the root is
  overlaid: `/home` and the other subvolumes are the real ones. Making a snapshot the system for good is Btrfs
  Assistant's restore (CachyOS's installer puts it in on Btrfs), as the manual says
- **`agros-boot`** also: Logitech's HID++ driver (`hid_logitech_hidpp`) kept out of the boot image only
  (`agros-initrd-modules`, a mkinitcpio hook adding a modprobe blacklist to the image, by
  `/etc/mkinitcpio.conf.d/92-agros-initrd-modules.conf`): probing a wireless headset held the boot ~6.5 s before the
  switch to the system, which loads the driver as usual
- **`agros-boot`** also: no text at boot or shutdown, only the splash. `boot-menu` adds the kernel options missing from
  the normal entries' line (`GRUB_CMDLINE_LINUX_DEFAULT`), through `boot-video-mode --quiet-boot`, the one place that
  edits that line. The file is a shell script: a `KEY=` line sets the options, each `KEY+=` after it adds to
  them, so the line is the set in effect (the last `=` and the `+=` after it): the missing ones go on its last line, one
  on any of them counts as there, and removal takes AgrOS's out of those lines only (the screens' `video=` out of every
  one). The options: `quiet` (kernel messages but critical ones off), `splash` (Plymouth's splash, not its text mode),
  `loglevel=3`, `rd.udev.log_level=3` (udev's start-up line in the boot image, before Plymouth is up) and
  `systemd.show_status=false` (systemd's status lines, failures too: they're in the journal, `journalctl -b -p err`; Esc
  on the splash still shows the text). One you set yourself under the same name (`loglevel=7`) stays. No
  `vt.global_cursor_default=0`: a text console and the emergency shell would have no cursor. Plymouth's hook is put in
  the boot image where the install left it out (`/etc/mkinitcpio.conf.d/90-agros-plymouth.conf`: before an `encrypt`
  hook, else last, an older `HOOKS="..."` string split into words first; in the images from the next time they're made),
  so the splash is up from the start. The shutdown's own steps already say nothing on screen: the update install
  (`auto-update --install`) writes to the journal, its progress on the splash (`plymouth display-message`: "Updates
  are underway (N%)", pacman's packages, of those its dry run counts, the first 85, its hooks the rest, 100 once
  done), and the
  shutdown splash is Plymouth's own (`plymouth-poweroff`/`-reboot`)
- **`.local/bin/agros-secureboot`** (an administrator's, opt-in; `tests/agros-secureboot.sh`): Secure Boot on, for a PC
  that also runs Windows games whose anti-cheat wants it, as CachyOS's guide (Secure Boot setup, GRUB) does it. It
  checks everything first and refuses, with nothing changed, where something's off: not an administrator (`sudo` asked
  for an administrator's account), legacy BIOS or 32-bit UEFI, no GRUB (`boot-loader`), a snapshot booted from the
  menu, GRUB's program on the EFI partition not one (`EFI/<name>/grubx64.efi`), Secure Boot already on with keys it
  didn't make, Setup Mode off (read from the firmware's `SetupMode` variable; how to enter it is said: the firmware's
  settings, `systemctl reboot --firmware-setup`, Custom mode and its keys cleared, ASUS/MSI/Gigabyte notes). sbctl is
  installed only after a yes (`pacman -S --needed sbctl`; no dependency of a package), and nothing changes before a
  second yes, which warns about BitLocker's recovery key (Windows asks once when the keys change) and snapshots from
  before (their kernels unsigned). Then: GRUB installed again in its own folder, `--modules="tpm"
  --disable-shim-lock` (no shim); sbctl's keys made (`create-keys`, unless `status --json` says they're there); GRUB
  and every `/boot/vmlinuz-*` signed with `sign -s` (kept in sbctl's list: its pacman hook, `sign-all` after each
  transaction, and its mkinitcpio post hook, for a new kernel, keep them signed at updates), not CachyOS's `-eac`
  kernel (CachyOS signs it; signing it again breaks Easy Anti-Cheat); the firmware's fallback `EFI/BOOT/BOOTX64.EFI`
  replaced by the new GRUB and signed only where it was the same file as the old GRUB (kept as `.agros-orig`), any
  other left alone; fwupd's EFI program signed beside it (`-o ...signed`). The keys go in last, always with
  Microsoft's (`enroll-keys -m`: without them Windows and the graphics card's own firmware wouldn't start): a step
  that fails stops before it, so Secure Boot is still off and AgrOS starts as before. `/var/lib/agros/secureboot`
  notes it was done; run again with Secure Boot on, it only signs anything unsigned. Undo, said at every stop: Secure
  Boot off in the firmware (its "restore factory keys" puts the firmware's own back). `--status`: Secure Boot,
  Setup Mode, the note, sbctl, kernel lockdown, and as root sbctl's own status and `verify`. The boots after an update
  (`boot-trial`, `01_agros-trial`), a rollback (the snapshot's own `/boot`) and snapshots from the menu (grub-btrfs,
  the snapshot's `/boot` too) boot the same files sbctl signs in place, so a snapshot taken after it holds signed
  kernels; one from before doesn't, and boots only with Secure Boot off. A kernel locked down (`lockdown=`, or a
  kernel that locks itself down under Secure Boot) can't hibernate: `--status` shows the lockdown, and
  `agros-hibernate` refuses there
- **`.local/bin/agros-hibernate`** (an administrator's, opt-in; Settings' switch under Lock and power menu > Idle and
  sleep, shown only with a battery: `only_if`; `tests/agros-hibernate.sh`): hibernation on a laptop, which CachyOS's
  zram-only swap can't do (the sleep's `suspend-then-hibernate` and a critical battery's hibernate fell back to
  suspend, and a laptop asleep in a bag ran flat). `enable`: a Btrfs subvolume `@swap` at the filesystem's top (beside
  `@`, not in it: Snapper's root snapshots never include it, Btrfs can't snapshot a subvolume holding an active swap
  file, and `boot-rollback` swaps `@` alone), marked AgrOS's (`.agros-hibernate`), mounted at `/swap` by its own fstab
  line; a swap file the size of the memory (`btrfs filesystem mkswapfile`), in fstab and in use with a priority below
  zram's (10, or one under zram's where that's lower: zram stays the swap used first, and systemd's hibernation skips
  zram); `resume=UUID=<root fs> resume_offset=<btrfs inspect-internal map-swapfile -r>` in
  `/etc/default/grub.d/90-agros-hibernate.cfg` (CachyOS's `grub-mkconfig` reads that folder after `/etc/default/grub`:
  added to `GRUB_CMDLINE_LINUX`, so `boot-video-mode`'s line stays its own) and GRUB's menu made again; a systemd boot
  image (CachyOS's) resumes by itself, a busybox one gets the `resume` hook before `filesystems` from
  `/etc/mkinitcpio.conf.d/92-agros-hibernate.conf` (the images made again only then). Refused, nothing changed: not
  an administrator, no battery (a mouse's, `scope` Device, doesn't count), not Btrfs, a snapshot booted, no GRUB, a
  kernel locked down or without `disk` in `/sys/power/state`, a swap of the PC's own (a partition: it already
  hibernates), a `@swap` with files not AgrOS's, less free space than the file and 5 GiB. A step that fails undoes
  the ones before. `disable` takes it all out (the swap file out of use first: if `swapoff` can't, nothing else is
  touched), `status` says what's set (exit 0: on). A rollback to a system from before it leaves `@swap` (outside the
  root) but not its fstab lines or drop-in: hibernation off, `enable` reuses the subvolume and `disable` deletes it.
  Snapshots booted from the menu get no `resume=` (grub-btrfs reads `/etc/default/grub` alone), but systemd's
  `HibernateLocation` EFI variable still resumes an image there into the system it came from. `boot-trial`'s counted
  entries carry this boot's options, `resume=` too
- **`agros-boot`** also: the shutdown and restart splash upright on a rotated screen. Plymouth turns a screen only by
  the panel orientation the kernel gives it, and NVIDIA's driver gives none, so it drew a portrait screen's splash on
  its side. `monitors.lua` notes each screen's size and turn (`~/.local/state/agros/screens`); at shutdown
  `agros-shutdown-splash.service` (`shutdown-splash`) makes the theme `agros-shutdown` in `/run/plymouth/themes`, a
  Plymouth script drawing AgrOS's leaves and the title on each screen turned as the desktop turns it, and a
  `plymouthd.conf` with it that Plymouth's shutdown units read instead of `/etc`'s (their drop-in). Only while AgrOS's
  splash is the one set; the boot splash is unchanged. It shows the update install's messages ("Updates are underway
  (N%)") just below the leaves, turned too, as the boot splash does: without them it said only "Shutting Down..." while
  updates went in. The script looks for the screens at every step: one that comes up after Plymouth starts (amdgpu's
  HDMI link, back a second or two after its mode is set) is set up then, and so is one that's no longer where it was
  put (Plymouth takes every screen away and adds them all again when one changes, each back at the picture's origin),
  not left showing the first screen's picture unturned
- **`agros-boot`** also: no "no video" between the login screen and the desktop. `system/boot-video-mode` at every boot
  gives the kernel console each connected screen's best mode as a `video=` boot option, and only
  rebuilds the boot entries when the screens changed (a rebuild that fails, `/boot` full: the options put back, tried
  again at the next boot)
- **`agros-nvidia`**: loads the NVIDIA driver from the start of the boot (in the initramfs, which CachyOS's
  `chwd` leaves it out of): about 2 s sooner, with the boot splash on it. Installed by the installer when there's an
  NVIDIA card (PCI vendor 10de, a display controller: agros-iso's greetd step), and by `agros-welcome --system` for a
  card added later
- **The boot images** after `agros-boot`, `agros-splash` or `agros-nvidia` is installed, updated or removed: made again
  once, after the transaction, by mkinitcpio's own pacman hook, which
  watches `usr/lib/initcpio/*`: `agros-boot` ships a file there (`plymouth-title-font`), `agros-nvidia` and
  `agros-splash` one only for this (their early-load list in `/etc/mkinitcpio.conf.d`, their frames in
  `/usr/share/plymouth/themes/agros`, which the hook doesn't watch). Not from their install scripts: with a
  kernel updated in the same transaction, its old modules were gone, so they failed (said so for nothing) and the images
  were made twice. `splash-theme` run by hand or by its own hook still makes them (`mkinitcpio -P`,
  the command it names when they fail)
- **`agros-greeter`** and **`agros-system`**: unlock the passwords keyring with your login password (no keyring prompts
  from Proton VPN, Equibop...)
- **`agros-system`**: Bluetooth back on after sleep if it was on (`system/bluetooth-resume`, a systemd sleep hook:
  waking resets the adapter, which comes back off); at login `bluetooth-on` turns it on unless you left it off
- **`agros-system`** also: UFW letting in LocalSend's and Steam's local traffic, once (`ufw_lan` in its install code;
  the boot's update tries it too, as ufw can't always run in the installer's chroot). The installer turns UFW on with
  everything coming in refused, so LocalSend (Nearby Sharing) found no one and Steam's Remote Play and game transfers
  between your PCs failed. Allowed only from the private networks (10.0.0.0/8, 172.16.0.0/12, 192.168.0.0/16): 53317
  TCP and UDP (LocalSend), 27031-27036 UDP and 27036-27037, 27040 TCP (Steam, as ufw-extras' profile), each commented
  "(AgrOS)" in `ufw status`. Its note (`/var/lib/agros/ufw-lan-allowed`) keeps a rule you delete deleted; removing
  `agros-system` takes them out
- **`agros-system`** also: the network back after waking (`system/network-resume`, a systemd sleep hook).
  NetworkManager sleeps with the system and wakes on logind's "resumed" signal; a logind killed by its watchdog as the
  clock jumped on waking (a VMware guest) never sent it, and the network stayed off. 20 s after waking, by a timer of
  its own (`systemd-run --on-active`), NetworkManager still asleep is woken (`Sleep false`), said in the journal.
- **`agros-system`** also: the screens on after waking, with no key press (`system/screens-resume`, a systemd sleep
  hook). Caelestia's idle switches the screens off (`dpms off`, 10 min) before its idle sleep (30 min), and on again
  only at the next input (its `returnAction`), so the PC woke to black screens. After waking the hook runs
  `agros-each-user screens-on` in a unit of its own (`systemd-run --no-block`): not waited on, as sleep hooks run before
  systemd thaws the user sessions it froze (without NVIDIA's `SYSTEMD_SLEEP_FREEZE_USER_SESSIONS=0`, a VM's case), when
  Hyprland can't answer. Caelestia's idle still counts you idle until you touch something, so it doesn't switch them
  off again until then. Before sleeping, the hook runs `agros-each-user --limit 8 screens-off` and waits for it: on
  NVIDIA the restore of a rotated screen as the PC wakes fails (`crtc ... failed restore`, the driver's EINVAL: NVIDIA
  open-gpu-kernel-modules #1417, aquamarine #387 and #433), so that screen came back only on Hyprland's next modeset,
  after the others. Switched off before sleeping, nothing is restored, and `screens-on` lights them together
- **Screens asleep together** (`desktop.lua`): a DisplayPort screen switched off disconnects (the MSI, seconds after
  `dpms off`), and Hyprland switches on any screen that connects, whatever the others are, so one lit up alone while
  the rest slept; one that connects while every other screen sleeps is switched off with them (a key or the mouse
  wakes them all). A screen gone, the pointer is moved to where it is: Hyprland hands the lock screen's keyboard to the
  screen under the pointer only as the pointer moves, so with the one that had it gone, typing went nowhere till a
  click (`tests/screens-sleep.sh`)
- **`agros-system`** also, systemd drop-ins for others' services: the daily file index (`plocate-updatedb`) leaves
  Flatpak's store, the snapshots and USB drives out (`system/plocate/agros-prune.conf`: 49 s of CPU and 3.3 GB of memory
  a day, ~11 minutes after boot, while a game may run); pacman's package cache keeps the installed version and the one
  before it, and no package no longer installed (`system/paccache/agros-keep.conf`: `paccache -rk2`, `-ruk0`)
- **`agros-system`** also: AgrOS's name in `/etc/os-release` and `/etc/lsb-release` (`agros-branding`, a pacman hook
  run after CachyOS's own, `zz-agros-os-release.hook`; `ID_LIKE` keeps cachyos and arch; which release, from
  `agros-system`'s version (`r<commits>.<commit>`, its own each release): `VERSION_ID=r<commits>` and `BUILD_ID` the
  whole, in place of CachyOS's `rolling`, written again at each of its updates; its removal puts the old name back),
  and, in a VMware VM, `/etc/vmware-tools/tools.conf` with `resolutionKMS` on, so VMware's tools pass a
  resized window on and `vm-screen-follow` (at login) has Hyprland take the new size
- **pacman hooks** (`agros-system`, for every account through `agros-each-user`): first, `agros-links` after every
  `agros-hyprland-settings` or `agros-scripts` update (new settings and programs in a running session straight away,
  not at its next login: `00-agros-links.hook`, before the others, which then check the updated config); the
  Caelestia overlay re-applied after every `caelestia-shell` update; the title bar plugin built for a new Hyprland (or
  a library its plugins hang on) straight away; the Hyprland config checked against a new Hyprland (`hypr-config-check`, its errors said by
  `agros-check`); the overlay, the title bar plugin and the config check also after an `agros-scripts` update
  (their scripts are in it; the check is `Hyprland --verify-config`, well under a second per user). `agros-boot` adds
  one that hides GRUB's loading messages again after each GRUB update; `agros-splash` one that remakes the splash after
  an update of it or of Plymouth (`85-agros-splash.hook`, before mkinitcpio's own, which then puts it in the boot
  images)
- **The splash** (`agros-splash`, set by `agros-boot`'s install): AgrOS's logo and name, its three leaves drawn from
  the centre out and gone again in a 2 s loop, the installer's own animation (`LoadingLogo.qml` in agros-iso).
  Plymouth's `two-step` plays a throbber's frames in a fixed 2 s, so `frames/make.sh` dumps 60 frames of that QML (Qt Quick, in
  software, offscreen) with its still hold cut from 1.7 s to about 1 s, the moving part as fast; each frame one colour
  with its alpha in a palette, ~5 KB. CI builds AgrOS's packages without their dependencies installed, so the frames
  are committed, not made at build. `splash-theme` writes `agros.plymouth` beside them (CachyOS's boot animation's
  settings: black, no closing animation, the update/upgrade progress bar and text, the message below the animation;
  "Shutting Down..." and "Restarting..." in the system language) and copies Plymouth's own password dialog pictures in
  (copies: the boot image's copy of a theme keeps a link without its file; its keyboard map picture must match that
  Plymouth). The CachyOS animation an older AgrOS set (`cachyos-bootanimation-fast`) is moved to it at the update, its
  folder removed; CachyOS's splash packages are no longer dependencies (left installed where they are). Not on an AMD
  GPU without simpledrm (`chwd --check amd`, as CachyOS's installer asks; without `chwd`, an AMD card in
  `/sys/class/drm`): an animated splash hung on amdgpu, so CachyOS's installer set a plain splash there, and AgrOS uses
  Plymouth's own `bgrt` (CachyOS's plain `cachyos` without its name); with `UseSimpledrm=1`, as installs have now, the
  animation there too

## Laptop hardware

- **`.local/share/camera-switch/`**: makes the physical camera switch turn the webcam off/on (Legion webcam;
  `agros-camera-switch`, its service and udev rule, installed by `agros-welcome --system` on the Legion)
- **`.local/bin/camera-test`**: low-latency webcam preview

## Lua API (`dots`)

Functions other programs call through `hyprctl eval 'dots.<name>(...)'`, kept in one table (created in
`hypr-user.lua`) instead of loose globals:

| Function | Where it's defined | Called by |
|---|---|---|
| `focus_window(address, switcher)` | `user/windows.lua` | dock, switcher (which minimises a fullscreen window it leaves), game-focus |
| `task_manager()` | `user/keys.lua` | bar menu |
| `focus_app(entry, name, launch)` | `user/windows.lua` | notification clicks (overlay) |
| `minimise_window()`, `maximise_window()`, `refit_maximised()` | `user/windows.lua` | title bar buttons; a screen change |
| `refit_placed_soon()` | `user/windows.lua` | the overlay's `bar_space_refit` (Caelestia's bar's space changed); its own events |
| `refit_window(win)` | `user/windows.lua` | `refit_maximised` (each window), a minimised window's restore |
| `window_fades(on)` | `user/windows.lua` | `focus_window` (off while Alt+Tab leaves a fullscreen game, on again a moment later) |
| `switcher_open(open)` | `user/keys.lua` | the switcher, as it opens and closes (Super+drag off while it's open; back a moment after Super or Alt is let go, its pick, if it never says it closed: it died) |
| `toggle_window_mode()` | `user/windows.lua` | bar menu, the Settings app (window mode) |
| `window_drag_start(address, kind)`, `window_drag_step(address, kind)`, `window_drag_end(address, kind)`, `titlebar_drag_start(address, phase)` | `user/windows.lua` | the hyprbars patch (each drag's start, each step, its end) |
| `titlebar_height(win)` | `user/titlebars.lua` | `user/windows.lua` |
| `bar_window(address)` | `user/titlebars.lua` | the title bar's buttons and double click (their own window; none once it's gone) |
| `close_window(w)` | `user/titlebars.lua` | the title bar's close button (a Wine program still there a moment later, with no new window of its own, ended) |
| `snap_to(address, zone, screen)` | `user/windows.lua` | the switcher's Snap Assist: the window picked for a snapped window's empty half (a minimised one back first) |
| `is_game(win)` | `user/apps.lua` | `user/windows.lua`, `user/titlebars.lua` |
| `started_for_game(pid)` | `user/apps.lua` | `user/apps.lua` (store launchers a game started open minimised) |
| `without_warps(fn)` | `user/windows.lua` | `user/workspaces.lua` (Super+N, `clean_workspace`) |
| `setting(key)` | `hypr-user.lua` | everything the Settings app changes |
| `hl.plugin.hyprbars.min_size(address)` (the other way round: the plugin's, for Lua) | the hyprbars patch | `user/windows.lua` (a snapped neighbour's smallest size) |
| `hl.plugin.hyprbars.animate(address, "out"\|"gone"\|"in")` (the plugin's, for Lua) | the hyprbars patch | `user/windows.lua` (a window minimised or brought back animated as one closing or opening) |
| `settings(prefix)` | `hypr-user.lua` | the settings whose key starts with it, by key (`user/monitors.lua`: the Display page's) |
| `bind(name, action, opts)` | `hypr-user.lua` | my shortcuts (keys from the Settings app) |
| `peek_screen(screen, address...)`, `peek_end()` | `user/windows.lua` | window peek (overlay `WindowPeek.qml`): only those windows on that screen, the others faded out; all back |
| `goto_workspace(n)` | `user/workspaces.lua` | switcher, the bar's workspaces and workspace previews (overlay), game-focus |
| `clean_workspace(n)`, `merge_target(n, has)` | `user/workspaces.lua` | the Super+Tab switcher's ×: workspace n's windows to `merge_target`'s (the nearest other with windows, the previous on a tie; tests/workspace-merge.sh) |
| `screens_changed()` | `user/workspaces.lua` | itself, after the reload a screen change makes (windows back to a returning screen) |
| `screens_recheck()` | `user/workspaces.lua` | itself, once a reload that a screen change found running is done (one more if the screens still differ from the ones loaded) |
| `monitor(rule)` | `user/monitors.lua` | host files |
| `lid(closed, output)` | `user/monitors.lua` | itself (at load, and the lid switch: at once, no reload); `output` only to try it on a screen that isn't a laptop panel |
| `hdr_gamma(again, closing)` | `user/monitors.lua` | itself (window and workspace events), hdr-pattern (`again`: its calibration shader off, the desktop's gamma shader back) |
| `spotify_silent_set(on)`, `spotify_hide(address)`, `spotify_show()` | `user/apps.lua` | spotify-tray, tray-keeper, caelestia-restart |
| `minimise_launcher(address)`, `open_retry(address)` | `user/apps.lua`, `user/windows.lua` | themselves, a moment after a window opens (a sleep in its own process: a config reload would drop a timer) |
| `close_wine_tray(address)`, `splash_release(pid)` | `user/apps.lua` | themselves, the same way: Wine's stray tray window closed half a second after it opens, a game's windows held behind its splash shown after 30 s at most |

## Keeping it in sync

`dotfiles-sync` (below) pushes to the repo you cloned (`~/Projects/agros`, which is **public**): to keep your own copy,
fork this repo first and clone your fork. Your bookmarks and the new tab's picture are never exported into it; they're
personal and travel in your LibreWolf profile on the USB stick.

After changing settings, run `dotfiles-sync` (`-n` to see what changed first; `add <file>` to keep a new file). It
copies your current settings into the repo (`$DOTFILES_DIR`, default `~/Projects/agros`; Legion Control into
`$LEGION_CONTROL_DIR`), commits and pushes. Only what it copied, or what matches your copy at home,
is committed: a file you're editing in the repo itself (newer than yours, said as skipped) and any other change there
are left out, set aside for the pull and put back after (one that clashes with what was pulled stays in `git stash`, and
the sync says it failed).

After pulling changes made elsewhere, copy the ones you want into your home first, or the next `dotfiles-sync` skips
the files the repo has newer (and says so) until you do. A file with AgrOS's newer version beside it (`.agros-new`: an
update brought a change yours lacks) is skipped too, said, until you merge it and delete the `.agros-new`. Changes to `packages/`, `system/` or the login screen reach
the system as package updates: push them, CI publishes the new packages, and the next update installs them (raise
the `pkgver` of a package that has a fixed one: see [How it's packaged](#how-its-packaged)).

## Tests

`ci/lint.sh` is shellcheck over every shell script, with the tests' pipefail lint (`no-pipefail-grep-q`, below, where
there's a Python), the same as CI's first job. Run it before pushing, or let git do it:
`git config core.hooksPath .githooks` once in a clone, and `.githooks/pre-push` runs it at every push (when shellcheck
is installed) and stops a push it fails. It also checks `auto-update` at every level, as its test does. CI's shellcheck
is a fixed release, its sum checked (`ci.yml`'s `SC_VERSION` and `SC_SHA256`, lint's and the test job's), never Arch's
newest: Arch's 0.12 failed lint on unchanged code on 2026-12-07 and nothing went out for two days. Raise it on purpose,
in a change that fixes what the new release finds (`tests/ci-workflows.sh`).

`tests/run.sh` runs them all (`tests/run.sh lutris-overlay` just one), each in a throwaway home, so nothing of yours is
touched. Several run at once (one per CPU; `AGROS_TEST_JOBS=1`, one at a time), and one that fails among them runs again
alone: only a failure there counts (one that passed only alone is said, as flaky; one that fails has its line, the first
of its why, and its last 40 lines of output on stderr, CI's log). Each test has 10 minutes, and ends when its script
does: what it left running (a stand-in's `sleep 30`) is killed then, not waited for; at the end the slowest ones' times
are said on stderr (`AGROS_SLOWEST`, 10): the suite takes as long as its slowest test at least. A pass ends on the
test's own `ok <test>` line, so one that stops early with exit 0 fails. Run it after changing a script, and after
Caelestia, Lutris or Hyprland updates: they check that the Caelestia and Lutris changes and the hyprbars patch still
fit, besides the boot update (its AUR builds, firmware, Proton and developer tools too), the account restore, the
bookmarks export, dotfiles-sync not undoing pulled changes, the settings file Lua reads, the login screen's theme,
lutris-covers' cover checks and the boot video mode, and that every program the configs run (login starts, keys,
Caelestia's too, the app menu's actions, the user services, the Quickshell apps) is installed (`config-programs`,
which also holds agros-desktop to Caelestia's own list of what its dots need, its `manifest.toml`), and that each file
of Caelestia's installed shell AgrOS names by its path (its wallpaper) is still there (`caelestia-paths`: a Caelestia
release that moved one is held back, not put out with a first login that has no wallpaper), and that no two shortcuts
share keys, and every one the manual lists is bound (`dots-settings-keys`). One is a lint
(`no-pipefail-grep-q`): every shell script that sets `pipefail` must not pipe into `grep -q` (it stops reading at its
first match, the writer dies of SIGPIPE, and the pipeline reads as "not found": a running Proton was removed under a
game), nor into `head`/`grep -m` where the pipeline's status decides something; read the output whole (`grep -q x
<<<"$(cmd)"`), or mark a line `# pipefail-ok: <why>`.

CI runs them on every push (not one changing only the manual, a README or the docs' images), pull request and night,
with what the checks against Caelestia, Hyprland, Qt and the kernel need (its dots at the pinned commit), so none is
skipped there: a skip there, whole or in part (`skipped` in `tests/lib.sh`; `tests/run.sh` for a whole one), fails CI,
as its pass approves that Hyprland. The checks against upstream's next release (Caelestia's, Lutris's and Hyprland's
main branches, hyprland-plugins' main, CachyOS's newest installer recipe and code past AgrOS's pins: a change there
that breaks one of AgrOS's shows first) are the exception: one that doesn't fit, or couldn't be fetched, is said on
the test's last line (`ahead` in `tests/lib.sh`: "ok caelestia-overlay (AHEAD: ...)"), never a failure. Neither the
published `[agros]` nor an older Arch undoes a change on main, so it read as AgrOS's own code and nothing went out;
the release, once it comes, is checked as installed like any
other (Caelestia's: the build its main gives, what doesn't fit left out, still linted, as a machine would get it once
it's out).

### Keeping itself up

On `main` CI builds the repo first, then tests what it built, then puts out what passed, so an upstream change that
breaks something holds back that one piece, never the rest (`.github/workflows/ci.yml`). What it puts out goes to the
testing ring; everyone else gets it a day later, or when the owner promotes it ("Two rings", in "How it's packaged"):

- **AgrOS's own packages apart from the AUR's.** The `agros` job builds `packages/*` alone (no AUR code there, no
  privileges), beside the `repo` job (which waits only for the `aur` job's short look at the AUR, below), and hands the
  jobs that take the repo the packages (put beside the `repo` job's, the database made again with them) and, as a job
  output, their checksums; the release signs an `agros-*` package only when it's that job's, byte for byte
  (`ci/own-check.sh`, by file name and by `.PKGINFO`): an AUR build script, which runs as root in `repo`, can't slip one
  in to be signed with AgrOS's key. The other packages are checked too: each name one CI meant to build
  (`aur/packages.txt`, quickshell-git, cachyos-calamares-next, or already in the published, signature-checked `agros.db`: a
  new AUR dependency is refused until it's listed there), one file per name, no `replaces`, and nothing in pacman's own
  settings or keyrings
- **No package read as code.** pacman's `repo-add` reads each package's `.PKGINFO` line by line with bash's `declare`:
  a line whose key is `x[$(command)]` runs that command, and `pkgname=x` (no spaces), which pacman itself ignores, is
  read too, the last one winning, so a package passing as one name could be listed under another. An AUR build
  script, root in `repo`, can write any `.PKGINFO`. So before anything in the release reads a package, `own-check.sh`
  refuses every one, AgrOS's own too, whose `.PKGINFO` isn't as makepkg writes it (`ci/pkginfo.sh`): only makepkg's
  `<field> = <value>` lines and comments, one `pkgname` and one `pkgver` in pacman's characters, a single `.PKGINFO`,
  the file named after them. The database is then made by `ci/repo-db.sh` (after the hold, which brings back published
  packages: each checked again), and read back as pacman reads it: one entry a package, its folder, name, version and
  file what that package's `.PKGINFO` says, else nothing goes out
- **Signed apart from the build.** The `repo` job runs AUR build scripts (as its builder user, with passwordless sudo),
  `test` runs what was built and the tests, `install` their install scripts, and `release` runs `repo-add` on the
  packages, so none has a secret: the
  repo goes between them unsigned (`ci/build-repo.sh` refuses to start with a secret key at hand), with only AgrOS's
  public key (`ci/agros.asc`), which the published files it keeps are checked against and `agros-keyring` is made from.
  The `release` job puts the release together (the hold, the database, the approved list, the day Arch last passed) and
  hands it on as an artifact (one tar, as the repo job hands its build on: upload-artifact refuses a `:` in a file's
  name, which a package with an epoch has; unpacked as plain files and folders alone, `ci/artifact.sh`); the `sign` job,
  a job of its own and so a fresh container (anything a package had started or changed in the release's container isn't
  there: steps of one job share it, and no step can be sure to clear it), signs it in one step, the only one with
  `AGROS_GPG_KEY` (`ci/sign-repo.sh`), with nothing before it but the checkout and that artifact, which it first checks
  file for file against the release job's sums (a job output, which no other job can change, where `test` and `repo`,
  root with what was built and AUR build scripts, could swap an artifact of the run: `ci/sums.sh`), and gpg alone
  reading the files: each new package (one kept as published keeps its signature; one with any other `.sig` stops it),
  the database as the release made it (`agros.db`, `agros.files` and their `.tar.gz` names), `agros-approved`,
  `agros-arch-ok`, `agros-aur-maintainers` (below) and `agros-news` (Settings' Updates page's "What's new",
  `ci/news.sh`); each signature checked against `ci/agros.asc`, then gpg's agent
  stopped and the key removed before anything else runs (Arch's and CachyOS's install scripts, the install check with
  signatures required, the upload to Pages). `tests/ci-signing.sh` checks the workflow keeps it so. The install check
  also resolves `agros-desktop` with CachyOS's v3 and znver4 repos above `[cachyos]`, as the installer sets them on such
  CPUs (`ci/cpu-repos.sh`, no such CPU needed): not resolving there (their lag behind Arch's), or a library at another
  soname than below them, is a warning, and the release goes out. Each is also kept in a record across runs,
  `agros-cpu-repos` beside the repo (written after the signing, unsigned: only the weekly status reads it), with the day
  it was first seen: their lag is routine and gone in a day or two, so the status says one only once it has lasted 3
  days. So too the tests that failed among the others and passed alone (`tests/run.sh`'s `AGROS_FLAKY`, a flake):
  `agros-flaky`, "<day> <test>" lines, the last 14 days', and the status says one seen on 2 days of its week. Beside
  `agros-arch-ok`, `agros-pass-time` (signed too) says when the tests last passed to the second: agros-iso builds an
  ISO only within 26 hours of it, whenever GitHub starts the nightly run. The status also asks GitHub when agros-iso's
  token (`AGROS_ISO_TOKEN`) expires, and says it from 30 days before, or that GitHub refuses it. Changing the signing
  key: add the new one to `ci/agros.asc` (and agros-iso's `agros.asc`) and raise
  `agros-keyring`'s `pkgver`, let machines update, then replace the secret; signing with a key `ci/agros.asc` lacks
  fails the release, before anything goes out.
- **A package that doesn't build** (an AUR change, AgrOS's Quickshell patch or Calamares changes no longer fitting,
  Calamares built without a module its settings name, a download that failed; Quickshell's and Caelestia's AUR build
  files are fetched three times a minute apart, and still failing the issue says so, not that the patch no longer fits):
  the published one is kept, its signature checked, with the packages of the repo it needs (`ci/published.sh`); the
  rest goes out. None published yet: the build fails. The AUR packages and CachyOS's installer are built without
  compiler warnings (theirs, not AgrOS's); AgrOS's own packages keep them.
- **An AUR package whose maintainers changed** (an orphan adopted, a co-maintainer added: either can push its build
  files, which CI builds unreviewed and AgrOS's key signs for every machine): held by CI itself, no one asked
  (`ci/aur-maintainers.sh`, in the `aur` job of its own, where no AUR code runs, its outputs the `repo` job's). Its last
  build stays, as published, for 14 days from the day CI first saw the change (time for the AUR's people and the
  package's other users to catch a bad one), its build files never fetched (`build-repo.sh`: git told to fetch them from
  nowhere, the kept one installed for what needs it, `keep_held`); then the new maintainers are taken and it's built
  again. A further change starts the wait again, one undone ends it. One the AUR no longer has (deleted, or renamed: its
  name free for anyone to take) keeps its last build for good, and the Friday status asks for a look. CI keeps its own
  record, no list by hand: `agros-aur-maintainers`, published beside the database and signed with it, read back by the
  next run with its signature checked (only a 404, nothing published yet, starts it afresh: everyone taken as they are;
  a package added to `aur/packages.txt` is taken as it is too, adding it was its review), with the last day the AUR
  answered (the AUR down: the record as it was, those held still held). Not in the held issue (nothing went wrong); the
  Friday status lists each one, until when. Machines read that record too (`auto-update` fetches it at each boot, its
  signature checked): a rebuild of one of these for a new Qt or Python, at the boot (`auto-update-aur`) or in
  `update-apps`, goes ahead only while its AUR maintainers are the ones CI last built it under and no change waits;
  otherwise the new runtime waits, as for any rebuild that can't be done.
- **The AUR build files built are the ones the `aur` job checked** (a new push is built at once, no wait: the
  testing ring's day comes before any machine gets it): it pins each one not held to its AUR HEAD (`git ls-remote`, no build script run; its
  `pins` output); the `repo` job holds one whose HEAD moved since, before anything is built (`aur_pins_check`: a push
  between the two jobs, an orphan adopted and pushed to minutes after the check, was built and signed at once), and
  swaps one built from another commit for the published one after (`aur_pins_verify`). The next run checks them again
- **A new AUR dependency** (paru builds what an AUR package newly needs; Caelestia's are added to its build) that
  `aur/packages.txt` doesn't list and was never published: left out, what needs it held as published, said in the held
  issue (`new_deps_hold`). `ci/own-check.sh` refuses such a name too, and stopped the whole release, AgrOS's own fixes
  with it, until a person listed it. Listing it is its review: it's built at the next run
- **On CachyOS's packages** (the agros, repo and test jobs' first step): CachyOS's x86-64-v3 repos above `[cachyos]`
  and Arch's, as the installer sets up a machine whose CPU has them (most). `[agros]`'s AUR builds are built against
  them and the tests run on them: CachyOS rebuilds Arch's packages a day or more later, Qt among them, whose private
  parts Quickshell is built for (built on Arch's own Qt, ahead, machines got a Quickshell for another Qt than theirs).
  With every test passing, they run once more on Arch's own builds (the v3 repos out, `ci/test-passes.sh`): what fails
  there is an AHEAD line in the issue (machines meet it once CachyOS catches up; nothing held), and CachyOS's are put
  back, as the gate approves what's installed. A runner without x86-64-v3: said in the run, built and tested on Arch's.
- **Tests that fail** (`ci/test-passes.sh`): the tests are run again, to see which side broke them, those that failed
  first and every test only once they pass (still failing, that side isn't it, and the rest isn't run for nothing): with
  the published `[agros]` (they pass: this run's new AUR builds broke them; the new Hyprland still approved). Which one:
  each new build of a package the tests have installed (Caelestia's, Quickshell's) put alone over the published ones,
  with the new builds it needs, and the tests that failed run again (twice when they fail: once is chance), then every
  test with the others together; the one that fails them is held (`build-repo.sh --hold-new`, `AGROS_HOLD_ONLY`), with
  each new build that needs it, the issue saying which and the tests it fails, and the rest goes out. Not found (each
  passes alone, a failure that doesn't come again, the others together failing, more than 10 tries): every new AUR build
  held, as before, the issue saying why. Then on Arch as of the last day the tests passed on it (its archive's
  snapshot, CachyOS's v3 repos left out, as it keeps no dated snapshots; the day published as `agros-arch-ok`): they
  pass, an Arch or CachyOS update broke them (its Hyprland not approved, the
  new AUR builds held, no new ISO started: it would take that Arch, its gate holding back only Hyprland; AgrOS's own
  packages still out but `agros-hyprbars`: built for that Hyprland, it would start on none the machines or the ISO have,
  so the published one, built for the approved Hyprland, is kept, `AGROS_HOLD_OWN`). Failing even then: AgrOS's own
  code, and nothing goes out (so too when a pass can't install, a download that still failed on its third try a minute
  apart, the archive's without pacman's download timeout: the issue says that pass, not AgrOS's code).
- **A new install that fails** (`ci/install-test.sh`, the `install` job, beside the tests, and `install_held` after them
  when they hold something back): the release, as the release job makes it (the hold above, the database), installed
  for real into an empty root (base and every `agros-*` package, pacstrap's mounts, `[cachyos]` above Arch's as machines have it, `[agros]` last, nothing
  left out by NoExtract). A file another package ships too (an Arch or CachyOS package that starts shipping one of
  AgrOS's), a conflict, a dependency not met or an install script failing, where pacman names an `[agros]` package
  that is this run's new build: held, as one that doesn't build (the published one kept), named in the issue with
  pacman's line, and the install tried again (3 times at most). One whose published one fails too isn't held (no
  help), nor anything when no `[agros]` package is named; a download that keeps failing (3 tries) is the test not run,
  not a failure: each said in the issue ("Heads-up" when nothing else is), the release out as it is. Hooks aren't
  judged (a root no system has booted).
- **Upstream's next release** no longer fitting AgrOS's changes (a check against a main branch, above): nothing held,
  everything goes out, and the issue below says which change to adapt before that release.
- **Caelestia's dots followed by CI itself** (`ci/dots-next.sh`): `agros-hyprland-settings` pins them by commit, and
  no one moves the pin by hand. The daily run's test job reads their main's newest commit at least 3 days old (time for
  upstream to undo a bad one of its own), when it's after the pin in main's history, before anything built is there
  (as the gated versions: what's pinned is never a later step's word, the tests' packages run as root in that job);
  with every test passing, they all run once more in a copy of the checkout with the pin moved there (that commit in
  CI's copy of the dots and its `variables.lua` in the test user's home; `tests/dots-pin.sh` checks that what
  `package()` takes from them and its change to their `execs.lua` still fit). All passing and the run out, the `pin`
  job moves the pin, a commit of its own on main ("Caelestia dots: pin <commit>"; the one job whose token writes to
  the repo: nothing but the checkout, that line's change and git), and the next daily run builds and tests it as any
  commit (GitHub starts no run for that push). A test failing with it: an AHEAD line, a heads-up in the issue below,
  the pin where it is. The pin moved by hand meanwhile is left as it is; main moved on is fine.
- **Never an older commit's over a newer one.** Runs on `main` go one at a time, a newer push cancelling the one still
  running (safe at any point: nothing is out before Pages' deploy, which goes through whole or not at all; the
  cancelled run neither tests nor reports; pushes closer together than a run, about 15 minutes, publish only the
  last), but a re-run of an older run (its failed jobs re-run a day later) would put that
  commit's repo out over the newer one, every machine's AgrOS packages then "updated" back. The release asks first
  (`ci/newer.sh`: is the published `agros-system`'s commit, the testing ring's, one after this run's on `main` as it now
  is?), and when it is, nothing is signed or put out and the report job says nothing. A promotion asks the same of the
  stable ring for testing's commit (`AGROS_COMMIT`).
- **One issue** (`ci/report.sh`, label `held`) says what was held back or why nothing went out (or, as "Heads-up", what
  of upstream's next release doesn't fit), brought up to date by each run and closed by itself once one puts everything
  out again with none of these. A check of upstream's next release that couldn't fetch it opens none (an open one stays
  open: unchecked isn't all well), and what only the daily run tries (Arch's own builds ahead of CachyOS's, Caelestia's
  dots' next commit: lines ending "(the daily run's)") is kept from the open issue by a push's run, which doesn't try
  it: each push closed it and each night opened it again. GitHub notifies of it, and of a new state of the open one,
  said in a comment too (an edit notifies no one). When nothing went out (main red: AgrOS's code failing its tests,
  shellcheck failing, said as that, the build or the release failing), the owner is mentioned, so GitHub notifies them
  whatever they watch: as it starts, then once a day at most while it lasts (main stayed red for two days unseen, said
  only on a Heads-up issue open for days). (GitHub's API failing: each call tried three times, then the report job
  fails, so the run and the Friday status show it; never a second issue, and one that turns up anyway is
  closed beside the first. So does a release that went through whose held list or test report the report job couldn't
  download: read as nothing held, it closed the issue as all out. A test report too long for an issue, GitHub's 65536 characters, is cut short, said: the
  run's `report` artifact has it all.)
- **A job the held issue doesn't speak for** (`ci/alert.sh`, the `alert` job, after every other on main, label
  `ci-failed`): the report job's own failure (then every failed job), a job added later. (The ISO's start is the rings
  workflow's now, after a promotion: the weekly status says it failing.) Said in an issue of its own, the
  owner mentioned as it starts and then once a day at most while it lasts, as the held issue does (`ci/told.sh`);
  closed by itself once a run has none.
- **Every Friday at 17:00 Lisbon time** an issue (`ci/status.sh`, `.github/workflows/status.yml`, label `status`, last
  week's closed once it's made; making it tried three times, then the run fails) says whether anything needs a look: the
  last CI, rings and ISO runs on main (not a pull request's; a failed one with the jobs that failed and its page, the
  rings' iso job alone said as the ISO build not started, its `AGROS_ISO_TOKEN` the likely cause; the stable ring a
  week or more behind testing; an ISO run the upstream gate held,
  which built nothing and which GitHub shows as a success, too), what's held (and since when), CachyOS changes waiting
  for a merge (agros-iso's CachyOS sync, since when) and the sync's own failures (its ISO check's are the pull request's
  to say), the R2 mirror's last run failing (machines that fall back to it get older packages) and either repo's
  keepalive's, last week's status never made (its run failed, or GitHub dropped it), a daily run (CI's, the sync's) not
  seen for 3 days (GitHub turns a public repo's schedules off after 60 days without a commit), whether Arch's newest
  Hyprland is approved yet, and CachyOS's installer recipe or code moved on past AgrOS's pins (`calamares_pkgbuild`,
  `calamares_src`), an AUR package [agros] carries that the AUR no longer has, CI not having read the AUR for 3 days (or
  its record, `agros-aur-maintainers`, unreadable), and `agros-desktop` not resolving with CachyOS's v3 or znver4 repos
  (or a library there at another soname) for 3 days or more (above; a shorter one only in its table); a lookup that
  fails is said too, never read as nothing to say. What CI handles by itself is said apart, "for your information",
  nothing asked: each AUR package it holds while its new maintainers wait their 14 days (above), and until when. Its
  table also says how far Caelestia's dots have gone since the commit `agros-hyprland-settings` pins (CI moves it on
  itself, below); the pin no longer in their main's history (rewritten, or a commit off main set by hand), which CI
  never moves on from, needs a look. The owner is mentioned, so GitHub notifies them. Its size watch
  (`ci/sizes.sh` in an Arch container, `ci/sizes.py`) works out from the package databases what goes on the live ISO
  (agros-iso's list as `agros-trim.sh` leaves it) and on a new install (`netinstall.yaml`'s selected groups), nothing
  built, and says: a package new this week of 20 MiB or more and what pulled it in, either set grown 50 MiB or more, a
  package `agros-trim.sh` leaves out coming back, a listed name no repo has, a NoExtract pattern (the live ISO's,
  installed systems', `agros-noextract.conf`) matching no file any more, the installed systems' two NoExtract lists
  differing, and each fallback `agros-trim.sh` took (a name CachyOS's list no longer has, the LTS kernel kept, NoExtract
  not added: its lines ending in "(agros-trim.sh)", otherwise only in the ISO build's log, while the ISO stays bigger
  for good), and a package of [agros] that a repo pacman reads before it ([cachyos], Arch's) has too, under the same
  name, and the ISO or a new install takes from there: pacman takes a name from the first repo that has it, so new
  installs (and machines, once theirs is newer) get that one, not AgrOS's build (Quickshell without AgrOS's fix, a
  Caelestia CI never tested; the ISO's `agros/calamares` asks for AgrOS's by its repo). A set pacman can't work out (a
  dependency no package provides, a conflict, an empty list) is said with pacman's error, and its last week's sizes kept
  for the next; a set whose files pacman can't all list has its NoExtract patterns left unchecked, said. Last week's
  sizes are kept in last week's issue (a comment in its body; left out, said, if it would take the body past GitHub's
  65536 characters); the size watch not running at all is said with a link to its log.
- **Once a month** `.github/workflows/keepalive.yml` turns every scheduled workflow here (CI's nightly run, the weekly
  status, itself) on again through GitHub's API (`gh api -X PUT repos/<repo>/actions/workflows/<file>/enable`, with
  `actions: write`), as keepalive-workflow v2 does, so GitHub's 60 days without a commit never turn them off; no dummy
  commits. agros-iso has the same for its CachyOS sync. (Either failing is in the weekly status.) That it works can
  only be seen once 60 days pass with no commit; until then the status issue's "not seen for 3 days" is what says a
  schedule stopped.

#### Pulling back a bad release or ISO

- **A bad `[agros]` release**: revert the commit on `main` (`git revert <commit>`, pushed), then start CI by hand
  (Actions, CI, Run workflow: `workflow_dispatch`) if the push doesn't. A bad build usually stops in the testing ring:
  the revert's build replaces it there, and its 24 hours start over. One that already reached the stable ring: pause
  AgrOS's updates first (Actions, Rings, Run workflow: `pause`), so machines that haven't installed it don't, then
  promote the revert's build by hand once it's out and checked, and `unpause`. The revert is a new commit, so its packages count
  one more (`r<commits>`) and every machine takes them as an update; never push `main` back to the old commit (the
  count would go down, machines keep the newer bad build, and `ci/newer.sh` refuses to publish over it). An AUR
  package's bad build: its line in `ci/republish.txt` makes the rebuild go out as its next release.
- **A bad ISO**: stop agros-iso's nightly build first (Actions, ISO, Disable workflow), then put the last good ISO back as
  the download: from SourceForge (project `agros-iso`, every ISO kept with its `.sha256` and `.sig`) copy the previous
  `agros-*.iso` and its two files to Cloudflare R2 as `agros-latest.iso`, `agros-latest.iso.sha256` and
  `agros-latest.iso.sig`, the same names agros-iso's Upload to R2 step writes (`rclone copyto <file> r2:<bucket>/<name>`,
  with that step's `Content-Disposition` header so the download keeps its real name). Check the `.sig` with `gpg
  --verify` against `ci/agros.asc` first. Turn the workflow on again once the fix is on `main`.
- **Machines that already installed it**: the shutdown's install is watched (`boot-trial`, above) and brings back the
  system from before it by itself when the desktop doesn't start; otherwise users go back by the manual's snapshot steps
  (`manual/12-updates.md`, "If an update goes wrong").

## Troubleshooting

- **The login screen broke**: Ctrl+Alt+F2, log in, `sudo login-reset` (a text login; `sudo login-reset --back` undoes
  it)
- **Something stopped working after a Hyprland or Caelestia update**: run `agros-check`. It lists Hyprland config
  errors (the config checked from disk with `Hyprland --verify-config`, by `hypr-config-check`: the running Hyprland's
  own list is cleared by every `hyprctl eval`) and outdated settings, Caelestia changes that no longer fit (skipped by
  the overlay), and parts that aren't running (Caelestia, the switcher, the widgets, the title bar plugin, the services)
  or logged errors, and my QML in Caelestia that fails to load (a Caelestia update renamed something it uses, which the
  patches can't see). It also runs 30 s after login and sends a notification only if something's wrong
- **Caelestia's Hyprland config has an update** (a low-urgency note from `agros-check`, once per new version): run
  `caelestia-hypr-refresh`. It refreshes `~/.config/hypr` alone (files you haven't edited replaced, Caelestia's new
  version written beside the ones you have as `.new`) and checks the config. Not `caelestia update`: its own system
  update skips the Qt rebuild (the boot update's and Settings' Updates page's), and a new Qt leaves the shell unable to start
- **Config files to look at after an update** (a low-urgency note from `agros-check`, once per file): `.pacnew` files
  under `/etc` (`find`; pacman kept a file you or the installer changed and wrote the package's new one beside it) that
  the shutdown's install couldn't merge (`pacnew-merge`, above). Merge them with `sudo pacdiff` (each beside its file), or by hand (what you want of it into the file, then the
  `.pacnew` removed). Said again when a later update leaves one again (by its path and time:
  `~/.local/state/agros/etc-noted`). Also noted: `pacman.conf`'s AgrOS lines the boot's update put back (above, the
  upstream gate)
- **An update broke the system**: usually brought back by itself (`boot-trial`, above: the boots after it failing twice,
  the snapshot from before it made the system). Otherwise: boot the snapshot from before it (Esc at start-up; it runs in RAM, above), then Btrfs
  Assistant's Snapper, Browse/Restore, to keep it (the manual's
  [If an update goes wrong](../manual/12-updates.md#if-an-update-goes-wrong))
- **No title bars, or not up to date**: see `~/.cache/hyprbars-build.log`, or run `hyprbars-build`
- **A first-login step failed**: `agros-welcome` runs again at the next login (or run it yourself); its log is
  `~/.local/state/agros/welcome.log`

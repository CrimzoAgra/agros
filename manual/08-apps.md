# Apps

Everything here comes installed, listed next to the Windows app it replaces.

A few installed apps stay out of the app menu because another one covers them: mpv (Media Player plays your videos), the
night light's tray icon (it's in Settings), the printing web page, Micro, LibreOffice's Draw, Math and Base, Protontricks, Winetricks and Faugus (it opens an `.exe` you
double-click). To show one again, open it in
**Settings → Apps** and turn **Hidden** off.

| App | Instead of |
|---|---|
| **Web Browser** (LibreWolf): Firefox without the telemetry, with the Lagoon theme | Chrome, Edge |
| **Equibop**, themed in your colors | Discord |
| **Spotify** | Spotify |
| **LibreOffice** | Microsoft Office |
| **Text Editor**: files in tabs; find and replace (Ctrl+F, Ctrl+H) | Notepad |
| **Photos**: your pictures, the others in their folder a click (or an arrow key) away; zoom with the wheel or a pinch, double-click for full screen, F5 for a slideshow, the details (I), animated GIFs. **Edit** (E): crop (free or at a shape), turn, flip, exposure, brightness, contrast, saturation and warmth, a new size; **Save a copy**, or **Save** over it. Delete sends it to the Recycle Bin; the ⋮ menu copies it, sets it as the desktop background or shows it in Files | Photos |
| **Media Player**: videos and music open in it (most formats, with the graphics card decoding where it can); drop files or a folder on it to queue them, shuffle, repeat, speed (pitch kept), audio tracks and subtitles (a `.srt` beside the video with its name is picked up), full screen (F, or double-click). Space plays or pauses, arrows seek and change the volume; the bar's media controls and your keyboard's media keys work it | Media Player |
| **Calculator**: the answer shows as you type; units and currencies too (`10 USD to EUR`). Basic, Scientific and Programmer modes at the top | Calculator |
| **Paint** (Pinta): draw, or edit a picture | Paint |
| **Notes** (Obsidian): notes | OneNote |
| **Clocks**: alarms (they ring with the app closed: Stop or Snooze in the notification), a timer, a stopwatch, the time elsewhere | Clock |
| **Camera**: photos and videos, kept in Pictures → Camera and Videos → Camera | Camera |
| **Weather**: now, the next 24 hours and 10 days, for the dashboard's place and any you add (click the place's name, or Ctrl+L) | Weather |
| **Maps**: search places, see what's nearby (restaurants, cafés, fuel...), get directions by car, bike or on foot, save places; right-click the map to drop a pin; Layers switches to satellite, terrain or cycling maps | Maps |
| **Nearby Sharing** (LocalSend): send files to your phone or another PC on the same network (the firewall lets it, and Steam's Remote Play and game transfers, in from your local network) | Nearby Sharing |
| **Task Manager** (Mission Center): what's running and how busy the processor, memory, drives and graphics card are (Ctrl+Shift+Esc, or right-click the bar) | Task Manager |
| **Disks**: format, partition, mount or check a drive; **Safely remove** a USB drive | Disk Management |
| **System Logs**: what the system has been doing; errors first, or everything, your apps', the kernel's; this start or an earlier one; search | Event Viewer |
| **Proton Pass**: your passwords | |
| **App Store** (Bazaar): browse and install more apps (from Flathub) | Microsoft Store |
| **Code Editor** (VSCodium), VS Code's open-source build | VS Code |
| **Files**: works like File Explorer, with Windows' shortcuts: tabs (Ctrl+T, or middle-click a folder; hold a dragged file over a tab to switch to it), Home with Quick access (right-click a folder → **Pin to Quick access**) and recent files, This PC with your drives, Details or icon views with thumbnails, the details pane (Alt+P), search as you type, the Recycle Bin, Ctrl+Z to undo, right-click → **Compress to ZIP file**, **Extract all…**, **Set as desktop background**, **Open in Terminal** | File Explorer |
| **Archives** + 7-Zip (Extract/Compress in the right-click menu): look inside, extract all of it or what you pick, make zip, 7z or tar files, with a password if you like | WinRAR, 7-Zip |
| **Torrents** (qBittorrent) | qBittorrent |
| **Proton VPN** | Proton VPN |
| **USB Writer** (balenaEtcher) | Rufus |
| **Phone Link** (scrcpy): your Android phone's screen on the PC | Phone Link |
| **Scanner** (most network and USB scanners, with no driver): scan pages, save them as one PDF or as pictures; and printing | HP Smart |
| **Bottles**: a Windows program kept apart, in a Wine of its own (games run with Proton: see Gaming) | |
| **Nuvio**, **ArtCraft** | |
| **Claude Code**, in the terminal and in VSCodium | |

For WhatsApp, Outlook, Teams and OneDrive, use their web versions in LibreWolf. LibreWolf's own built-in VPN is turned
off: Proton VPN is the VPN.

VSCodium opens on an empty window; the windows you had a folder open in come back. Claude Code asks whether to trust a
folder the first time you start it in that folder.

## Flatpaks and system apps

Most of your apps are **Flatpaks**: each one brings its own libraries with it, so an update to the system can't break
it, and it updates on its own, at boot, with the rest. They're managed in App Store, where you can remove any of them
(it stays removed), and each keeps its settings in its own folder, `~/.var/app/<app>`.

These are Flatpaks: Web Browser (LibreWolf), Discord (Equibop), Spotify, LibreOffice,
Paint, Notes, Nearby Sharing, Task Manager, Sound Mixer, Proton Pass, Torrents, Proton VPN, Nuvio, ArtCraft, App Store
itself, and
for games Steam, the Epic Games Launcher, Faugus, Protontricks, Bottles and Game Overlay. mpv, which the camera test
uses, is one too.

The rest are part of the system, and update with it (Settings → Updates), because a sandbox would get in their way:

| App | Why it isn't a Flatpak |
|---|---|
| The terminal, the bar and Settings | They're the desktop itself: they open, move and manage everything else |
| **Files**, **Photos**, **Media Player**, **Calculator**, **Weather**, **Clocks**, **System Logs**, **Text Editor**, **Archives**, **Scanner**, **Camera**, **Maps**, **Disks** | They're AgrOS's own, made for it in the desktop's look and colors |
| **Lutris** | AgrOS changes Lutris's own code (Epic's games through its Flatpak, the latest GE-Proton, menu entries, the tray), which a Flatpak doesn't allow |
| **Code Editor** (VSCodium) | Its terminal and extensions (Claude Code) use the system's own tools: git, compilers, the commands you install |
| **Wine** and Winetricks | CachyOS's gaming packages need the system's Wine (games themselves run with Proton, in Steam, Lutris or Faugus) |
| **Snapshots** (Btrfs Assistant), **Printers** (Print Settings), **USB Writer** (balenaEtcher), **Phone Link** (scrcpy) | They work on drives, snapshots, printers and USB devices directly, as the administrator, which a sandbox doesn't allow; most have no Flatpak either |

Double-click an archive (zip, rar, 7z, tar) in Files and it's extracted next to itself, as Windows' **Extract All**,
then opened in a new tab: a single folder inside keeps its name, loose files go into a folder named after the archive.
A password-protected one asks for its password. To look inside first, right-click it → **Open With** → **Archives**.
**Extract** and **Compress** in the right-click menu open Archives, for archives in your home folder and on USB drives.

## Hardware apps

These install when you choose **Hardware apps** after your first login, for whatever's plugged in:

| App | For |
|---|---|
| Polychromatic + OpenRazer | Razer devices (instead of Synapse) |
| Solaar | Logitech devices (instead of G Hub / Options+) |
| Boxflat | Moza racing wheels (instead of Pit House) |
| OpenTabletDriver | Drawing tablets |
| The camera switch | The Lenovo Legion's webcam switch |
| The NVIDIA driver loaded early | An NVIDIA graphics card (the boot splash comes up on it). The installer already puts it in when the card is there; this catches one added later |
| VMware Workstation: **Install** next to it in Settings → AgrOS | Virtual machines |

## Installing more

- **App Store** (Bazaar, in the app menu). Search, click **Install**; apps from it update themselves with the
  rest of the system. Your everyday apps are there too, as Flatpaks (see **Flatpaks and system apps**, above).
  Remove one there and it stays removed.
- **From the repos**: `paru <name>` in a terminal searches Arch's packages and the AUR, Arch's community collection;
  `paru -S <name>` installs one.
- **Flatpaks**: `flatpak install <name>`.
- **AppImages**: double-click one. It asks before running it, then installs itself, appears in the app menu, and
  keeps itself updated. An app's own **Update** button asks too ("Update <app>?"): say yes only when you clicked it.

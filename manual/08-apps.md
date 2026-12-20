# Apps

Everything here comes installed, listed next to the Windows app it replaces.

A few installed apps stay out of the app menu because another one covers them: mpv (VLC plays your videos), the
night light's tray icon (it's in Settings), the printing web page, Micro, LibreOffice's Draw, Math and Base, Protontricks, Winetricks and Faugus (it opens an `.exe` you
double-click). To show one again, open it in
**Settings → Apps** and turn **Hidden** off.

| App | Instead of |
|---|---|
| **Web Browser** (LibreWolf): Firefox without the telemetry, with the Lagoon theme | Chrome, Edge |
| **Equibop**, themed in your colors | Discord |
| **Spotify** | Spotify |
| **LibreOffice** | Microsoft Office |
| **Text Editor** | Notepad |
| **Photos** (gThumb): view your pictures; rotate, crop or resize one and save it | Photos |
| **Media Player** (VLC): videos and music open in it | Media Player |
| **Calculator** | Calculator |
| **Paint** (Pinta): draw, or edit a picture | Paint |
| **Notes** (Obsidian): notes | OneNote |
| **Clocks**: alarms, a timer, a stopwatch, the time elsewhere | Clock |
| **Camera** | Camera |
| **Weather**, **Maps** | Weather, Maps |
| **Nearby Sharing** (LocalSend): send files to your phone or another PC on the same network (the firewall lets it, and Steam's Remote Play and game transfers, in from your local network) | Nearby Sharing |
| **Task Manager** (Mission Center): what's running and how busy the processor, memory, drives and graphics card are (Ctrl+Shift+Esc, or right-click the bar) | Task Manager |
| **Disks**: format, partition or check a drive | Disk Management |
| **System Logs** | Event Viewer |
| **Proton Pass**: your passwords | |
| **App Store** (Bazaar): browse and install more apps (from Flathub) | Microsoft Store |
| **Code Editor** (VSCodium), VS Code's open-source build | VS Code |
| **Files** (Thunar): tabs (Ctrl+T, or middle-click a folder; they come back when you open it again), your Documents, Downloads, Pictures… pinned on the left, previews of pictures, videos and PDFs; the bar at the bottom shows how full the drive is (it changes color when the drive is nearly full); right-click a picture → **Set as wallpaper** | File Explorer |
| **Archives** (File Roller) + 7-Zip (Extract/Compress in the right-click menu) | WinRAR, 7-Zip |
| **Torrents** (qBittorrent) | qBittorrent |
| **Proton VPN** | Proton VPN |
| **USB Writer** (balenaEtcher) | Rufus |
| **Phone Link** (scrcpy): your Android phone's screen on the PC | Phone Link |
| **Scanner** (Document Scanner: most network and USB scanners, with no driver) and printing | HP Smart |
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

These are Flatpaks: Web Browser (LibreWolf), Discord (Equibop), Spotify, LibreOffice, Text Editor, Photos, Media
Player (VLC), Calculator, Paint, Notes, Clocks, Camera, Weather, Maps, Nearby Sharing, Task Manager, Sound Mixer,
System Logs, Proton Pass, Archives (File Roller), Torrents, Proton VPN, Scanner, Nuvio, ArtCraft, App Store itself, and
for games Steam, the Epic Games Launcher, Faugus, Protontricks, Bottles and Game Overlay. mpv, which the camera test
uses, is one too.

The rest are part of the system, and update with it (Settings → Updates), because a sandbox would get in their way:

| App | Why it isn't a Flatpak |
|---|---|
| **Files** (Thunar), the terminal, the bar and Settings | They're the desktop itself: they open, move and manage everything else |
| **Lutris** | AgrOS changes Lutris's own code (Epic's games through its Flatpak, the latest GE-Proton, menu entries, the tray), which a Flatpak doesn't allow |
| **Code Editor** (VSCodium) | Its terminal and extensions (Claude Code) use the system's own tools: git, compilers, the commands you install |
| **Wine** and Winetricks | CachyOS's gaming packages need the system's Wine (games themselves run with Proton, in Steam, Lutris or Faugus) |
| **Disks**, **Snapshots** (Btrfs Assistant), **Printers** (Print Settings), **USB Writer** (balenaEtcher), **Phone Link** (scrcpy) | They work on drives, snapshots, printers and USB devices directly, as the administrator, which a sandbox doesn't allow; most have no Flatpak either |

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

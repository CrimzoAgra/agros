# Apps

Everything here comes installed, listed next to the Windows app it replaces.

A few installed apps stay out of the app menu because another one covers them: mpv (VLC plays your videos), the
night light's tray icon (it's in Settings), the printing web page, HP Scan and HP Device Manager (Printers and Scanner do
their jobs, HP printers included), Micro, LibreOffice's Draw, Math and Base, Protontricks, Winetricks and Faugus (it opens an `.exe` you
double-click). To show one again, open it in
**Settings → Apps** and turn **Hidden** off.

| App | Instead of |
|---|---|
| **Web Browser** (LibreWolf): Firefox without the telemetry, with the Lagoon theme | Chrome, Edge |
| **Equibop**, themed in your colours | Discord |
| **Spotify**, themed in your colours | Spotify |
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
| **Remote Desktop** (Connections): another computer's screen, by RDP or VNC | Remote Desktop |
| **Fonts**, **Characters**, **System Logs** | Font viewer, Character Map, Event Viewer |
| **Proton Pass**: your passwords | |
| **App Store** (Bazaar): browse and install more apps (from Flathub) | Microsoft Store |
| **Code Editor** (VSCodium), VS Code's open-source build | VS Code |
| **Files** (Thunar): the bar at the bottom shows how full the drive is (it changes colour when the drive is nearly full); right-click a picture → **Set as wallpaper** | File Explorer |
| **Archives** (File Roller) + 7-Zip (Extract/Compress in the right-click menu) | WinRAR, 7-Zip |
| **Torrents** (qBittorrent) | qBittorrent |
| **Proton VPN** | Proton VPN |
| **USB Writer** (balenaEtcher) | Rufus |
| **Phone Link** (scrcpy): your Android phone's screen on the PC | Phone Link |
| **Scanner** (Document Scanner: most network and USB scanners, with no driver) and printing (HP printers included) | HP Smart |
| **Nuvio**, **ArtCraft** | |
| **Claude Code**, in the terminal and in VSCodium | |

For WhatsApp, Outlook, Teams and OneDrive, use their web versions in LibreWolf. LibreWolf's own built-in VPN is turned
off: Proton VPN is the VPN.

VSCodium opens on an empty window; the windows you had a folder open in come back. Claude Code asks whether to trust a
folder the first time you start it in that folder.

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
| VMware Workstation, if you say yes when it asks (or later: `agros-welcome --vmware`) | Virtual machines |

## Installing more

- **App Store** (Bazaar, in the app menu). Search, click **Install**; apps from it update themselves with the
  rest of the system. Your everyday apps are there too, as Flatpaks: LibreOffice, Obsidian, qBittorrent, Pinta,
  LocalSend, Proton Pass, Calculator, Clocks, Weather, Maps, Camera, Characters, Fonts, Remote Desktop, Text Editor,
  Photos, Task Manager, Sound Mixer, System Logs, Game Overlay and App Store itself. Remove one there and it stays
  removed. (The desktop and the apps AgrOS sets up for you, like Steam, Lutris, Discord and the web
  browser, are part of the system and update with it.)
- **From the repos**: `paru <name>` in a terminal searches Arch's packages and the AUR, Arch's community collection;
  `paru -S <name>` installs one.
- **Flatpaks**: `flatpak install <name>`.
- **AppImages**: double-click one. It asks before running it, then installs itself, appears in the app menu, and
  keeps itself updated. An app's own **Update** button asks too ("Update <app>?"): say yes only when you clicked it.

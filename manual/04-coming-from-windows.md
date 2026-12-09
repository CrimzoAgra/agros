# Coming from Windows

Most things work the way you're used to. A few are different.

| On Windows | On AgrOS |
|---|---|
| Start menu | **Super**: the app menu (type to search) |
| Taskbar | The **bar** at the bottom: the dock shows pinned and open apps |
| Alt+Tab | **Alt+Tab**: the same, with live previews |
| Task Manager (Ctrl+Shift+Esc) | **Ctrl+Shift+Esc** opens Mission Center |
| Task View, virtual desktops (Win+Tab) | **Workspaces**: Super+Tab shows them, Super+1...0 jumps to one (see [Windows and workspaces](07-windows-and-workspaces.md)) |
| Snipping Tool (Win+Shift+S) | **Print** or **Super+Shift+S** selects an area, the screen frozen meanwhile |
| Clipboard history (Win+V) | **Super+V** |
| Emoji panel (Win+.) | **Super+.** |
| Lock (Win+L) | **Super+L** |
| Ctrl+Alt+Del | **Ctrl+Alt+Del**: log out, restart, shut down |
| Settings | **Settings** in the app menu (see [Settings](11-settings.md)) |
| Windows Update | Automatic, at boot and shutdown (see [Updates](12-updates.md)) |

## Things that are different

- **Tiling, if you want it.** Windows float like on Windows. Press **Super+Alt+Space** to switch every window to tiling,
  where they fill the screen side by side, and again to switch back.
- **Installing apps** goes through an app store rather than downloading installers. Most apps you'll want are
  already installed (see [Apps](08-apps.md)). For others, open **Bazaar**, the app store (like the Microsoft Store),
  search and click Install. In the terminal, `paru <name>` searches Arch's repos and the AUR too, `paru -S <name>`
  installs one. AppImages open with a double-click and, once you say yes, install themselves.
- **Windows programs and games** run too, through Proton: see [Gaming](09-gaming.md#playing-a-windows-game).
- **Drives** have no letters: your files are in your home folder (`/home/<you>`), and USB drives appear in the file
  manager's sidebar.

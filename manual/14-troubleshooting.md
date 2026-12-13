# Troubleshooting

## Something stopped working

Open Settings → **AgrOS** and click **Check** next to **Check my system** (or run `agros-check` in a terminal). It checks the desktop's settings,
AgrOS's changes, and that everything that should be running is, and tells you what's wrong. It also runs by itself 30
seconds after you log in, and only sends a notification when it finds something.

It also warns when the disk is almost full (less than 10 GB or less than a tenth of it free), saying what takes room
that it knows of: the system's snapshots and Steam's games. For the rest, right-click a folder in
**Files** and pick **Properties** to see how much it takes.
An update needs room to install.

## The bar or widgets look wrong

Press **Ctrl+Super+Alt+R** to restart the shell.

## The bar came back without the dock

If AgrOS's changes to the shell stop it from loading (after an update to Caelestia or Quickshell), it starts without
them rather than not at all: the bar as Caelestia has it, no dock, and a notification says so. `agros-check` says
why. Your changes are tried again at your next login and after each update.

## A game won't start

Look the game up on [ProtonDB](https://www.protondb.com): other players say what it needed. In Steam, right-click the
game, then **Properties → Compatibility**, and pick another Proton (a GE-Proton, or Proton Experimental). Games whose
anti-cheat refuses Linux (Valorant, Fortnite and a few others) don't run on any Linux.

## No network

Open **Settings → Network**: Wi-Fi networks are listed there, and a cable connects by itself. Proton VPN's kill switch, when it's on, blocks the network while the VPN isn't connected: quit Proton
VPN (in the tray) to check.

## The login screen doesn't appear

Press **Ctrl+Alt+F2**, log in with your username and password, run `sudo login-reset`, then restart. That gives you
a plain text login; `sudo login-reset --back` brings the AgrOS login screen back once it works again.

## An update broke something

Restart, press **Esc** as the computer starts, and pick the snapshot from before the update. That's for now: to keep
it, see [If an update goes wrong](12-updates.md#if-an-update-goes-wrong).

## Something went wrong while the computer started or shut down

Starting and shutting down show only the splash, no text. What happened is kept in the system's log: `journalctl -b
-p err` lists this start-up's errors, `journalctl -b -1 -p err` the last session's (its shutdown too). Pressing **Esc**
on the splash shows the text as it goes.
The **System Logs** app (in the app menu) shows the same log in a window, by start-up, with a search.

## Getting a file back from a rolled-back system

When a failed update was undone by itself, the failed system is kept for 30 days beside the restored one. To copy a
file out of it: `sudo mount -o subvolid=5 "$(findmnt -no SOURCE / | sed 's/\[.*//')" /mnt`, then the file is under
`/mnt/@.agros-broken-<date>/` (copy it, then `sudo umount /mnt`).

## Put AgrOS's desktop settings back

If the desktop's settings are in a mess (an account made before AgrOS was installed, or settings you changed and want
to undo), `agros-adopt-settings` in a terminal copies AgrOS's settings over yours, after asking (`--list` shows which
files it would replace). Each file of yours it replaces is saved first in `~/agros-settings-backup-<date>/`, under the
same path. Log out and back in afterwards.

## The USB stick seems stuck while it starts

Started from the USB stick, AgrOS shows its splash (on some graphics cards a black screen) for a minute or two before
the live desktop comes up; longer from an older stick or a USB 2 port. Give it that before deciding it's stuck. Still
nothing after about 5 minutes: see the ISO's
[Troubleshooting](https://github.com/CrimzoAgra/agros-iso/blob/main/manual/06-troubleshooting.md#booting).

## Windows' clock is wrong after using AgrOS

Windows keeps the computer's clock in local time, Linux in UTC, so each would move it by your time zone. When Windows is on this computer (on the same drive, or on another drive that's in the boot menu), AgrOS keeps the
clock in local time like Windows, so this doesn't happen. If it still does (Windows isn't in the boot menu), run
`sudo timedatectl set-local-rtc 1`. Or have Windows use UTC instead: in Windows, open **Terminal (Admin)** and run this, then restart (and run
`sudo timedatectl set-local-rtc 0` in AgrOS if it's in local time).

```
reg add "HKLM\System\CurrentControlSet\Control\TimeZoneInformation" /v RealTimeIsUniversal /d 1 /t REG_DWORD /f
```

## A first-login step failed

AgrOS Welcome tries again at your next login. You can also run `agros-welcome` yourself. Its log is in
`~/.local/state/agros/welcome.log`.

## Running AgrOS in a virtual machine

AgrOS works in VMware. The desktop and apps draw on VMware's virtual graphics card (`agros-vmware`), which is still
slower than real hardware: turn on **Accelerate 3D graphics** in the VM's display settings.

If the VM's window freezes for about a second while you drag a window against the screen's edge (the snap preview
showing), that's VMware's mouse: AgrOS holds the pointer inside Caelestia's border while you drag, and with VMware's
usual mouse that makes VMware move your own computer's pointer too, which stalls it. Give the VM an ordinary mouse
instead: with it shut down, add these lines to its `.vmx` file. You then click into the VM to use it, and press
Ctrl+Alt to get your pointer back.

```
vmmouse.present = "FALSE"
mouse.vusb.enable = "TRUE"
mouse.vusb.useBasicMouse = "TRUE"
```

## Still stuck?

Make a report: in Settings → **Updates**, **Report a problem**, **Make a report** (or `agros-report` in a terminal).
It saves one file in your home folder, `agros-report-<date>.tar.gz`, with what AgrOS knows went wrong: `agros-check`'s
findings, the automatic update's last runs, this start's and the last one's warnings, the shell's start log, and which
AgrOS, Hyprland, kernel and graphics card you have. None of your files (the logs can name your account, computer and
networks). Then [open an issue](https://github.com/CrimzoAgra/agros/issues/new/choose) (Settings opens the page for
you) and attach the file.

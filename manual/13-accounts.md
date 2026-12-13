# Your accounts and the USB stick

AgrOS holds none of your personal data, so a fresh install starts signed out of everything. To avoid signing in to every
app again, carry your logins on a USB stick.

## Saving them (before reinstalling)

Plug in a USB stick and open **Save accounts to a USB stick** in Settings → **AgrOS**, or run:

```bash
agros-personal --save
```

Close your apps first. It shows how much it has read as it goes. It saves your logins into one file on the stick, encrypted with a passphrase you choose. Without
that passphrase, a lost stick gives nothing away. Save again every so often, because logins expire.

It covers your LibreWolf profile (bookmarks, passwords, extensions), Discord, Spotify, Nuvio, Proton VPN, Steam, the
Epic Games Launcher's login, Lutris's stores and the launchers you installed in it (EA, Ubisoft...: they come back
installed and signed in),
VSCodium's extension data, all of Claude Code (login, settings, sessions, memories, plugins), GitHub and the weather
widget's town. Your VSCodium extensions themselves are installed by AgrOS. With launchers installed the file is a few
GB, so use a stick with room for it.

## Restoring them (after installing)

Click **Restore accounts** in the notification after your first login (or open it in Settings → **AgrOS**), or run
`agros-personal`. Plug in the stick
and type your passphrase. Everything goes straight back where it belongs, and anything it replaces is backed up first.
Lutris and Proton VPN, open in the tray as they are after logging in (if you added them to Startup),
are closed for it (in a terminal it asks first). Proton VPN's account comes back, but not its start at login: it starts at login
only if you add it, in Settings → Startup.

No stick? `agros-personal` opens each app for you to sign in instead.

## Another person on this PC

Each person gets an account of their own, with their own desktop, settings, apps' logins and USB stick. To add one,
open **Settings → People** as an administrator, type their login name (lowercase, like `anna`) in **Add a person**
and press Enter: a window asks for their full name (the login screen shows it; you can leave it out), whether they're
an administrator (who can install updates and apps and change the whole PC) and for their password. The same page
makes someone an administrator or not, and removes an account (with its files: you type their name to confirm).

The login screen then lists both accounts, by their full names: click the person button next to the session's to pick
one. The new account's first login runs AgrOS Welcome for it, as yours did. Updates are the whole computer's: they
happen at boot and shutdown whoever logs in, and only administrators are offered **Update now**, Settings → Updates'
**Update all** and the hardware apps. When an automatic update goes wrong, the warning after login tells another account
to ask an administrator to run Updates.

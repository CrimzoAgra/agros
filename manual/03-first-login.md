# Your first login

Log in on the AgrOS login screen. Your first login takes a few minutes longer than usual, because **AgrOS Welcome**
finishes the parts that belong to your account:

- the wallpaper and the colors taken from it
- LibreWolf's settings, its Lagoon theme and its extensions (uBlock Origin, I don't care about cookies, SponsorBlock,
  BlockTube, Dark Reader, Return YouTube Dislike)
- Spotify, Nuvio and ArtCraft
- VSCodium's extensions and Claude Code's plugins

You can use the desktop while it works: a notification says **Setting up your apps…** meanwhile, and turns into **AgrOS
is ready** when it's done. No internet yet? It waits up to 10 minutes for you to connect (Wi-Fi in quick settings) and
goes on the moment you do. If you opened LibreWolf meanwhile, it asks you to close it to finish setting it up. If a step
still fails, the notification says so, and it simply tries again at your next login.

## Two buttons to know about

As soon as the desktop is up, a **Welcome to AgrOS** notification offers two things. Either button opens Settings on
its **AgrOS** page, where you start it and watch it run (a dialog asks for passwords; no terminal):

- **Restore accounts**: plug in your USB stick and start it to bring back your logins (Discord, Spotify, Steam,
  your browser profile...). No USB stick? It opens each app for you to sign in instead. See
  [Your accounts](13-accounts.md).
- **Hardware apps**: installs the apps for the devices you have plugged in: Razer, Logitech, Moza
  wheels, drawing tablets. It then asks whether you want VMware Workstation too (for virtual machines; no unless you
  say yes, and `agros-welcome --vmware` installs it later). Only an administrator's account is offered it.

Missed the notification? Left unanswered, it comes back at your next login. Both stay in Settings, on its **AgrOS**
page: **Restore accounts** and **Install hardware apps**.

## Finding your way around

- Press **Super** (the Windows key) to open the app menu and type to search.
- The bar at the bottom holds your workspaces, the dock, the tray, the clock and the power menu.
- **Super+T** opens a terminal, **Super+W** the browser, **Super+E** your files.

Next: [Coming from Windows](04-coming-from-windows.md)

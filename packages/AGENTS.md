# packages/: rules for PKGBUILDs

- One folder per package: `PKGBUILD`, its `.install` scriptlet, and the system files it installs (units, pacman
  hooks, `agros-system/auto-update` = the update at every boot). Built by `ci/build-repo.sh`, never on this machine.
- `agros-scripts` ships every file in `.local/bin` automatically (`/usr/lib/agros/bin` + a link in `/etc/skel`), and the
  `.local/share` folders listed in its `_share` array: a new data folder must be added there.
- Versions: most packages are versioned from git commits (`pkgver=0`, computed). Fixed `pkgver` (`agros-desktop`,
  `agros-welcome`, `agros-keyring`, `agros-nvidia`, `agros-wine`): raise it in the same change as any change to the
  package's files, or CI fails ("changed under a version already published").
- Removing software: never `pacman -R` or `rm` after installing. Leave it out of `agros-desktop`'s depends, or stop
  files being unpacked with `agros-system/agros-noextract.conf`. A package AgrOS used to ship and no longer wants goes in
  `agros-system/agros-retired` (removed only where nothing needs it).
- AUR packages built into `[agros]` are listed in `aur/packages.txt`; AgrOS's patch to one lives in
  `agros-system/aur-patches/`.
- Lint: PKGBUILDs and `.install` files are bash with no shebang; `ci/lint.sh` checks them with `-s bash`.
- Package behaviour is documented in `docs/how-it-works.md` ("How it's packaged" and "Updates and system": find the
  line numbers in `.agent/REPO_MAP.md`). Install scriptlets have tests: `tests/<pkg>-install.sh`.

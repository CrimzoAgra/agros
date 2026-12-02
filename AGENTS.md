# AgrOS: agent guide

AgrOS is a CachyOS-based Linux desktop (Hyprland with Lua config + the Caelestia shell, patched) shipped as pacman
packages built by CI from this repo. Files are laid out like `$HOME`; `packages/` turns them into packages. Public repo:
github.com/CrimzoAgra/agros. The ISO lives in a second repo, agros-iso.

You may run on an AgrOS/Linux machine or on Windows; everything you edit runs on Linux. Write LF line endings only
(`.gitattributes` forces `eol=lf`); never CRLF, never a BOM.

## Find things fast (do this before reading code)

1. `.agent/REPO_MAP.md`: every file with a one-line description from its own header. Generated, not in git: if it's
   missing or older than your last pull, run `python3 .agent/repo-map.py` (Windows: `python .agent/repo-map.py`).
   Grep it for your topic first.
2. `docs/how-it-works.md` is ~2,000 lines (~77K tokens). Never read it whole: the map lists its sections with line
   numbers; read only the section you need (a line range).
3. Then grep the code for the exact names you found. Read files by line range; many scripts are 500+ lines.
4. Folder rules: `packages/AGENTS.md` and `tests/AGENTS.md` load as you work there. `.config/` and `.local/` can't hold
   one (see below), so read `.agent/config.md` before changing `.config/` and `.agent/local.md` before `.local/`.

| Path | What |
|---|---|
| `packages/<pkg>/` | PKGBUILDs + their system files (units, hooks, the boot update in `agros-system`) |
| `.local/bin/` | The programs (bash and Python), shipped by `agros-scripts` |
| `.local/share/caelestia-overlay/` | AgrOS's changes to Caelestia's QML, applied by `patch.py` |
| `.local/share/caelestia-greeter/` | The login screen |
| `.local/share/dots-settings/schema.json` | Every setting, its default and how it applies |
| `.config/caelestia/` | Hyprland settings in Lua (`hypr-user.lua`, `hypr-vars.lua`, `user/*.lua`) and Caelestia's `shell.json` |
| `.config/quickshell/` | Switcher, widgets, dock pins, shared colours |
| `system/` | Files the system packages install (polkit, udev, resolved...) |
| `ci/`, `.github/workflows/` | Repo build, signing, mirror, weekly status |
| `tests/` | One test per script/feature, `tests/run.sh` runs them (Linux only) |
| `manual/`, `docs/` | User manual; developer docs |
| `.agent/` | These agent aids: the repo map script, `config.md`, `local.md`; your task notes in `notes/` |

## Long tasks: keep notes (your context gets summarised)

Long sessions are compressed: older turns become a short summary and details are lost (a decision, a file already
checked, an approach that failed). Notes in a file survive that.

- For any task of more than a few steps, first create `.agent/notes/<task>.md` (short kebab-case name; not in git):
  the goal and the files involved.
- After each step, add to it: what you did, what you decided and why, what failed and why, what's next. A few lines,
  not a diary.
- When you see a summary of earlier turns, or aren't sure what you already did, re-read the notes before going on.
  Trust them over your memory of the conversation.
- Leave the file when the task is done (the owner may read it); a new task gets a new file.

## Rules (hard; the owner rejects work that breaks them)

- **Nothing in `.config/` or `.local/` that isn't for users' homes**: everything in `.config/` ships to every new
  account (`agros-hyprland-settings` copies it into `/etc/skel`), and `dotfiles-sync` syncs every tracked file in both
  with the owner's home. Notes, tools and docs go elsewhere.
- **Trim by never installing**: leave a package out of the lists or use pacman NoExtract
  (`packages/agros-system/agros-noextract.conf`). Never install then remove (`pacman -R`, `rm` hooks, cleanup steps).
- **GRUB only.** Never add or mention Limine.
- Before calling a package unused, also grep Caelestia's dots at the commit pinned by `_dots=` in
  `packages/agros-hyprland-settings/PKGBUILD`, not just this repo.
- Never edit Caelestia's own Hyprland config (`~/.config/hypr`); changes go in `.config/caelestia/` or the overlay.
- Packages with a fixed `pkgver` (`agros-desktop`, `agros-welcome`, `agros-keyring`, `agros-nvidia`, `agros-wine`):
  raise it in the same change whenever their files change, or CI fails.
- QML JavaScript has no ES2019+ (`flatMap`, `flat`, `Object.fromEntries`): use filter/concat/loops.
- A script under `set -o pipefail` must not pipe into `grep -q`, `head` or `grep -m` where the status matters:
  use `grep -q x <<<"$(cmd)"` (or mark the line `# pipefail-ok: <why>`).
- Every file starts with a header comment (Python: docstring) saying what it does, in one plain sentence first.
  The repo map is built from it.
- Behaviour changed: update the matching section of `docs/how-it-works.md`, and `manual/` if users see it. Both
  READMEs keep Omarchy's layout (banner, H1, one-paragraph pitch, Download, Manual, License): no feature lists.
- Upkeep decisions (holds, retries, thresholds) are automated, not asked. Real bugs get fixed, not asked about.
- The signing key lives only in GitHub secrets. Never propose subkeys or rotation unless asked.

## Check your work (before saying done)

- Shell changes: `bash ci/lint.sh` (~10 s; must print nothing and exit 0). Needs shellcheck: on AgrOS
  `pacman -S shellcheck`; on Windows run it in Git Bash with `pip install shellcheck-py`.
- Python changes: `python3 -I -m py_compile <file>`.
- Tests: on Linux run the ones your change touches, `tests/run.sh <name>...` (each in a throwaway home: safe on the
  owner's machine). On Windows they can't run: name them. Add or update a test for new behaviour; CI runs them all.
- Regenerate the map if you added, renamed or re-described files: `python3 .agent/repo-map.py`.

## Git

- Commit only when asked. One change per commit; message one line, at most 50 characters, no body, no
  Co-Authored-By or AI attribution.
- Never push, never force anything, never touch other worktrees. The owner pushes (agros before agros-iso).

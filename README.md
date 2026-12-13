# Zenities · Hyprland on Arch Linux

Personal Hyprland desktop for Arch Linux: a Lua-based Hyprland configuration,
Eww widgets and notifications, wallpaper-driven colors, a cinematic wallpaper
selector, and a terminal-focused workflow.

Updated from the working desktop on 2026-12-13. The active Neovim (LazyVim),
Fastfetch, Cava, Pywal templates and PipeWire settings are included alongside
the customized Zenities files.

> This is a personal dotfiles repository. Read the installation notes before
> applying it: it links files into `$HOME` and contains machine-specific paths
> and monitor rules.

![Zenities desktop with Neovim, Cava and VS Code](screenshots/screen_1.png)

## Highlights

- Hyprland configured in Lua, with the former Hyprland configuration preserved
  alongside it.
- Eww bar, side panels, resource monitor, music controls, calendar and
  Freedesktop notifications.
- Pywal-powered colors that update the Eww, Rofi, Hyprlock and wallpaper
  workflow.
- A fullscreen QML wallpaper carousel, launched with `SUPER + SHIFT + W`, with
  a Rofi fallback.
- A live wallpaper carousel on `SUPER + J`, with a supervised controller,
  asynchronous video preparation and static fallback.
- One Eww bar per monitor, serialized startup/recovery, notification history
  and a monitor-audio output selector that preserves Bluetooth priority.
- Wallpaper synchronization for the Pixie SDDM theme through user systemd
  units.
- Kitty, Neovim, Yazi, Fastfetch, Rofi, Zsh/Powerlevel10k, Cava and more.
- Focused window rules for Kitty, Obsidian, VS Code, Discord, Chrome and
  Pomotroid.

## Screenshots

| Desktop | Widgets | Wallpaper selector |
| --- | --- | --- |
| ![Desktop with terminal applications](screenshots/screen_1.png) | ![Eww widgets over a red wallpaper](screenshots/screen_2.png) | ![QML wallpaper carousel](screenshots/select_wallpaper_dotfile.png) |

![Music controls, clock and Cava](screenshots/screen_3.png)

## Repository layout

```text
.
├── .config/
│   ├── eww/                  # Bar, widgets, SCSS and notification service
│   ├── hypr/                 # Hyprland, Hyprpaper, Hyprlock and keybinds
│   ├── rofi/                 # Application, power and wallpaper menus
│   ├── systemd/user/         # SDDM wallpaper-sync path and service units
│   ├── wallpaper-selector/   # QML wallpaper carousel
│   ├── pipewire/             # Automatic Bluetooth output selection
│   ├── cava/, wal/templates/ # Audio visualizer and wallpaper color templates
│   ├── kitty/, nvim/, yazi/  # Terminal and editor workflow
│   └── fastfetch/, ncspot/, waybar/ and other application settings
├── scripts/                  # Launchers, wallpaper tools and desktop helpers
├── live_wallpaper/           # Supervised live controller, units and tests
├── .local/bin/               # Wallpaper controller link and Obsidian launcher
├── wallpapers/               # Wallpaper collection and previews
├── screenshots/              # README images
├── INSTALL.sh                # Automated installer for a fresh Arch setup
└── UNINSTALL.sh              # Removal and backup-restore helper
```

## Requirements

- Arch Linux with a working Hyprland session.
- `stow`, `git`, `hyprpaper`, `hyprlock`, `hypridle`, `eww`, `rofi-wayland`,
  `pywal`, `kitty`, `yazi`, `neovim`, `jq`, `ImageMagick`, `playerctl`,
  `pamixer`, `brightnessctl` and `NetworkManager`.
- For the QML wallpaper selector: Qt 6 with `qmlscene` and `qmllint`.
- For audio routing and notification sounds: PipeWire/PulseAudio tools
  (`pactl`, `pw-play`), `python-dbus` and `python-gobject`.
- For live wallpapers: Python 3, `ffmpeg`, `ffprobe`, user systemd and the
  local mpvpaper 1.9 build described in `live_wallpaper/README.md`.
- Optional: `cava`, `ncspot`, `fastfetch`, `bluetuith`, `pavucontrol`,
  `hyprshot`, `ffmpeg` and the Pixie SDDM theme.

The setup also assumes a Nerd Font and the application icons available on the
system. Package names can change between Arch repositories and the AUR.

## Installation

### Automated installer

`INSTALL.sh` validates the Git clone and its origin before installing the base Arch
and AUR packages, backs up existing configuration, applies the dotfiles with
GNU Stow, builds Eww with Wayland support, enables NetworkManager and Bluetooth,
sets Zsh as the login shell, then reboots the machine.

The clone and its `.git` directory stay in place. The installer also installs
the `dotfiles-update` command in `~/.local/bin` for subsequent remote updates.

It does not build or register the supervised live wallpaper controller. Follow
the live wallpaper setup below separately. The installer has not been rerun
as part of this synchronization.

The installer expects this repository to be located at `~/zenities` because its
paths are intentionally explicit. For a new setup, run:

```bash
sudo pacman -S --needed git
git clone https://github.com/Gengo250/Dotfile-Hyprland-Arch-Linux.git ~/zenities
cd ~/zenities
chmod +x INSTALL.sh
./INSTALL.sh
```

The script asks for administrator privileges as needed. It moves existing
directories from `~/.config` to matching `.bak` directories, backs up the Pywal
cache when present, installs additional tools through `yay`, and changes system
services. Run it on a fresh Arch installation or after making your own backup.

After the automatic reboot, log in with Zsh and start Hyprland. The dotfiles are
already linked by Stow; no extra linking step is needed.

### Manual installation (alternative)

If you want to inspect and apply the files yourself instead of using the
installer, clone the repository into `~/zenities`, install the dependencies you
need, and run:

```bash
cd ~/zenities
stow --simulate .
stow --no-folding .
```

`stow --simulate .` shows the links that would be created. If you choose a
directory other than `~/zenities`, update the explicit paths in the scripts and
systemd user units before enabling the setup.

After linking, restart the relevant processes or reload Hyprland:

```bash
hyprctl reload
~/.config/eww/scripts/open-bars.sh --watch
```

Existing `~/.config/nvim`, `~/.config/fastfetch`, `~/.config/cava`,
`~/.config/wal/templates`, `~/.config/pipewire` and `~/live_wallpaper` may be
regular directories on this machine. Resolve Stow conflicts deliberately
before applying these files to an existing desktop.

The Obsidian shortcut uses `.local/bin/obsidian-pdf-fixed`, which expects an
Obsidian AppImage or the local Electron installation named in that script.
These application binaries are not bundled.

## Updating an installed desktop

Once installed, check for new versions and apply them with:

```bash
dotfiles-update --check
dotfiles-update
```

The command fetches `origin/main`, advances the local `main` by fast-forward
and reapplies Stow links for new files. Links owned by this clone are removed
when their source files are deleted upstream. It keeps the configured remote
and does not reinstall packages, restart the desktop or reboot.

The installer provides the same update path:

```bash
bash ~/zenities/INSTALL.sh --update --check
bash ~/zenities/INSTALL.sh --update
```

For an existing clone of **this repository** that predates the updater,
obtain the new command once:

```bash
cd ~/zenities
git pull --ff-only origin main
bash INSTALL.sh --update
```

The updater checks that `origin` is `Gengo250/Dotfile-Hyprland-Arch-Linux` and
that `main` tracks `origin/main`. Keep `.git` intact; a ZIP download cannot
receive Git updates. `bash UPDATE.sh --validate` checks this setup without
contacting the remote. The HTTPS clone URL in the installation instructions
allows users to fetch public updates without configuring SSH keys.

### Personal changes and update conflicts

Edits to files untouched by the new commits are preserved. If remote changes
would overwrite a local edit or an untracked file, Git stops the update.
Staged changes and local commits also require manual review. The command
does not create backups or automatic stashes, reset files, or merge divergent
histories. Inspect your changes with:

```bash
git -C ~/zenities status --short
git -C ~/zenities diff
```

Keep and integrate your personal changes before retrying. Some color and
wallpaper files are tracked and modified during use, so these protections
also apply to changes made by the wallpaper tools.

If Stow reports a conflict, the Git checkout may already contain the new
version. The existing real file is preserved. Resolve that path deliberately,
then run `dotfiles-update` again; it reapplies links even with zero new commits.
Only links pointing to this checkout are removed when their source is retired.

After a successful update, reload the components you want to refresh:

```bash
hyprctl reload
~/scripts/launch.sh
```

Applications may need to be reopened. Follow any new package/build requirements
in this README separately. Updates are requested manually; no background timer
is installed.

The integration tests use local Git remotes and temporary installation targets:

```bash
python3 -B -m unittest discover -s tests -p 'test_update.py' -v
```

## Wallpaper workflow

Press `SUPER + SHIFT + W` to open the QML wallpaper carousel. It uses the
focused monitor and applies the selected wallpaper through the existing
Hyprpaper/Pywal pipeline. If the QML frontend is unavailable, the same keybind
falls back to the Rofi selector.

```bash
# Validate the QML selector and its Rofi backend.
~/scripts/select_wallpaper_qml.sh --validate

# Force the Rofi fallback.
~/scripts/select_wallpaper.sh --rofi
```

The selector reads numbered images from `~/wallpapers` and uses the
`preview-*.jpg` files for its previews. The supervised live controller is
`~/.local/bin/wallpaperctl`, linked to `~/live_wallpaper/wallpaperctl.py`.
The older `~/scripts/wallpaperctl` is preserved as legacy code; the live
selectors use the supervised controller.

### Live wallpapers

After linking the dotfiles, build the local renderer and register its user
units (see `live_wallpaper/README.md` for build prerequisites and behavior):

```bash
cd ~/live_wallpaper
./scripts/build-mpvpaper-1.9.sh
./scripts/install-user.sh
```

Press `SUPER + J` for the live carousel. Videos are read from
`~/wallpapers/live`; posters and derived videos are generated outside the
repository. The controller applies a shared still image to Pywal, Hyprlock
and SDDM while systemd supervises the live renderer.

```bash
~/scripts/select_live_wallpaper.sh --validate
~/.local/bin/wallpaperctl status
```

The local collection includes an optional 132 MiB Nissan Skyline video. It is
excluded by `.gitignore` because of its size and must be obtained separately
after cloning. Compiled renderer binaries, runtime state, scheme caches and
new local backups are excluded from synchronization/versioning. The small
top-level Pywal color files are retained as initial theme assets; templates
in `.config/wal/templates` regenerate them when changing wallpaper.

### SDDM wallpaper synchronization

When Pixie SDDM is installed, enable the user path unit to copy the currently
selected wallpaper to the greeter-readable location:

```bash
systemctl --user enable --now sync-sddm-wallpaper.path
```

The service intentionally writes to `/var/lib/pixie-sddm`, not into the private
home directory. Ensure that directory has been created by the Pixie setup.

## Keybinds

### Applications and desktop controls

| Keybind | Action |
| --- | --- |
| `SUPER + RETURN` | Kitty |
| `SUPER + SHIFT + RETURN` | Floating Kitty with tmux |
| `SUPER + SPACE` | Rofi application launcher |
| `SUPER + M` / `SUPER + SHIFT + M` | Yazi / floating Yazi |
| `SUPER + B` | Zen Browser |
| `SUPER + E` | Nautilus |
| `SUPER + C` | VS Code |
| `SUPER + SHIFT + C` | Codex in Kitty |
| `SUPER + N` | Neovim in Kitty |
| `SUPER + D`, `SUPER + S`, `SUPER + T` | Discord, Spotify, Telegram |
| `SUPER + P` | Power menu |
| `SUPER + A` | Restart Hyprpaper |
| `SUPER + R` | Recover/restart Eww bar and notifications |
| `SUPER + H` | Toggle the Eww widget set |
| `SUPER + SHIFT + W` | QML wallpaper selector (Rofi fallback) |
| `SUPER + J` | Live wallpaper selector (QML with Rofi fallback) |
| `SUPER + O` | Obsidian through the local PDF-compatible launcher |
| `SUPER + PRINT` / `SUPER + SHIFT + S` | Output / region screenshot |

### Window management

| Keybind | Action |
| --- | --- |
| `SUPER + Q` | Close focused window |
| `SUPER + V` | Toggle floating |
| `SUPER + SHIFT + F` | Center focused window |
| `SUPER + F` | Toggle maximized fullscreen |
| `SUPER + ALT + F` | Toggle fullscreen |
| `ALT + H/J/K/L` | Focus left/down/up/right |
| `ALT + SHIFT + H/J/K/L` | Move tiled window |
| `SUPER + ALT + H/J/K/L` | Resize window |
| `SUPER + CTRL + H/J/K/L` | Move floating window |
| `SUPER + 1` … `SUPER + 0` | Switch workspace 1 … 10 |
| `SUPER + SHIFT + 1` … `SUPER + SHIFT + 0` | Move window to workspace |
| `SUPER + U` | Toggle scratchpad |

### Hardware keys

Media keys adjust volume and show an Eww popup; brightness keys do the same for
screen brightness. `SUPER + mouse:272` drags a window and
`SUPER + mouse:273` resizes it.

## Components

- **OS / compositor:** Arch Linux + [Hyprland](https://hyprland.org/)
- **Shell / terminal:** Zsh + [Kitty](https://sw.kovidgoyal.net/kitty/)
- **Widgets:** [Eww](https://elkowar.github.io/eww/)
- **Launcher:** [Rofi](https://github.com/davatorium/rofi)
- **Editor:** [Neovim](https://neovim.io/) and VS Code
- **File manager:** [Yazi](https://yazi-rs.github.io/)
- **Colors:** [Pywal](https://github.com/dylanaraps/pywal)
- **Music and visualization:** [ncspot](https://github.com/hrkfdn/ncspot) +
  [Cava](https://github.com/karlstav/cava)

## Credits

- [Rxyhn](https://github.com/rxyhn/tokyo)
- [saimoomedits](https://github.com/saimoomedits/eww-widgets/tree/main)
- [Vimjoyer](https://www.youtube.com/@vimjoyer)

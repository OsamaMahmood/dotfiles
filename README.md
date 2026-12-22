# dotfiles

My macOS configs for AeroSpace, SketchyBar, micro and git, with an installer that sets them up.

## 📋 Contents

- [Installation](#-installation)
- [SketchyBar](#-sketchybar)
- [AeroSpace](#-aerospace)
- [Micro Editor](#-micro-editor)
- [Git](#-git)

---

## 🔧 Installation

Requires macOS and [Homebrew](https://brew.sh).

```bash
git clone https://github.com/OsamaMahmood/dotfiles.git
cd dotfiles
./install.sh
```

`install.sh` installs each tool below, or upgrades it to the latest version when it is already installed, copies the configs of the tools that end up installed into `~/.config`, and starts AeroSpace and SketchyBar.

| Group | Packages |
|---|---|
| Formulae | `jq` `curl` `btop` `micro` `gh` |
| Casks | `aerospace` `raycast` `ngrok` `google-cloud-sdk` |
| Fonts | `font-hack-nerd-font` `font-sf-pro` `sf-symbols` |
| Other | `sketchybar` (via `install-sketchybar.sh`) |

### Options

```bash
./install.sh --skip ngrok,google-cloud-sdk   # don't install these
./install.sh --skip casks                    # skip a whole group: formulae, casks, fonts
./install.sh --skip sketchybar               # no SketchyBar
./install.sh --dry-run                       # show what would happen, change nothing
./install.sh --yes                           # don't ask for confirmation
./install.sh --list                          # names --skip accepts
```

`--skip` takes a comma-separated list and can be repeated. An unknown name stops the installer, so a typo can't install something by accident.

### What gets copied

A config is copied only when its tool is installed and not skipped:

| Config | Copied when |
|---|---|
| `aerospace/` | AeroSpace is installed |
| `sketchybar/` | SketchyBar is installed (by `install-sketchybar.sh`) |
| `micro/bindings.json` | micro is installed |
| `git/ignore` | git is available |

An existing file that differs is backed up next to it as `<name>.backup.<date>` first. For `aerospace.toml`, the machine's own generated monitor block is kept (see [AeroSpace](#-aerospace)). An existing `~/.config/sketchybar` that differs is backed up as a whole folder; without `--yes` the installer asks first.

`install-sketchybar.sh` can also be run on its own (`--yes`, `--dry-run`). It installs or upgrades SketchyBar, and installs the font and icon map from the latest [sketchybar-app-font](https://github.com/kvndrsslr/sketchybar-app-font) release (both from the same release, so every icon has a glyph).

After installing:

- Grant Accessibility permissions to AeroSpace and Raycast.
- Hide the macOS menu bar: System Settings → Control Center → Automatically hide and show the menu bar → Always.
- Keep "Displays have separate Spaces" on (the default) in System Settings → Desktop & Dock.
- `gh auth login`, `gcloud init`, `ngrok config add-authtoken <TOKEN>` as needed.

---

## 🎨 SketchyBar

A status bar with a unified pill design, per-monitor AeroSpace workspaces and system stats.

### Configuration Structure

```
sketchybar/
├── sketchybarrc          # main config
├── colors.sh             # colors (Catppuccin Mocha)
├── items/                # bar items
│   ├── apple_logo.sh
│   ├── battery.sh
│   ├── caffeinate.sh
│   ├── calendar.sh
│   ├── clipboard.sh
│   ├── cpu.sh
│   ├── disk.sh
│   ├── front_app.sh
│   ├── lock.sh
│   ├── memory.sh
│   ├── spaces.sh         # separator + hidden updater/watcher items
│   └── volume.sh
└── plugins/              # scripts behind the items
    ├── apple_menu.sh
    ├── battery.sh
    ├── caffeinate.sh
    ├── calendar.sh
    ├── clipboard.sh
    ├── cpu.sh
    ├── disk.sh
    ├── front_app.sh
    ├── icon_map_fn.sh    # from sketchybar-app-font (the installer fetches the latest)
    ├── lock.sh
    ├── memory.sh
    ├── rebalance.sh      # splits workspaces across monitors, builds per-monitor items
    ├── space_windows.sh  # highlights + app icons per workspace
    ├── space.sh
    └── volume.sh
```

### Features

- **Per-monitor workspaces**: each bar shows only its own monitor's AeroSpace workspaces and the app icons in them (see [AeroSpace](#-aerospace))
- **Status items on the laptop**: the clock shows on every bar; battery, CPU, memory, disk, clipboard, caffeinate and lock show on the built-in screen only
- **System monitoring**: CPU and memory usage, battery with charging state
- **Styling**: Catppuccin Mocha colors, unified pill backgrounds with blur

### Troubleshooting

#### Workspaces missing or on the wrong screen

The workspace items are managed by `plugins/rebalance.sh`. Check its log and re-run it:

```bash
cat /tmp/sketchybar-$USER/rebalance.log
~/.config/sketchybar/plugins/rebalance.sh --now
aerospace list-workspaces --monitor all     # what AeroSpace thinks
```

#### Other issues

- **App icons missing**: check that `~/Library/Fonts/sketchybar-app-font.ttf` exists, or re-run `./install-sketchybar.sh`
- **Bar not running**: `brew services restart sketchybar`, or run `sketchybar` in a terminal to see errors

---

## 🪟 AeroSpace

[AeroSpace](https://github.com/nikitabobko/AeroSpace) tiling window manager, config in `aerospace/aerospace.toml`.

### Multi-monitor workspaces

There are 12 workspaces, `0`–`9`, `a` and `b`, split evenly across the connected screens. The built-in screen comes first, then external screens from left to right:

| Screens | Built-in | External 1 | External 2 |
|---|---|---|---|
| Laptop only | `0`–`b` (empty ones hidden in the bar) | | |
| Laptop + 1 external | `0`–`5` | `6`–`b` | |
| Laptop + 2 externals | `0`–`3` | `4`–`7` | `8`–`b` |

`sketchybar/plugins/rebalance.sh` runs at SketchyBar startup and whenever a display is plugged in, removed or rearranged. It rewrites only the block between `# BEGIN generated monitor assignments` and `# END generated monitor assignments` at the end of `aerospace.toml`, reloads AeroSpace, and rebuilds the bar. If AeroSpace rejects the new config, the previous file is restored. Keep that block last in the file.

To change the workspace names or count, edit `WORKSPACES` in both `rebalance.sh` and `space_windows.sh`, plus the keybindings and `persistent-workspaces` in `aerospace.toml`.

### Keybindings

| Keys | Action |
|---|---|
| `alt-0` … `alt-9`, `alt-a`, `alt-b` | Switch to workspace |
| `alt-shift-0` … `alt-shift-b` | Move window to workspace |
| `alt-ctrl-h` / `alt-ctrl-l` | Focus monitor left / right |
| `alt-h/j/k/l` | Focus window |
| `alt-shift-h/j/k/l` | Move window |
| `alt-tab` | Previous workspace |

---

## 📝 Micro Editor

`micro/bindings.json` maps `Alt-/` and `Ctrl-_` to toggle comments.

---

## 🌱 Git

`git/ignore` is the global gitignore (git reads `~/.config/git/ignore` by default). It ignores `.claude/settings.local.json` in every repo.

# dotfiles

Personal macOS dotfiles managed with [GNU Stow](https://www.gnu.org/software/stow/). Each tool lives directly at the repository root without an extra `.config/` nesting layer.

## Layout

- **XDG packages** (`starship/starship.toml`, `git/config`, …) are linked to `~/.config/<package>/`.
- **Home packages** (`zsh/.zshrc`, `zsh/.zprofile`) are linked to `~/`.
- **Custom target packages** (`rime/*.custom.yaml`) are linked to their app-specific path (`~/Library/Rime/`).
- **OS-specific scripts** (`os/darwin/defaults.sh`) hold platform preferences outside Stow packages.

## Quick Start (Fresh macOS)

```bash
./bootstrap.sh

# Or pass a local proxy if GitHub requires a VPN without TUN mode
./bootstrap.sh --proxy http://127.0.0.1:<port>
```

`bootstrap.sh` checks GitHub connectivity, installs Xcode CLT, Homebrew + `Brewfile`, standalone `mise`, links all dotfiles via `./install.sh --backup`, installs `mise` runtimes and Yazi packages, and applies `os/darwin/defaults.sh`. Pass `--skip-brew`, `--skip-mise`, `--skip-yazi`, or `--skip-defaults` to skip individual stages.

## Linking Configs Only

Shared Stow flags (`--no-folding`, ignoring `*.example` and `.DS_Store`) are configured in [`.stowrc`](.stowrc). Use `./install.sh` to automatically resolve each package's target directory:

```bash
# Preview changes without modifying $HOME
./install.sh --dry-run

# Link all packages (pass --backup to back up existing conflicting files first)
./install.sh --backup

# Link specific packages
./install.sh git zsh ghostty

# Unlink packages
./install.sh --delete ghostty

# List all managed packages and target paths
./install.sh --list
```

If you prefer calling `stow` directly:

```bash
mkdir -p ~/.config/starship && stow -R -t ~/.config/starship starship
stow -R -t ~ zsh
```

> **Note:** If target files already exist in `$HOME` (not symlinks), pass `--backup` (or remove them) before running `./install.sh`. If a multi-package run fails or is interrupted mid-way, moved backup files are restored automatically while packages already linked remain in place and can be safely re-run.

## Rime on macOS

The Brewfile installs Squirrel. On a new Mac, copy the contents of the [tested Rime Frost revision](https://github.com/gaboolic/rime-frost/tree/b356b525200627201730b0f13f52a6b7a1500193) into `~/Library/Rime/`, preserving any existing `*.custom.yaml` links. Run `./install.sh rime` from this repository and choose **Deploy** from the Squirrel menu. The three patches depend on Frost's dictionaries and Lua scripts.

To change themes, set `style.color_scheme` and `style.color_scheme_dark` under `patch` in [squirrel.custom.yaml](rime/squirrel.custom.yaml), then deploy again. Use `poi` / `poi_dark` (default), `eva` / `eva_dark`, or `macos` / `macos_dark`.

Use [Rime's user data sync](https://github.com/rime/home/wiki/UserGuide#同步用戶資料) to transfer learned vocabulary privately. Keep `sync/`, `*.userdb/`, `build/`, `user.yaml`, and `installation.yaml` out of Git. Back up personal changes to `custom_phrase.txt` separately.

## Local Overrides (`*.local`)

Machine-specific settings and secrets are kept out of version control (ignored via `.gitignore`):

- **Git**: Copy `git/config.local.example` to `~/.config/git/config.local` and fill in your identity, SSH signing key, and credential helper.

## Packages

| Package | Source | Target |
| :--- | :--- | :--- |
| `atuin` | `atuin/config.toml` | `~/.config/atuin/config.toml` |
| `bat` | `bat/config` | `~/.config/bat/config` |
| `fastfetch` | `fastfetch/config.jsonc` | `~/.config/fastfetch/config.jsonc` |
| `fd` | `fd/ignore` | `~/.config/fd/ignore` |
| `ghostty` | `ghostty/config` | `~/.config/ghostty/config` |
| `git` | `git/{config,ignore}` | `~/.config/git/{config,ignore}` |
| `lazydocker` | `lazydocker/config.yml` | `~/.config/lazydocker/config.yml` |
| `lazygit` | `lazygit/config.yml` | `~/.config/lazygit/config.yml` |
| `mise` | `mise/config.toml` | `~/.config/mise/config.toml` |
| `rime` | `rime/*.custom.yaml` | `~/Library/Rime/*.custom.yaml` |
| `ripgrep` | `ripgrep/config` | `~/.config/ripgrep/config` |
| `starship` | `starship/starship.toml` | `~/.config/starship/starship.toml` |
| `tealdeer` | `tealdeer/config.toml` | `~/.config/tealdeer/config.toml` |
| `yazi` | `yazi/{yazi.toml,init.lua,keymap.toml,theme.toml,package.toml}` | `~/.config/yazi/*` |
| `zsh` | `zsh/{.zprofile,.zshrc}` | `~/{.zprofile,.zshrc}` |
| `zsh-abbr` | `zsh-abbr/user-abbreviations` | `~/.config/zsh-abbr/user-abbreviations` |

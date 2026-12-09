<p align="center">
  <picture>
    <source media="(prefers-color-scheme: dark)" srcset="assets/banner-dark.svg">
    <source media="(prefers-color-scheme: light)" srcset="assets/banner-light.svg">
    <img alt="dotfiles: one calm setup for macOS and Linux, in Catppuccin colours" src="assets/banner-dark.svg" width="960">
  </picture>
</p>

# dotfiles

A workflow built piece by piece. Take what you like.

These are the settings I use on a MacBook and on a Linux PC: terminal, shell, prompt, system monitor, editor and Claude Code. The look is Catppuccin Frappé (dark). A Latte (light) variant is planned, not done.

Most tools have their own folder that mirrors the home directory, so you can copy one file or link the whole lot.

> **Linux note:** I moved my Linux PC from Fedora (GNOME) to Omarchy (Arch + Hyprland) in October 2026. The Omarchy and Hyprland configs are not in this repo yet. What is here for Linux was written on Fedora; the GNOME parts are legacy. I have not checked which Linux files still work on Omarchy.

## What is inside

| Tool | Where | Notes |
| --- | --- | --- |
| kitty | `linux/terminals/kitty/.config/kitty/` | Frappé theme file included (written on Fedora) |
| tmux | `linux/terminals/tmux/.config/tmux/tmux.conf` | Sessions and panes |
| zsh + zinit | `linux/shell/zsh/.zshrc` | Syntax highlighting, autosuggestions, fzf tab completion |
| oh-my-posh | `linux/shell/ohmyposh/.config/ohmyposh/` | Minimal prompt (`zen.toml`, `base.json`) |
| fastfetch | `linux/shell/fastfetch/.config/fastfetch/` | System summary with a custom logo and a Claude token-usage line |
| GNOME rice (legacy) | `linux/gnome/` | Fedora + GNOME: dconf dump, GTK CSS, `apply.sh` |
| Alacritty | `macos/terminal/alacritty/.config/alacritty/` | macOS terminal |
| zsh + Powerlevel10k | `macos/terminal/zsh/` | macOS shell and prompt |
| Homebrew | `macos/apps/Brewfile` | Tools, apps and VS Code extensions |
| LinearMouse | `macos/apps/linearmouse/` | Mouse settings on macOS |
| btop | `shared/btop/.config/btop/btop.conf` | Both systems |
| VS Code | `shared/vscode/settings.json` | Both systems |
| Claude Code | `shared/claude-themes/` (linked by the installer), `linux/claude/` (stored here, copy by hand) | 8 colour themes; settings, status line, short `CLAUDE.md` |
| Codex | `linux/codex/config.toml` | Model and appearance only |

## Quick start

```sh
git clone https://github.com/Hat-7380/dotfiles ~/dotfiles
cd ~/dotfiles
less install.sh shared/lib.sh   # read it first
./install.sh --dry-run          # shows what would happen, changes nothing
./install.sh                    # links the config files
```

- **`./install.sh --dry-run`** prints every link and backup it would make. It changes nothing and starts nothing (no downloads, no `sudo`, no package manager).
- **`./install.sh`** (no flags) only links config files, on macOS and on Linux. No `sudo`, no downloads, no package installs, no change of login shell. Anything it replaces is backed up first.
- **`./install.sh --all`** adds the heavy steps. It first prints what it is about to do and asks `Continue? [y/N]` (it needs a terminal; with no terminal it stops before changing anything). Each step then asks again.
  - macOS: Homebrew (if missing), `brew bundle`, Oh My Zsh, Powerlevel10k and plugins. Installer scripts are downloaded to a temp file first; the URL, size and sha256 are shown, and you are asked only after that, so you can read the file before it runs.
  - Linux: runs `linux/install.sh --packages --set-shell --tools`: system packages with `sudo`, `chsh` to zsh, and downloads (oh-my-posh, lazygit, the Nerd Font). The package manager asks for its own confirmation too.
- Unknown flags are refused (`unknown option: X`, exit 2). There is no `--yes`; the questions are always asked.
- `DOTFILES_DRY_RUN=1 ./install.sh` is the same as `--dry-run` (the variable can only turn dry-run on; values other than 0 or 1 are refused). `DOTFILES_BACKUP=<folder>` moves the backup folder. Do not run the installers with `sudo`: they refuse to start as root (override: `DOTFILES_ALLOW_ROOT=1`).
- Other installers take `--dry-run` too: `macos/install.sh`, `linux/install.sh`, `linux/dev-setup.sh`, `linux/gnome/apply.sh`. See `linux/README.md` for the Linux flags (`--packages`, `--set-shell`, `--tools`).

**Omarchy and Arch.** Omarchy ships its own zsh, kitty and shell setup, so on Omarchy the installer never runs `chsh`, and it skips system packages unless you add `--force-omarchy`. It still links config files (`~/.bashrc`, `~/.zshrc`, kitty and VS Code settings), because every replaced file is backed up first; on Omarchy the installer says so before the first link and asks `[y/N]` when it has a terminal. Omarchy is detected conservatively (the `~/.local/share/omarchy` folder, an `omarchy*` command, or the name in `/etc/os-release`); plain Arch is not treated as Omarchy. If detection misses, read `linux/install.sh` before running with flags.

## What the installers do to your files

- Config files are linked, not copied. Edit them in the repo and the change is live.
- Every installer moves an existing file to `~/.dotfiles-backup/<timestamp>/` before linking. The backup mirrors the original path, so `~/.config/kitty/kitty.conf` goes to `~/.dotfiles-backup/<timestamp>/.config/kitty/kitty.conf`. The backup folders are mode 700. If a name is already taken, `.1`, `.2` and so on are added: nothing is overwritten or deleted, and links are never made with `ln -f`. To undo, move the file back and remove the link.
- Running an installer again is safe: links that are already right are skipped and nothing new is backed up.
- Your backups may contain old dotfiles with keys in them. Never commit or share `~/.dotfiles-backup/`.
- Keep machine-specific settings and tokens in `~/.zshrc.local` or a password manager, never in this repo.

## Review before you run

This is one person's setup, not a product. Read these first: `install.sh`, `shared/lib.sh`, `macos/install.sh`, `linux/install.sh`, `linux/dev-setup.sh` (Fedora only; with `--packages` it adds the Microsoft VS Code repo and key with `sudo`, with `--tools` it runs the rustup and uv installers) and `linux/gnome/apply.sh` (rewrites dconf and gsettings after asking; a failure part-way leaves settings half-applied). The opt-in steps download and run installers from the internet (oh-my-posh, Homebrew, Oh My Zsh, rustup, uv). They are saved to a temp file first and run only after you answer yes, but the scripts themselves are not pinned to a checksum, so read what you are about to run.

How well this is tested: the installers were run with macOS `/bin/bash` 3.2 against throwaway home folders: dry-run, real linking, backups, re-runs, and the failure paths. The Linux package, `chsh`, download and GNOME steps were only run with fake `sudo`, package-manager, `curl` and `gsettings` commands on a Mac, never on a real Linux or Omarchy machine, and not with bash 5. Try it in a throwaway VM or container before your real machine.

## Structure

```text
dotfiles/
├── install.sh          entry point, picks macOS or Linux
├── docs/               SHORTCUTS.md, images/
├── shared/             both systems: lib.sh, bash, btop, claude-themes, vscode
├── macos/              install.sh, apps/ (Brewfile, LinearMouse), terminal/ (Alacritty, zsh)
├── linux/              install.sh, dev-setup.sh, terminals/ (kitty, tmux), shell/ (zsh, oh-my-posh, fastfetch),
│                       claude/, codex/, git/, packages/, gnome/ (legacy)
└── wallpapers/         README only
```

## Credits

Colours by [Catppuccin](https://github.com/catppuccin/catppuccin). Built on kitty, tmux, zsh, zinit, Oh My Zsh, Powerlevel10k, oh-my-posh, fastfetch, btop, Alacritty, LinearMouse and JetBrainsMono Nerd Font. Third-party files keep their own licences; see `THIRD_PARTY_NOTICES.md`.

## Licence

MIT, see `LICENSE`. It covers my own files only.

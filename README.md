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
./install.sh
```

There is no dry-run mode yet. On macOS, `./install.sh --all` also installs Homebrew apps, Oh My Zsh, Powerlevel10k and shell plugins. On Linux, `./install.sh` already installs packages with `sudo` (dnf, apt, pacman or brew; `pacman --noconfirm` on Arch), may change your login shell, and downloads tools from the internet. Do not run it on Arch or Omarchy without reading `linux/install.sh`: it can clash with the system's own zsh, kitty and Hyprland defaults.

## What the installers do to your files

- Config files are linked, not copied. Edit them in the repo and the change is live.
- `install.sh` and `shared/lib.sh` move an existing file to `~/.dotfiles-backup/<timestamp>/` before linking. `linux/install.sh` makes timestamped `.bak` files next to the original. `linux/dev-setup.sh` and `linux/gnome/apply.sh` replace files **without a backup**.
- Your backups may contain old dotfiles with keys in them. Never commit or share `~/.dotfiles-backup/`.
- Keep machine-specific settings and tokens in `~/.zshrc.local` or a password manager, never in this repo.

## Review before you run

This is one person's setup, not a product. Read these first: `install.sh`, `shared/lib.sh`, `macos/install.sh`, `linux/install.sh`, `linux/dev-setup.sh` (Fedora only; adds the Microsoft VS Code repo and key with `sudo`; installs Rust and uv with `curl | sh`) and `linux/gnome/apply.sh` (rewrites dconf and gsettings; a failure part-way leaves settings half-applied). Other steps download and run installers from the internet (oh-my-posh, Homebrew, Oh My Zsh). Try it in a throwaway VM or container before your real machine.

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

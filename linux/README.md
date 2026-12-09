# 🐧 Linux

My Fedora setup: **kitty** + Catppuccin Frappé + JetBrainsMono Nerd Font, **zsh** with zinit plugins, and the **oh-my-posh** `zen` prompt.

| Tool | Config |
|------|--------|
| kitty (90% opacity, beam cursor with trail, round powerline tabs) | [`kitty/`](terminals/kitty/.config/kitty/) |
| zsh + [zinit](https://github.com/zdharma-continuum/zinit): syntax highlighting, completions, autosuggestions, fzf-tab | [`zsh/.zshrc`](shell/zsh/.zshrc) |
| [oh-my-posh](https://ohmyposh.dev) `zen` prompt | [`ohmyposh/`](shell/ohmyposh/.config/ohmyposh/zen.toml) |
| `fzf` + `zoxide` | loaded in `.zshrc` |
| CLI tools: `eza`, `bat`, `fd`, `ripgrep`, `btop`, `lazygit`, `git-delta`, `tealdeer`, `neovim`, `tmux` | installed by `install.sh`; aliases (`ls`, `ll`, `la`, `lt`, `lg`, `top`, `cat`) in `.zshrc` |

## Install

```bash
git clone https://github.com/Hat-7380/dotfiles.git ~/dotfiles
cd ~/dotfiles/linux
./install.sh --dry-run     # look first, nothing is changed
./install.sh               # link the configs
```

By default it only symlinks the configs (kitty, zsh, oh-my-posh). It uses no `sudo` and no network. Anything it replaces is moved to `~/.dotfiles-backup/<timestamp>/` (same sub-path as the original), never deleted, so it is safe to re-run. Open a new kitty window afterwards; the first launch downloads the zsh plugins.

The rest is opt-in. Each step prints what it will do and asks before it installs or runs anything. For `--tools`, the files are first downloaded to a temp folder (the oh-my-posh script, the lazygit release info and archive, the font zip), shown with their checksums, and only then do you get the question; nothing is installed or run before you answer yes:

| Flag | What it does |
|------|--------------|
| `--packages` | Installs the system packages with `dnf`, `apt`, `pacman` or `brew` (sudo; the package manager asks again) |
| `--tools` | Downloads oh-my-posh, lazygit (checked against the release checksums) and the JetBrainsMono Nerd Font. Installer scripts are saved to a temp file first, with the URL and checksum shown |
| `--set-shell` | Makes zsh your login shell with `chsh` |
| `--force-omarchy` | Allows `--packages` on Omarchy (`--set-shell` is still refused there) |
| `--dry-run` | Shows everything above without doing it |

The root `./install.sh --all` runs this script with `--packages --set-shell --tools` after asking `Continue? [y/N]`. These steps were only tested with fake `sudo`, package-manager and `curl` commands, not on a real Linux machine.

Omarchy: it ships its own zsh and kitty setup. On Omarchy `--set-shell` is refused, and `--packages` only runs with `--force-omarchy`. Linking still works, and the replaced files are backed up first.

> This uses `linux/shell/zsh/.zshrc`, not the macOS Powerlevel10k one in `macos/terminal/zsh/`. Use `./install.sh` from the repo root; it picks the Linux installer for you, so you do not need to run this one by hand.

## Dev tools (optional)

```bash
./dev-setup.sh --dry-run
./dev-setup.sh --all
```

Without flags it only links my VS Code settings. `--packages` installs Python (pip, pipx), Go, gcc/make/cmake and VS Code from the Microsoft repo with `sudo dnf` (Fedora only; every sudo step is printed first and the Microsoft key fingerprint is shown before it is imported). `--extensions` installs my VS Code extensions, and `--tools` downloads the Rust (rustup) and [uv](https://docs.astral.sh/uv/) installers, saving each to a temp file first. The prompt shows the Python, Node, Go and Rust version when you're inside a matching project.

## GNOME rice (optional)

```bash
./gnome/apply.sh --dry-run
./gnome/apply.sh
```

Catppuccin Frappé across the desktop: dark mode, adw-gtk3, Papirus icons, purple accent, recolored GTK3/GTK4 apps, Blur my Shell, a tuned Nautilus (list view, tree sidebar, detailed dates, thumbnails, kitty as terminal) and a matching fastfetch. It needs a running GNOME session. Your current settings are saved first (private file in `~/Documents/rice-backup/`; the script stops if the dump is empty), old files are backed up, and it asks before it changes any setting. Nautilus is only restarted with `--restart-nautilus`, because that closes open file windows.

## Shortcuts

| Keys | Action |
|---|---|
| `Ctrl+C` / `Ctrl+V` | Copy (or interrupt) / paste |
| `Ctrl+Shift` `+` / `-` / `Backspace` | Font bigger / smaller / reset |
| `Ctrl+Shift+O` / `Ctrl+Shift+P` | Opacity up / down |
| `Ctrl+P` / `Ctrl+N` | Search shell history back / forward |

## Backup of the Fedora setup (Oct 2026)

Extra folders saved before moving to Omarchy:

- `linux/terminals/tmux`, `linux/git`: tmux config and git identity
- `linux/gnome`: GTK 3/4 files and a full `dconf-full.ini` (restore: `dconf load / < dconf-full.ini`)
- `linux/claude`, `linux/codex`: Claude Code and Codex settings, no logins or history
- `linux/packages`: the short list of tools, flatpaks and fonts I actually use

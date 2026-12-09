#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Linux installer: kitty + Catppuccin Frappe, zsh (zinit plugins),
#  oh-my-posh "zen" prompt, JetBrainsMono Nerd Font, fzf, zoxide.
#
#  By default it only LINKS the config files (no sudo, no network).
#  Everything else is opt-in, printed first, and asks before it runs.
#  Old files are moved to ~/.dotfiles-backup/<timestamp>/ (same sub-path),
#  never overwritten or deleted. Safe to re-run.
#
#  Usage:
#    ./install.sh --dry-run        show what would happen, change nothing
#    ./install.sh                  link configs only
#    ./install.sh --packages       also install system packages (sudo; asks first)
#    ./install.sh --tools          also download oh-my-posh, lazygit and the font (asks first)
#    ./install.sh --set-shell      also make zsh your login shell (chsh; asks first)
#    ./install.sh --force-omarchy  allow --packages on Omarchy (never chsh there)
#    ./install.sh --help
#
#  Touches: ~/.config/kitty, ~/.config/ohmyposh, ~/.zshrc (links);
#           with flags: system packages, ~/.local/bin, ~/.local/share/fonts, login shell.
#  Undo:    move the files from ~/.dotfiles-backup/<timestamp>/ back to $HOME,
#           and remove the links this script made.
# ─────────────────────────────────────────────────────────────
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DOTFILES
# shellcheck source=../shared/lib.sh
source "$DOTFILES/shared/lib.sh"

# A new installer with an old lib.sh would do real changes in "dry-run": refuse.
if ! type is_dry >/dev/null 2>&1 || ! type summary >/dev/null 2>&1; then
  echo "shared/lib.sh is too old (no dry-run support). Update the files together." >&2
  exit 1
fi

if ! type is_omarchy >/dev/null 2>&1; then
  echo "shared/lib.sh is too old (no Omarchy check). Update the files together." >&2
  exit 1
fi

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

  -n, --dry-run       show what would happen, change nothing
      --packages      install system packages (uses sudo; prints the command, asks first)
      --tools         download oh-my-posh, lazygit and the Nerd Font (shows each URL, asks first)
      --set-shell     make zsh your login shell with chsh (asks first; refused on Omarchy)
      --force-omarchy allow --packages on Omarchy (chsh is still refused)
  -h, --help          show this help

Without options it only links config files. Old files are moved to
~/.dotfiles-backup/<timestamp>/ and never deleted.
EOF
}

# ── options ──────────────────────────────────────────────────
DRY=0; PACKAGES=0; TOOLS=0; SETSHELL=0; FORCE_OMARCHY=0
for arg in "$@"; do
  case "$arg" in
    -n|--dry-run)    DRY=1 ;;
    --packages)      PACKAGES=1 ;;
    --tools)         TOOLS=1 ;;
    --set-shell)     SETSHELL=1 ;;
    --force-omarchy) FORCE_OMARCHY=1 ;;
    -h|--help)       usage; exit 0 ;;
    *)
      err "unknown option: $arg"
      echo "  Try: ./install.sh --help" >&2
      exit 2
      ;;
  esac
done

# A dry-run request from the caller (../install.sh) is always honoured.
if [[ "${DOTFILES_DRY_RUN:-0}" == "1" ]]; then DRY=1; fi
DOTFILES_DRY_RUN="$DRY"
export DOTFILES_DRY_RUN
# --force-omarchy comes only from the flag, never from the environment (lib.sh reads this).
DOTFILES_FORCE_OMARCHY="$FORCE_OMARCHY"
export DOTFILES_FORCE_OMARCHY

FAILED=0
WORK=""
SCRIPT_PATH=""

# _fail: count a failed step (this script's exit code, and the shared summary)
_fail() { FAILED=$((FAILED+1)); _stat failed; }

# Started by ../install.sh (DOTFILES_STATS is set): the parent prints one summary.
STANDALONE=0
if [[ -z "$DOTFILES_STATS" ]]; then STANDALONE=1; fi

cleanup() { if [[ -n "$WORK" ]]; then rm -rf "$WORK"; fi; }
trap cleanup EXIT

# ── small helpers ────────────────────────────────────────────

# ask <question>: true only if the user types y/yes on a terminal
ask() {
  local reply=""
  if [[ ! -t 0 ]]; then
    warn "no terminal to ask on, so this is skipped: $1"
    return 1
  fi
  printf '  %s [y/N] ' "$1"
  read -r reply || reply=""
  case "$reply" in y|Y|yes|YES|Yes) return 0 ;; *) return 1 ;; esac
}

# have_tty <what>: steps that ask need a terminal. Check BEFORE downloading anything.
have_tty() {
  if [[ -t 0 ]]; then return 0; fi
  warn "no terminal to ask on, so this is skipped: $1"
  return 1
}

workdir() {
  if [[ -z "$WORK" ]]; then
    WORK="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-linux.XXXXXX")" || die "cannot create a temporary folder"
  fi
}

sha256_of() {
  if command -v sha256sum >/dev/null 2>&1; then sha256sum "$1" | awk '{print $1}'
  elif command -v shasum >/dev/null 2>&1; then shasum -a 256 "$1" | awk '{print $1}'
  else return 1
  fi
}

# fetch <url> <file>: https only (also after redirects), fails on HTTP errors
fetch() {
  curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 -o "$2" "$1"
}

# fetch_script <name> <url>: saves an installer script in the temp folder, shows
# where it came from and its checksum, then asks. Sets SCRIPT_PATH. True only on yes.
fetch_script() {
  local name="$1" url="$2" sum="unknown"
  workdir
  SCRIPT_PATH="$WORK/$name"
  info "source: $url"
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl not found, cannot download $name"; _fail; return 1
  fi
  if ! fetch "$url" "$SCRIPT_PATH"; then
    warn "download failed: $url"; _fail; return 1
  fi
  sum="$(sha256_of "$SCRIPT_PATH" 2>/dev/null || echo unknown)"
  info "saved to $SCRIPT_PATH (sha256 $sum)"
  info "you can read it now in another terminal before you answer"
  ask "Run this downloaded script?"
}

# ── 1. system packages (opt-in) ──────────────────────────────
P_DNF="kitty zsh git fzf zoxide curl unzip fontconfig eza fd-find btop git-delta tealdeer neovim bat ripgrep tmux"
P_APT="kitty zsh git fzf zoxide curl unzip fontconfig fd-find btop git-delta neovim bat ripgrep tmux"
P_PAC="kitty zsh git fzf zoxide curl unzip fontconfig eza fd btop git-delta tealdeer neovim bat ripgrep tmux lazygit"
P_BREW="zsh git fzf zoxide curl eza fd btop git-delta tealdeer neovim bat ripgrep tmux lazygit"

install_packages() {
  local SUDO="" c1="" c2="" mgr=""
  bold "📦 System packages"

  # One guard for everything: on Omarchy this stops here unless --force-omarchy was given.
  if ! allow_packages; then
    echo
    return 0
  fi

  if   is_arch && command -v pacman >/dev/null 2>&1; then mgr=pacman
  elif command -v dnf    >/dev/null 2>&1; then mgr=dnf
  elif command -v apt    >/dev/null 2>&1; then mgr=apt
  elif command -v pacman >/dev/null 2>&1; then mgr=pacman
  elif command -v brew   >/dev/null 2>&1; then mgr=brew
  fi
  if [[ -z "$mgr" ]]; then
    err "no supported package manager (dnf, apt, pacman, brew). Install kitty zsh git fzf zoxide by hand."
    _fail
    echo
    return 0
  fi

  if [[ "$mgr" != "brew" ]]; then
    if [[ "$(id -u)" != "0" ]]; then SUDO="sudo "; fi
    if ! is_dry && [[ -n "$SUDO" ]] && ! command -v sudo >/dev/null 2>&1; then
      err "sudo not found and you are not root, cannot install packages"
      _fail
      echo
      return 0
    fi
  fi

  case "$mgr" in
    dnf)    c1="${SUDO}dnf install $P_DNF" ;;
    apt)    c1="${SUDO}apt update"; c2="${SUDO}apt install $P_APT" ;;
    pacman) c1="${SUDO}pacman -S --needed $P_PAC" ;;
    brew)   c1="brew install --cask kitty"; c2="brew install $P_BREW" ;;
  esac

  info "package manager: $mgr. The command(s) would be:"
  info "  $c1"
  if [[ -n "$c2" ]]; then info "  $c2"; fi
  info "the package manager will show its own list and ask again"

  if is_dry; then
    dry "would run the command(s) above (not run in dry-run)"
    echo
    return 0
  fi
  if ! have_tty "system packages" || ! ask "Run the command(s) above?"; then
    info "packages skipped"
    echo
    return 0
  fi

  # ${SUDO} is empty or "sudo " on purpose: it must split into words here.
  case "$mgr" in
    dnf)    ${SUDO}dnf install $P_DNF || { warn "dnf failed"; _fail; } ;;
    apt)    { ${SUDO}apt update && ${SUDO}apt install $P_APT; } || { warn "apt failed"; _fail; } ;;
    pacman) ${SUDO}pacman -S --needed $P_PAC || { warn "pacman failed"; _fail; } ;;
    brew)   { brew install --cask kitty && brew install $P_BREW; } || { warn "brew failed"; _fail; } ;;
  esac
  echo
}

# ── 2. downloads (opt-in) ────────────────────────────────────
install_ohmyposh() {
  local url="https://ohmyposh.dev/install.sh"
  if command -v oh-my-posh >/dev/null 2>&1 || [[ -e "$HOME/.local/bin/oh-my-posh" || -L "$HOME/.local/bin/oh-my-posh" ]]; then
    ok "oh-my-posh (already installed)"
    return 0
  fi
  info "oh-my-posh: installer script from $url, installs to ~/.local/bin"
  if is_dry; then
    dry "would download it to a temp file, show its checksum, ask, then run: bash <file> -d ~/.local/bin"
    return 0
  fi
  if fetch_script "install-ohmyposh.sh" "$url"; then
    # the prompt can take a while: look again, it may have been installed in the meantime
    if command -v oh-my-posh >/dev/null 2>&1 || [[ -e "$HOME/.local/bin/oh-my-posh" || -L "$HOME/.local/bin/oh-my-posh" ]]; then
      warn "oh-my-posh appeared while you were answering, left untouched"
      return 0
    fi
    mkdir -p "$HOME/.local/bin"
    bash "$SCRIPT_PATH" -d "$HOME/.local/bin" || { warn "oh-my-posh installer failed"; _fail; }
  else
    info "oh-my-posh skipped"
  fi
}

install_lazygit() {
  local api="https://api.github.com/repos/jesseduffield/lazygit/releases/latest"
  local arch ver base name url sums expected got json
  if command -v lazygit >/dev/null 2>&1 || [[ -e "$HOME/.local/bin/lazygit" || -L "$HOME/.local/bin/lazygit" ]]; then
    ok "lazygit (already installed)"
    return 0
  fi
  if [[ "$(uname -s)" != "Linux" ]]; then
    info "lazygit: the release download is for Linux only, skipped"
    return 0
  fi
  case "$(uname -m)" in
    x86_64)        arch="x86_64" ;;
    aarch64|arm64) arch="arm64" ;;
    *) warn "lazygit: no download for $(uname -m), skipped"; return 0 ;;
  esac
  info "lazygit: latest release from github.com/jesseduffield/lazygit, checked against the release checksums.txt"
  if is_dry; then
    dry "would ask the GitHub API for the latest version ($api), download the tarball and checksums.txt, verify sha256, install to ~/.local/bin/lazygit"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1; then warn "curl not found, lazygit skipped"; _fail; return 0; fi
  workdir
  json="$WORK/lazygit-release.json"
  if ! fetch "$api" "$json" || [[ ! -s "$json" ]]; then warn "could not read $api"; _fail; return 0; fi
  ver="$(sed -n 's/.*"tag_name": *"v\{0,1\}\([0-9][0-9.]*\)".*/\1/p' "$json" | head -n 1)"
  case "$ver" in
    [0-9]*.[0-9]*.[0-9]*) ;;
    *) warn "could not read a lazygit version from the GitHub answer, skipped"; _fail; return 0 ;;
  esac
  base="https://github.com/jesseduffield/lazygit/releases/download/v$ver"
  name="lazygit_${ver}_linux_${arch}.tar.gz"
  url="$base/$name"
  sums="$base/checksums.txt"
  info "version $ver"
  info "download: $url"
  info "checksums: $sums"
  if ! ask "Download and install lazygit $ver to ~/.local/bin?"; then info "lazygit skipped"; return 0; fi
  if ! fetch "$url" "$WORK/$name" || ! fetch "$sums" "$WORK/checksums.txt"; then
    warn "lazygit download failed"; _fail; return 0
  fi
  expected="$(awk -v f="$name" '$2 == f { print $1 }' "$WORK/checksums.txt" | head -n 1)"
  got="$(sha256_of "$WORK/$name" 2>/dev/null || true)"
  if [[ -z "$expected" || -z "$got" || "$expected" != "$got" ]]; then
    err "lazygit checksum did not match (expected '${expected:-none}', got '${got:-none}'), not installed"
    _fail
    return 0
  fi
  ok "checksum matches ($got)"
  # The prompt and the download took a while: look again, nothing may be overwritten.
  if [[ -e "$HOME/.local/bin/lazygit" || -L "$HOME/.local/bin/lazygit" ]]; then
    warn "~/.local/bin/lazygit appeared while you were answering, left untouched"
    return 0
  fi
  mkdir -p "$WORK/lg" "$HOME/.local/bin"
  if tar -xzf "$WORK/$name" -C "$WORK/lg" lazygit && install -m 755 "$WORK/lg/lazygit" "$HOME/.local/bin/lazygit"; then
    ok "lazygit $ver → ~/.local/bin/lazygit"
  else
    warn "could not unpack or install lazygit"; _fail
  fi
}

install_font() {
  local fonts url sumurl fdir zip expected got
  url="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/JetBrainsMono.zip"
  sumurl="https://github.com/ryanoasis/nerd-fonts/releases/latest/download/SHA-256.txt"
  fdir="$HOME/.local/share/fonts/JetBrainsMonoNerd"

  info "font: JetBrainsMono Nerd Font from $url"
  if is_dry; then
    # fc-list can create a cache folder, so dry-run does not start it
    dry "would skip this if the font is already installed (checked with fc-list); otherwise download the zip to a temp file, verify it against $sumurl if available, ask, unpack into $fdir (existing files are kept), run fc-cache"
    return 0
  fi
  if ! command -v fc-list >/dev/null 2>&1; then
    warn "fc-list not found (package: fontconfig), font step skipped. Run with --packages first, or install fontconfig."
    return 0
  fi
  fonts="$(fc-list 2>/dev/null || true)"
  if grep -qi "JetBrainsMono Nerd Font" <<<"$fonts"; then
    ok "JetBrainsMono Nerd Font (already installed)"
    return 0
  fi
  if ! command -v curl >/dev/null 2>&1 || ! command -v unzip >/dev/null 2>&1; then
    warn "curl and unzip are needed for the font, skipped"; _fail; return 0
  fi
  workdir
  zip="$WORK/JetBrainsMono.zip"
  if ! fetch "$url" "$zip"; then warn "font download failed"; _fail; return 0; fi
  got="$(sha256_of "$zip" 2>/dev/null || echo unknown)"
  if fetch "$sumurl" "$WORK/SHA-256.txt" 2>/dev/null; then
    expected="$(awk '$2 == "JetBrainsMono.zip" || $2 == "*JetBrainsMono.zip" { print $1 }' "$WORK/SHA-256.txt" | head -n 1)"
    if [[ -n "$expected" && "$expected" != "$got" ]]; then
      err "font checksum did not match (expected $expected, got $got), not installed"
      _fail
      return 0
    fi
    if [[ -n "$expected" ]]; then ok "checksum matches ($got)"; else warn "no checksum line for the font, sha256 is $got"; fi
  else
    warn "no checksum file available, sha256 is $got"
  fi
  if ! ask "Unpack the font into $fdir?"; then info "font skipped"; return 0; fi
  mkdir -p "$fdir"
  # -n: never overwrite a file that is already there
  if unzip -nq "$zip" -d "$fdir"; then
    if command -v fc-cache >/dev/null 2>&1; then fc-cache -f "$fdir" || warn "fc-cache failed"; fi
    ok "font installed"
  else
    warn "could not unpack the font"; _fail
  fi
}

install_tools() {
  bold "⬇️  Downloads (oh-my-posh, lazygit, Nerd Font)"
  if ! is_dry && ! have_tty "downloads (nothing was downloaded)"; then echo; return 0; fi
  install_ohmyposh
  install_lazygit
  install_font
  echo
}

# ── 3. config links (always) ─────────────────────────────────
link_configs() {
  bold "🔗 Linking Linux configs"
  if is_omarchy; then
    warn "Omarchy detected: these links replace Omarchy's own kitty and zsh files."
    warn "Each replaced file is moved to $DOTFILES_BACKUP first; move it back to undo."
  fi
  link linux/terminals/kitty/.config/kitty/kitty.conf          "$HOME/.config/kitty/kitty.conf"
  link linux/terminals/kitty/.config/kitty/current-theme.conf  "$HOME/.config/kitty/current-theme.conf"
  link linux/shell/ohmyposh/.config/ohmyposh/zen.toml          "$HOME/.config/ohmyposh/zen.toml"
  link linux/shell/zsh/.zshrc                                  "$HOME/.zshrc"
  echo
}

# ── 4. login shell (opt-in) ──────────────────────────────────
set_shell() {
  local zsh_path current="${SHELL:-}"
  bold "🐚 Login shell"
  if ! allow_chsh; then
    warn "(--force-omarchy does not change this; change your shell yourself if you want to)"
    echo
    return 0
  fi
  if [[ "${current##*/}" == "zsh" ]]; then ok "zsh is already your login shell"; echo; return 0; fi
  zsh_path="$(command -v zsh 2>/dev/null || true)"
  if [[ -z "$zsh_path" ]]; then
    warn "zsh is not installed yet (--packages installs it), skipped"
    echo
    return 0
  fi
  if ! grep -qx "$zsh_path" /etc/shells 2>/dev/null; then
    warn "$zsh_path is not listed in /etc/shells; chsh would refuse. Add it first (needs root), then re-run."
    echo
    return 0
  fi
  info "the command would be: chsh -s $zsh_path"
  if is_dry; then
    dry "would run it after asking (not run in dry-run)"
  elif ask "Change your login shell to $zsh_path?"; then
    chsh -s "$zsh_path" || { warn "chsh failed; run it yourself: chsh -s $zsh_path"; _fail; }
  else
    info "login shell not changed"
  fi
  echo
}

main() {
  local rc=0 cur="${SHELL:-}" zp
  echo
  bold "✨ Linux dotfiles: $DOTFILES"
  if is_dry; then warn "dry-run: nothing will be changed or started"; fi
  echo

  if [[ "$PACKAGES" == "1" ]]; then install_packages; fi
  if [[ "$TOOLS" == "1" ]];    then install_tools; fi
  link_configs
  if [[ "$SETSHELL" == "1" ]]; then
    set_shell
  elif [[ "${cur##*/}" != "zsh" ]] && ! is_omarchy; then
    zp="$(command -v zsh 2>/dev/null || true)"
    if [[ -n "$zp" ]]; then info "to make zsh your login shell later: chsh -s $zp   (or run with --set-shell)"; fi
  fi

  if [[ "$FAILED" -gt 0 ]]; then rc=1; fi
  if [[ "$STANDALONE" == "1" ]]; then
    summary || rc=1
    echo
    if [[ "$PACKAGES$TOOLS$SETSHELL" == "000" ]]; then
      info "only config links were handled. Opt-in extras: --packages, --tools, --set-shell"
    fi
    if [[ "$rc" != "0" ]]; then
      err "finished with problems"
    elif is_dry; then
      bold "👀 Dry-run finished, nothing was changed."
    else
      bold "🎉 Done! Open a new kitty window. The first launch downloads the zsh plugins."
    fi
    echo
  fi
  return "$rc"
}

main

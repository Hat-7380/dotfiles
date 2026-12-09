#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  macOS part of the installer. Run it through ../install.sh, or on its own.
#
#  Links the macOS configs. Old files are moved to
#  ~/.dotfiles-backup/<timestamp>/ first, never deleted or overwritten.
#
#  Usage:
#    macos/install.sh --dry-run   show what would happen, change nothing
#    macos/install.sh             link configs only
#    macos/install.sh --all       also install Homebrew and its apps, Oh My Zsh,
#                                 Powerlevel10k, plugins and themes.
#                                 Every step is shown first and asks "[y/N]".
#    macos/install.sh --help
#
#  Undo: move the files back from ~/.dotfiles-backup/<timestamp>/.
#  Software installed with --all is removed with brew uninstall / the Oh My Zsh uninstaller.
# ─────────────────────────────────────────────────────────────
set -euo pipefail

DOTFILES="$(cd -P "$(dirname "${BASH_SOURCE[0]}")/.." && pwd -P)"
export DOTFILES
# shellcheck source=../shared/lib.sh
source "$DOTFILES/shared/lib.sh"

usage() {
  cat <<'EOF'
Usage: macos/install.sh [options]

  -n, --dry-run   show what would happen, change nothing
      --all       also install Homebrew apps, Oh My Zsh, Powerlevel10k, plugins and
                  themes (every step is shown first and asks before it runs)
  -h, --help      show this help

Without options it only links config files.
EOF
}

ALL=0
for arg in "$@"; do
  case "$arg" in
    --all)        ALL=1 ;;
    -n|--dry-run) DOTFILES_DRY_RUN=1 ;;
    -h|--help)    usage; exit 0 ;;
    *)
      err "unknown option: $arg"
      echo "  Try: macos/install.sh --help" >&2
      exit 2
      ;;
  esac
done
export DOTFILES_DRY_RUN="${DOTFILES_DRY_RUN:-0}"

# Standalone run: this script prints its own summary. Started by ../install.sh
# (DOTFILES_STATS is set): the parent adds everything up.
STANDALONE=0
if [[ -z "$DOTFILES_STATS" ]]; then STANDALONE=1; fi

# Temp folder for downloaded installers, created only when needed.
WORK=""
cleanup() {
  if [[ -n "$WORK" && -d "$WORK" ]]; then
    rm -f "$WORK/homebrew-install.sh" "$WORK/ohmyzsh-install.sh"
    rmdir "$WORK" 2>/dev/null || true
  fi
}
trap cleanup EXIT

# fetch_and_ask <url> <file name> <question>
# Downloads the installer into $WORK (nothing is run), shows where it is, its size and
# its sha256, and only then asks. So you can read the file before you answer.
# Returns 0 only on an explicit yes; 1 = not confirmed or no terminal; 2 = download failed.
fetch_and_ask() {
  local url="$1" name="$2" question="$3" tmp sum="unknown"
  if [[ ! -t 0 ]]; then
    warn "no terminal to ask on, so this is skipped: $question"
    return 1
  fi
  if ! command -v curl >/dev/null 2>&1; then
    warn "curl not found, cannot download $url"
    return 2
  fi
  if [[ -z "$WORK" ]]; then
    tmp="${TMPDIR:-/tmp}"; tmp="${tmp%/}"
    WORK="$(mktemp -d "$tmp/dotfiles-macos.XXXXXX")" || { WORK=""; warn "cannot create a temporary folder"; return 2; }
  fi
  if ! curl -fsSL --proto '=https' --proto-redir '=https' --tlsv1.2 -o "$WORK/$name" "$url"; then
    warn "download failed: $url"
    return 2
  fi
  if command -v shasum >/dev/null 2>&1; then sum="$(shasum -a 256 "$WORK/$name" | awk '{print $1}')"; fi
  info "saved to $WORK/$name ($(wc -c < "$WORK/$name" | tr -d ' ') bytes, sha256 $sum)"
  info "nothing has been run yet: you can read the file in another terminal before you answer"
  confirm_yn "$question"
}

# Prints the path of an installed Homebrew (Apple silicon, then Intel, then PATH), or fails.
find_brew() {
  local b
  for b in /opt/homebrew/bin/brew /usr/local/bin/brew; do
    if [[ -x "$b" ]]; then printf '%s\n' "$b"; return 0; fi
  done
  command -v brew
}

BREW_BIN=""   # set by step_homebrew; the brew bundle step calls it by full path

step_homebrew() {
  local brew url="https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh" rc=0
  if brew="$(find_brew 2>/dev/null)"; then
    ok "Homebrew ($brew, already installed)"
    _stat skipped
  elif is_dry; then
    dry "would download $url to a temp file, show its size and sha256, ask, and only then run it to install Homebrew (it asks for your password itself)"
    return 0
  else
    info "Homebrew is not installed. Installer: $url"
    fetch_and_ask "$url" homebrew-install.sh "Run the downloaded Homebrew installer?" || rc=$?
    if [[ "$rc" == "2" ]]; then _stat failed; return 1; fi
    if [[ "$rc" != "0" ]]; then warn "Homebrew skipped"; _stat skipped; return 1; fi
    /bin/bash "$WORK/homebrew-install.sh" || { warn "the Homebrew installer failed"; _stat failed; return 1; }
    if ! brew="$(find_brew 2>/dev/null)"; then
      warn "Homebrew still not found after the installer"; _stat failed; return 1
    fi
  fi
  BREW_BIN="$brew"
  if is_dry; then return 0; fi
  # Make brew usable in this script (works for /opt/homebrew and /usr/local)
  eval "$("$brew" shellenv)"
  return 0
}

step_bundle() {
  local brewfile="$DOTFILES/macos/apps/Brewfile"
  if [[ ! -f "$brewfile" ]]; then warn "no Brewfile at macos/apps/Brewfile, skipped"; _stat skipped; return 0; fi
  if is_dry; then
    dry "would run: brew bundle --file=$brewfile (installs the apps listed in it)"
    return 0
  fi
  if [[ -z "$BREW_BIN" ]]; then warn "brew not available, skipping brew bundle"; _stat skipped; return 0; fi
  info "brew bundle will install everything listed in macos/apps/Brewfile ($(grep -c -E '^(brew|cask|mas|tap|vscode) ' "$brewfile" || true) entries)"
  if ! confirm_yn "Run brew bundle?"; then warn "brew bundle skipped"; _stat skipped; return 0; fi
  "$BREW_BIN" bundle --file="$brewfile" || { warn "brew bundle reported problems"; _stat failed; }
}

step_ohmyzsh() {
  local url="https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh" rc=0
  if [[ -d "$HOME/.oh-my-zsh" ]]; then ok "Oh My Zsh (already installed)"; _stat skipped; return 0; fi
  if is_dry; then
    dry "would download $url to a temp file, show its size and sha256, ask, and only then run it (RUNZSH=no KEEP_ZSHRC=yes CHSH=no: no shell change, your .zshrc is kept)"
    return 0
  fi
  info "Oh My Zsh is not installed. Installer: $url"
  fetch_and_ask "$url" ohmyzsh-install.sh "Run the downloaded Oh My Zsh installer?" || rc=$?
  if [[ "$rc" == "2" ]]; then _stat failed; return 0; fi
  if [[ "$rc" != "0" ]]; then warn "Oh My Zsh skipped"; _stat skipped; return 0; fi
  RUNZSH=no KEEP_ZSHRC=yes CHSH=no sh "$WORK/ohmyzsh-install.sh" || { warn "the Oh My Zsh installer failed"; _stat failed; }
}

step_clones() {
  local custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
  if ! is_dry; then
    info "will clone (git, https): powerlevel10k, zsh-autosuggestions, zsh-syntax-highlighting, catppuccin/alacritty"
    if ! confirm_yn "Clone these repositories?"; then warn "clones skipped"; _stat skipped; return 0; fi
  fi
  clone_if_missing https://github.com/romkatv/powerlevel10k.git              "$custom/themes/powerlevel10k"
  clone_if_missing https://github.com/zsh-users/zsh-autosuggestions.git      "$custom/plugins/zsh-autosuggestions"
  clone_if_missing https://github.com/zsh-users/zsh-syntax-highlighting.git  "$custom/plugins/zsh-syntax-highlighting"
  clone_if_missing https://github.com/catppuccin/alacritty.git               "$HOME/.config/alacritty/themes"
}

install_extras() {
  bold "📦 Installing apps and shell extras"
  if is_dry; then warn "dry-run: nothing below is downloaded or run"; fi
  # A step that fails is counted and reported; it must not stop the links below.
  step_homebrew || true
  step_bundle
  step_ohmyzsh
  step_clones
  echo
}

link_configs() {
  bold "🔗 Linking macOS configs"
  link macos/terminal/zsh/.zshrc       "$HOME/.zshrc"
  link macos/terminal/zsh/.zprofile    "$HOME/.zprofile"
  link macos/terminal/zsh/.p10k.zsh    "$HOME/.p10k.zsh"
  link macos/terminal/alacritty/.config/alacritty/alacritty.toml "$HOME/.config/alacritty/alacritty.toml"
  link macos/apps/linearmouse/.config/linearmouse/linearmouse.json "$HOME/.config/linearmouse/linearmouse.json"
  echo
}

main() {
  local rc=0
  if [[ "$STANDALONE" == "1" ]]; then
    echo
    bold "✨ dotfiles (macOS): $DOTFILES"
    if is_dry; then warn "dry-run: nothing will be changed"; fi
    echo
  fi

  if [[ "$ALL" == "1" ]]; then install_extras; fi
  link_configs

  if [[ "$STANDALONE" == "1" ]]; then
    summary || rc=1
    echo
  fi
  return "$rc"
}

main

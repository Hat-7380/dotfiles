#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  dotfiles installer
#
#  Links the shared configs, then the configs for your system
#  (macos/install.sh or linux/install.sh).
#  Old files are moved to ~/.dotfiles-backup/<timestamp>/ first
#  (same sub-path as the original), so nothing is ever deleted
#  or overwritten. Running it again is safe.
#
#  Usage:
#    ./install.sh --dry-run    show what would happen, change nothing
#    ./install.sh              link configs only (no sudo, no downloads)
#    ./install.sh --all        also install apps and shell extras; shows the plan
#                              and asks "Continue? [y/N]" first
#    ./install.sh --help
#
#  Undo: move the files back from ~/.dotfiles-backup/<timestamp>/ and
#  remove the symlinks (find ~ -maxdepth 4 -type l -lname "*/dotfiles/*").
# ─────────────────────────────────────────────────────────────
set -euo pipefail

# Find the repo folder. If this script is started through a symlink, follow it.
_self="${BASH_SOURCE[0]}"
while [[ -L "$_self" ]]; do
  _dir="$(cd -P "$(dirname "$_self")" && pwd -P)"
  _self="$(readlink "$_self")"
  case "$_self" in /*) ;; *) _self="$_dir/$_self" ;; esac
done
DOTFILES="$(cd -P "$(dirname "$_self")" && pwd -P)"
export DOTFILES
unset _self _dir
# shellcheck source=shared/lib.sh
source "$DOTFILES/shared/lib.sh"

# A new install.sh with an old lib.sh would make real changes in "dry-run": refuse.
if ! type is_dry >/dev/null 2>&1 || ! type is_omarchy >/dev/null 2>&1; then
  echo "shared/lib.sh is too old (no dry-run support). Update both files together." >&2
  exit 1
fi

usage() {
  cat <<'EOF'
Usage: ./install.sh [options]

  -n, --dry-run      show what would happen, change nothing
      --all          also install apps and shell extras (shows the plan, asks first)
      --force-omarchy  with --all on Omarchy: allow package installs (never changes the shell)
  -h, --help         show this help

Without options it only links config files: no sudo, no downloads.
Old files are moved to ~/.dotfiles-backup/<timestamp>/ and never deleted.
EOF
}

# ── options ──────────────────────────────────────────────────
ALL=0; DRY=0; FORCE_OMARCHY=0
for arg in "$@"; do
  case "$arg" in
    --all)            ALL=1 ;;
    -n|--dry-run)     DRY=1 ;;
    --force-omarchy)  FORCE_OMARCHY=1 ;;
    -h|--help)        usage; exit 0 ;;
    *)
      err "unknown option: $arg"
      echo "  Try: ./install.sh --help" >&2
      exit 2
      ;;
  esac
done

OS="$(uname -s)"

# Settings for lib.sh and for the scripts started below.
# Dry-run is on if you pass --dry-run OR set DOTFILES_DRY_RUN=1 (lib.sh already refused any
# other value). The environment can only turn it ON, never off. --force-omarchy comes only
# from the flag, never from the environment.
if is_dry; then DRY=1; fi
DOTFILES_DRY_RUN="$DRY"
DOTFILES_FORCE_OMARCHY="$FORCE_OMARCHY"
export DOTFILES_DRY_RUN DOTFILES_FORCE_OMARCHY

_tmp="${TMPDIR:-/tmp}"; _tmp="${_tmp%/}"
DOTFILES_STATS="$(mktemp "$_tmp/dotfiles-stats.XXXXXX")" || die "cannot create a temporary file in $_tmp"
export DOTFILES_STATS
trap 'rm -f "$DOTFILES_STATS"' EXIT

# Asks before anything that uses sudo, installs software or runs downloaded installers.
# Needs a terminal. Anything but an explicit yes stops the script before it changes anything.
confirm_all() {
  local reply=""
  warn "--all will: $1"
  if [[ ! -t 0 ]]; then
    err "no terminal to ask on. Run it in a terminal."
    exit 1
  fi
  printf '  Continue? [y/N] '
  read -r reply || reply=""
  case "$reply" in
    y|Y|yes|YES|Yes) ;;
    *) info "stopped, nothing was changed"; exit 0 ;;
  esac
}

link_shared() {
  bold "🔗 Linking shared configs"
  link shared/bash/.bashrc                  "$HOME/.bashrc"
  link shared/btop/.config/btop/btop.conf   "$HOME/.config/btop/btop.conf"

  local theme found=0
  for theme in "$DOTFILES"/shared/claude-themes/*.json; do
    [[ -e "$theme" ]] || continue      # folder empty: the pattern stays literal
    found=1
    link "shared/claude-themes/$(basename "$theme")" "$HOME/.claude/themes/$(basename "$theme")"
  done
  if [[ "$found" == "0" ]]; then info "no Claude themes in shared/claude-themes, skipped"; fi

  if [[ "$OS" == "Darwin" ]]; then
    link shared/vscode/settings.json "$HOME/Library/Application Support/Code/User/settings.json"
  else
    link shared/vscode/settings.json "$HOME/.config/Code/User/settings.json"
  fi
  echo
}

# Runs a sub-installer with bash (no exec bit needed). It must understand the flags
# below; an old version that ignores --dry-run would make real changes, so check first.
# Usage: run_sub <script path> [flags...]    Returns 1 if it failed.
run_sub() {
  local script="$1"
  if [[ ! -f "$script" ]]; then
    err "missing: $script"
    return 1
  fi
  if ! grep -q -e '--dry-run' "$script"; then
    err "$script is an old version without --dry-run support; not running it. Update all installers together."
    return 1
  fi
  bash "$@"
}

# Runs the installer for this system. Returns 1 if it failed.
run_system() {
  case "$OS" in
    Darwin)
      set -- "$DOTFILES/macos/install.sh"
      if is_dry;          then set -- "$@" --dry-run; fi
      if [[ "$ALL" == 1 ]]; then set -- "$@" --all; fi
      run_sub "$@" || return 1
      ;;
    Linux)
      set -- "$DOTFILES/linux/install.sh"
      if is_dry;          then set -- "$@" --dry-run; fi
      if [[ "$ALL" == 1 ]]; then set -- "$@" --packages --set-shell --tools; fi
      if [[ "$FORCE_OMARCHY" == 1 ]]; then set -- "$@" --force-omarchy; fi
      run_sub "$@" || return 1
      ;;
    *)
      warn "unknown system $OS: only shared configs were linked"
      ;;
  esac
  return 0
}

main() {
  local rc=0 reply=""
  echo
  bold "✨ dotfiles: $DOTFILES"
  if is_dry; then warn "dry-run: nothing will be changed"; fi
  echo

  if [[ "$ALL" == "1" ]] && ! is_dry; then
    case "$OS" in
      Darwin) confirm_all "install Homebrew if missing, run brew bundle, install Oh My Zsh, and clone themes and plugins (runs installer scripts from the internet; each step asks again)" ;;
      Linux)  confirm_all "run linux/install.sh with --packages --set-shell --tools: install system packages with sudo, change your login shell, and download and run installer scripts (each step asks again; on Omarchy packages are skipped unless --force-omarchy and the shell is never changed)" ;;
      *)      ;;
    esac
    echo
  fi

  # Say this before the first file is replaced (the shared links include ~/.bashrc).
  if [[ "$OS" == "Linux" ]] && is_omarchy; then
    warn "Omarchy detected. It ships its own bash, zsh and kitty setup."
    warn "These links will replace ~/.bashrc, ~/.zshrc, the kitty config and the VS Code settings."
    warn "Each replaced file is moved to $DOTFILES_BACKUP first (move it back to undo)."
    warn "Packages are skipped unless --force-omarchy, and your login shell is never changed."
    if ! is_dry; then
      if [[ -t 0 ]]; then
        printf '  Link the configs anyway? [y/N] '
        read -r reply || reply=""
        case "$reply" in
          y|Y|yes|YES|Yes) ;;
          *) info "stopped, nothing was changed. Try ./install.sh --dry-run first."; exit 0 ;;
        esac
      else
        info "no terminal to ask on: continuing; the old files are backed up"
      fi
    fi
    echo
  fi

  link_shared
  run_system || { err "the system installer stopped with an error"; rc=1; }
  summary || rc=1
  echo

  if [[ "$rc" != "0" ]]; then
    err "finished with problems"
  elif is_dry; then
    bold "👀 Dry-run finished, nothing was changed. Run without --dry-run to apply."
  else
    bold "🎉 Done! Open a new terminal to see the changes."
  fi
  echo
  return "$rc"
}

main

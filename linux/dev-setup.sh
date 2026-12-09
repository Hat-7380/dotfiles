#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Optional dev tools: Python (pip, pipx, uv), Go, Rust (rustup), build tools,
#  VS Code. Run after install.sh. The system packages step is for Fedora (dnf) only.
#
#  By default it only LINKS the VS Code settings (no sudo, no network).
#  Everything else is opt-in, printed first, and asks before it runs.
#
#  Usage:
#    ./dev-setup.sh --dry-run      show what would happen, change nothing
#    ./dev-setup.sh                link the VS Code settings only
#    ./dev-setup.sh --packages     system packages and VS Code repo (sudo; asks first)
#    ./dev-setup.sh --extensions   install the VS Code extensions listed in macos/apps/Brewfile
#    ./dev-setup.sh --tools        download and run the rustup and uv installers (asks first)
#    ./dev-setup.sh --all          the three above, each one still asks
#    ./dev-setup.sh --help
#
#  Touches: ~/.config/Code/User/settings.json (link; the old file is backed up);
#           with flags: dnf packages, /etc/yum.repos.d/vscode.repo, the RPM key store,
#           VS Code extensions, ~/.cargo, ~/.rustup, ~/.local/bin.
#  Undo:    settings: move the file from ~/.dotfiles-backup/<timestamp>/ back.
#           repo: sudo rm /etc/yum.repos.d/vscode.repo; sudo dnf remove code.
#           rust: rustup self uninstall; uv: remove ~/.local/bin/uv and uvx.
# ─────────────────────────────────────────────────────────────
set -euo pipefail

DOTFILES="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
export DOTFILES
# shellcheck source=../shared/lib.sh
source "$DOTFILES/shared/lib.sh"

# A new script with an old lib.sh would do real changes in "dry-run": refuse.
if ! type is_dry >/dev/null 2>&1 || ! type summary >/dev/null 2>&1; then
  echo "shared/lib.sh is too old (no dry-run support). Update the files together." >&2
  exit 1
fi

usage() {
  cat <<'EOF'
Usage: ./dev-setup.sh [options]

  -n, --dry-run   show what would happen, change nothing
      --packages  dnf packages (python, pipx, go, gcc, make, cmake) and VS Code from
                  the Microsoft repo. Uses sudo; prints every step and asks first.
                  Fedora only.
      --extensions install the VS Code extensions listed in macos/apps/Brewfile
      --tools     download and run the rustup and uv installers (shows the URL, asks)
      --all       --packages --extensions --tools (each one still asks)
  -h, --help      show this help

Without options it only links the VS Code settings. The old settings file is
moved to ~/.dotfiles-backup/<timestamp>/ and never deleted.
EOF
}

# ── options ──────────────────────────────────────────────────
DRY=0; PACKAGES=0; EXTENSIONS=0; TOOLS=0
for arg in "$@"; do
  case "$arg" in
    -n|--dry-run)  DRY=1 ;;
    --packages)    PACKAGES=1 ;;
    --extensions)  EXTENSIONS=1 ;;
    --tools)       TOOLS=1 ;;
    --all)         PACKAGES=1; EXTENSIONS=1; TOOLS=1 ;;
    -h|--help)     usage; exit 0 ;;
    *)
      err "unknown option: $arg"
      echo "  Try: ./dev-setup.sh --help" >&2
      exit 2
      ;;
  esac
done

if [[ "${DOTFILES_DRY_RUN:-0}" == "1" ]]; then DRY=1; fi
DOTFILES_DRY_RUN="$DRY"
export DOTFILES_DRY_RUN

# Only for tests: point this at a fake os-release file.
OS_RELEASE_FILE="${DOTFILES_OS_RELEASE:-/etc/os-release}"

FAILED=0
WORK=""
SCRIPT_PATH=""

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
    WORK="$(mktemp -d "${TMPDIR:-/tmp}/dotfiles-dev.XXXXXX")" || die "cannot create a temporary folder"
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
    warn "curl not found, cannot download $name"; FAILED=$((FAILED + 1)); return 1
  fi
  if ! fetch "$url" "$SCRIPT_PATH"; then
    warn "download failed: $url"; FAILED=$((FAILED + 1)); return 1
  fi
  sum="$(sha256_of "$SCRIPT_PATH" 2>/dev/null || echo unknown)"
  info "saved to $SCRIPT_PATH (sha256 $sum)"
  info "you can read it now in another terminal before you answer"
  ask "Run this downloaded script?"
}

# is_fedora: dnf exists and os-release says Fedora (or something based on it)
is_fedora() {
  local ids
  command -v dnf >/dev/null 2>&1 || return 1
  [[ -r "$OS_RELEASE_FILE" ]] || return 1
  ids="$(grep -E '^(ID|ID_LIKE)=' "$OS_RELEASE_FILE" 2>/dev/null | tr -d '"' | tr '\n' ' ' || true)"
  case " $ids " in
    *"ID=fedora "*|*"ID_LIKE=fedora"*|*"ID_LIKE="*" fedora"*) return 0 ;;
  esac
  return 1
}

# ── 1. VS Code settings (always) ─────────────────────────────
link_settings() {
  bold "🔗 VS Code settings"
  link shared/vscode/settings.json "$HOME/.config/Code/User/settings.json"
  echo
}

# ── 2. system packages and VS Code repo (opt-in, sudo) ───────
REPO_FILE="/etc/yum.repos.d/vscode.repo"
KEY_URL="https://packages.microsoft.com/keys/microsoft.asc"
PKGS="python3-pip pipx golang gcc gcc-c++ make cmake"

repo_text() {
  printf '[code]\nname=Visual Studio Code\nbaseurl=https://packages.microsoft.com/yumrepos/vscode\nenabled=1\ngpgcheck=1\ngpgkey=%s\n' "$KEY_URL"
}

import_ms_key() {
  local key gpgdir
  workdir
  key="$WORK/microsoft.asc"
  info "Microsoft signing key: $KEY_URL"
  if ! fetch "$KEY_URL" "$key"; then warn "could not download the key"; FAILED=$((FAILED + 1)); return 1; fi
  info "key sha256: $(sha256_of "$key" 2>/dev/null || echo unknown)"
  if command -v gpg >/dev/null 2>&1; then
    gpgdir="$WORK/gnupg"
    mkdir -p "$gpgdir"; chmod 700 "$gpgdir"
    info "fingerprint (compare it with the one Microsoft publishes):"
    if ! GNUPGHOME="$gpgdir" gpg --show-keys --with-fingerprint "$key" 2>&1 | sed 's/^/      /'; then
      err "this file does not look like a PGP key, not importing"
      FAILED=$((FAILED + 1))
      return 1
    fi
  else
    warn "gpg not found, so no fingerprint can be shown; only the sha256 above"
  fi
  # The file that was shown is the file that gets imported (no second download).
  ask "Import this key into the RPM key store (sudo rpm --import)?" || return 1
  sudo rpm --import "$key"
}

install_vscode_repo() {
  if command -v code >/dev/null 2>&1; then ok "VS Code (already installed)"; return 0; fi
  if ! import_ms_key; then
    info "VS Code skipped (key not imported)"
    return 0
  fi
  if [[ -e "$REPO_FILE" || -L "$REPO_FILE" ]]; then
    warn "$REPO_FILE already exists, left untouched"
  else
    workdir
    # This function runs inside "|| { ... }", where set -e is off: check every step by hand.
    if ! repo_text > "$WORK/vscode.repo"; then
      err "could not write the repo file in the temp folder"
      return 1
    fi
    if ! sudo install -m 644 "$WORK/vscode.repo" "$REPO_FILE"; then
      err "could not write $REPO_FILE"
      return 1
    fi
    ok "wrote $REPO_FILE"
  fi
  sudo dnf install code || return 1
}

install_packages() {
  local have_code=0
  bold "📦 System packages (sudo, Fedora)"
  if ! is_fedora; then
    warn "this does not look like Fedora (needs dnf and ID=fedora in $OS_RELEASE_FILE), system packages skipped"
    echo
    return 0
  fi
  if command -v code >/dev/null 2>&1; then have_code=1; fi

  info "these sudo steps will run, in this order:"
  info "  1. sudo dnf install $PKGS"
  if [[ "$have_code" == "0" ]]; then
    info "  2. sudo rpm --import <the Microsoft key>   (key is downloaded first; fingerprint shown; asks again)"
    info "  3. sudo install ... $REPO_FILE   (only if it does not exist yet), with this content:"
    repo_text | sed 's/^/        /'
    info "  4. sudo dnf install code"
  else
    info "  (VS Code is already installed, so no repo or key steps)"
  fi
  info "dnf will show its own package list and ask again"

  if is_dry; then
    dry "would run the steps above (not run in dry-run)"
    echo
    return 0
  fi
  if ! command -v sudo >/dev/null 2>&1; then
    err "sudo not found, cannot run the steps above"
    FAILED=$((FAILED + 1))
    echo
    return 0
  fi
  if ! have_tty "system packages" || ! ask "Run the sudo steps above?"; then
    info "system packages skipped"
    echo
    return 0
  fi
  if ! sudo dnf install $PKGS; then
    warn "dnf failed, stopping the package step"
    FAILED=$((FAILED + 1))
    echo
    return 0
  fi
  if [[ "$have_code" == "0" ]]; then
    install_vscode_repo || { warn "VS Code install did not finish"; FAILED=$((FAILED + 1)); }
  fi
  echo
}

# ── 3. VS Code extensions (opt-in) ───────────────────────────
install_extensions() {
  local brewfile="$DOTFILES/macos/apps/Brewfile" exts="" have="" ext lower todo="" n=0
  bold "🧩 VS Code extensions"
  if [[ ! -r "$brewfile" ]]; then
    warn "macos/apps/Brewfile not found, no extension list, skipped"
    echo
    return 0
  fi
  exts="$(grep -i '^vscode' "$brewfile" | sed 's/.*"\(.*\)".*/\1/' || true)"
  if [[ -z "$exts" ]]; then
    info "no 'vscode' lines in macos/apps/Brewfile, nothing to install"
    echo
    return 0
  fi
  if is_dry; then
    dry "would install these extensions that are missing, with: code --install-extension <id>"
    while IFS= read -r ext; do
      if [[ -n "$ext" ]]; then dry "  $ext"; fi
    done <<<"$exts"
    echo
    return 0
  fi
  if ! command -v code >/dev/null 2>&1; then
    warn "the 'code' command was not found (install VS Code first, e.g. --packages), skipped"
    echo
    return 0
  fi
  if ! have_tty "VS Code extensions"; then echo; return 0; fi
  have="$(code --list-extensions 2>/dev/null </dev/null | tr '[:upper:]' '[:lower:]' || true)"
  while IFS= read -r ext; do
    [[ -n "$ext" ]] || continue
    case "$ext" in
      *[!A-Za-z0-9._-]*|.*|*.|"") warn "odd extension id '$ext' in the Brewfile, skipped"; continue ;;
      *.*) ;;
      *) warn "odd extension id '$ext' in the Brewfile, skipped"; continue ;;
    esac
    lower="$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')"
    if grep -qx "$lower" <<<"$have"; then continue; fi
    todo="$todo$ext
"
    n=$((n + 1))
  done <<<"$exts"
  if [[ "$n" == "0" ]]; then ok "all extensions are already installed"; echo; return 0; fi
  info "$n extension(s) to install (downloaded by VS Code from its marketplace):"
  while IFS= read -r ext; do
    if [[ -n "$ext" ]]; then info "  $ext"; fi
  done <<<"$todo"
  if ask "Install them?"; then
    while IFS= read -r ext; do
      [[ -n "$ext" ]] || continue
      code --install-extension "$ext" </dev/null || warn "skipped $ext"
    done <<<"$todo"
  else
    info "extensions skipped"
  fi
  echo
}

# ── 4. Rust and uv (opt-in downloads) ────────────────────────
install_tools() {
  bold "⬇️  Rust (rustup) and uv"
  if ! is_dry && ! have_tty "downloads (nothing was downloaded)"; then echo; return 0; fi

  if command -v rustc >/dev/null 2>&1 || [[ -x "$HOME/.cargo/bin/rustc" ]]; then
    ok "Rust (already installed)"
  elif is_dry; then
    dry "would download https://sh.rustup.rs to a temp file, show its checksum, ask, then run: sh <file> -y --no-modify-path"
  elif fetch_script "rustup-init.sh" "https://sh.rustup.rs"; then
    sh "$SCRIPT_PATH" -y --no-modify-path || { warn "rustup failed"; FAILED=$((FAILED + 1)); }
  else
    info "Rust skipped"
  fi

  if command -v uv >/dev/null 2>&1 || [[ -x "$HOME/.local/bin/uv" ]]; then
    ok "uv (already installed)"
  elif is_dry; then
    dry "would download https://astral.sh/uv/install.sh to a temp file, show its checksum, ask, then run: UV_NO_MODIFY_PATH=1 sh <file>"
  elif fetch_script "uv-install.sh" "https://astral.sh/uv/install.sh"; then
    UV_NO_MODIFY_PATH=1 sh "$SCRIPT_PATH" || { warn "uv installer failed"; FAILED=$((FAILED + 1)); }
  else
    info "uv skipped"
  fi
  echo
}

main() {
  local rc=0
  echo
  bold "🛠  dev setup: $DOTFILES"
  if is_dry; then warn "dry-run: nothing will be changed or started"; fi
  echo

  link_settings
  if [[ "$PACKAGES" == "1" ]];   then install_packages; fi
  if [[ "$EXTENSIONS" == "1" ]]; then install_extensions; fi
  if [[ "$TOOLS" == "1" ]];      then install_tools; fi

  # pipx ensurepath is not run: it edits shell rc files (here they are links into
  # this repo), and .zshrc already puts ~/.local/bin and ~/.cargo/bin on PATH.
  if [[ "$PACKAGES" == "1" ]] && command -v pipx >/dev/null 2>&1; then
    info "pipx apps go to ~/.local/bin, which linux/shell/zsh/.zshrc already adds to PATH"
  fi

  summary || rc=1
  if [[ "$FAILED" -gt 0 ]]; then err "$FAILED step(s) failed (see messages above)"; rc=1; fi
  echo
  if [[ "$PACKAGES$EXTENSIONS$TOOLS" == "000" ]]; then
    info "only the settings link was handled. Opt-in extras: --packages, --extensions, --tools (or --all)"
  fi
  if [[ "$rc" != "0" ]]; then
    err "finished with problems"
  elif is_dry; then
    bold "👀 Dry-run finished, nothing was changed."
  else
    bold "🎉 Done. Open a new terminal."
  fi
  echo
  return "$rc"
}

main

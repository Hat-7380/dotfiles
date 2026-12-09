#!/usr/bin/env bash
# ─────────────────────────────────────────────────────────────
#  Catppuccin Frappé GNOME rice: dark mode, adw-gtk3, Papirus icons, purple accent,
#  recolored GTK3/GTK4 apps, Blur my Shell, fastfetch config.
#
#  Needs a running GNOME session (dconf, gsettings). It first saves your current
#  GNOME settings, then links the files, then ASKS before it changes any setting.
#
#  Usage:
#    ./apply.sh --dry-run          show what would happen, change nothing
#    ./apply.sh                    save settings, link files, ask, apply settings
#    ./apply.sh --restart-nautilus also quit Nautilus so it reloads (closes open file windows; asks)
#    ./apply.sh --help
#
#  Touches: ~/Documents/rice-backup/ (settings dump, private), ~/.config/gtk-3.0/gtk.css,
#           ~/.config/gtk-4.0/gtk.css, ~/.config/fastfetch/, ~/.local/bin/claude-usage,
#           GNOME settings (gsettings), the Blur my Shell extension (enable).
#  Undo:    settings: dconf load / < ~/Documents/rice-backup/<the dump file>
#           files: move them back from ~/.dotfiles-backup/<timestamp>/.
# ─────────────────────────────────────────────────────────────
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
DOTFILES="$(cd "$DIR/../.." && pwd)"
export DOTFILES
# shellcheck source=../../shared/lib.sh
source "$DOTFILES/shared/lib.sh"

# A new script with an old lib.sh would do real changes in "dry-run": refuse.
if ! type is_dry >/dev/null 2>&1 || ! type summary >/dev/null 2>&1; then
  echo "shared/lib.sh is too old (no dry-run support). Update the files together." >&2
  exit 1
fi

usage() {
  cat <<'EOF'
Usage: ./apply.sh [options]

  -n, --dry-run          show what would happen, change nothing
      --restart-nautilus also quit Nautilus (nautilus -q) so it reloads the new settings.
                         This closes open file windows, so it asks first.
  -h, --help             show this help

It saves your current GNOME settings to ~/Documents/rice-backup/ first, links the
GTK and fastfetch files (old files go to ~/.dotfiles-backup/<timestamp>/), and asks
before it changes any GNOME setting.
EOF
}

# ── options ──────────────────────────────────────────────────
DRY=0; RESTART_NAUTILUS=0
for arg in "$@"; do
  case "$arg" in
    -n|--dry-run)        DRY=1 ;;
    --restart-nautilus)  RESTART_NAUTILUS=1 ;;
    -h|--help)           usage; exit 0 ;;
    *)
      err "unknown option: $arg"
      echo "  Try: ./apply.sh --help" >&2
      exit 2
      ;;
  esac
done

if [[ "${DOTFILES_DRY_RUN:-0}" == "1" ]]; then DRY=1; fi
DOTFILES_DRY_RUN="$DRY"
export DOTFILES_DRY_RUN

GS_OK=0; GS_SKIPPED=0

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

# ── checks ───────────────────────────────────────────────────
check_gnome() {
  local desk
  if ! command -v dconf >/dev/null 2>&1;     then die "dconf not found. This script needs GNOME (package: dconf)."; fi
  if ! command -v gsettings >/dev/null 2>&1; then die "gsettings not found. This script needs GNOME (package: glib2 / libglib2.0-bin)."; fi
  desk="$(printf '%s' "${XDG_CURRENT_DESKTOP:-}" | tr '[:upper:]' '[:lower:]')"
  case "$desk" in
    *gnome*) ;;
    *) die "no GNOME session found (XDG_CURRENT_DESKTOP is '${XDG_CURRENT_DESKTOP:-empty}'). Run this from a GNOME desktop, in a terminal inside it." ;;
  esac
  if [[ -z "${DBUS_SESSION_BUS_ADDRESS:-}" && ! -S "${XDG_RUNTIME_DIR:-/nonexistent}/bus" ]]; then
    die "no D-Bus session bus found, gsettings would not work here. Run this inside your GNOME session."
  fi
  ok "GNOME session found, dconf and gsettings are available"
}

# ── 1. back up the current settings ──────────────────────────
backup_dconf() {
  local dir="$HOME/Documents/rice-backup" out tmp
  out="$dir/dconf-before-rice-$(date +%F-%H%M%S).conf"
  tmp="$out.tmp"
  if is_dry; then
    dry "would save your current settings (dconf dump /) to $out, readable only by you"
    return 0
  fi
  # umask 077: the dump can hold private data (accounts, paths, history)
  (umask 077; mkdir -p "$dir") || die "cannot create $dir"
  if [[ -e "$out" || -e "$tmp" ]]; then die "$out already exists, run again in a second"; fi
  if ! (umask 077; dconf dump / > "$tmp"); then
    rm -f "$tmp"
    die "dconf dump failed. Nothing was changed. Is a GNOME session running?"
  fi
  if [[ ! -s "$tmp" ]]; then
    rm -f "$tmp"
    die "dconf dump is empty, so there would be nothing to restore. Nothing was changed."
  fi
  chmod 600 "$tmp" || die "cannot set permissions on $tmp"
  mv "$tmp" "$out" || die "cannot move the dump to $out"
  ok "saved current settings to $out"
}

# ── 2. links ─────────────────────────────────────────────────
link_files() {
  info "needs: adw-gtk3 theme and Papirus icons (Fedora: sudo dnf install adw-gtk3-theme papirus-icon-theme). This script installs nothing."
  link linux/gnome/gtk.css                                         "$HOME/.config/gtk-3.0/gtk.css"
  link linux/gnome/gtk.css                                         "$HOME/.config/gtk-4.0/gtk.css"
  link linux/shell/fastfetch/claude-usage                          "$HOME/.local/bin/claude-usage"
  link linux/shell/fastfetch/.config/fastfetch/config.jsonc        "$HOME/.config/fastfetch/config.jsonc"
  # config.jsonc reads ~/.config/fastfetch/clawd.txt, so the link must have that name
  link linux/shell/fastfetch/.config/fastfetch/clawd.txt           "$HOME/.config/fastfetch/clawd.txt"
  if [[ -L "$HOME/.config/fastfetch/claude.png" ]]; then
    info "old link ~/.config/fastfetch/claude.png (from an earlier version) is not used any more; you can remove it"
  fi
}

# ── 3. GNOME settings (asks first) ───────────────────────────

# gset <schema> <key> <value>: skips keys this GNOME version does not have
gset() {
  local keys
  if is_dry; then dry "would set $1 $2 $3"; return 0; fi
  keys="$(gsettings list-keys "$1" 2>/dev/null || true)"
  if ! grep -qx "$2" <<<"$keys"; then
    warn "$1 $2 does not exist on this system, skipped"
    GS_SKIPPED=$((GS_SKIPPED + 1))
    return 0
  fi
  if gsettings set "$1" "$2" "$3" 2>/dev/null; then
    GS_OK=$((GS_OK + 1))
  else
    warn "could not set $1 $2"
    GS_SKIPPED=$((GS_SKIPPED + 1))
  fi
}

apply_settings() {
  local g n
  g=org.gnome.desktop.interface
  gset $g color-scheme 'prefer-dark'
  gset $g gtk-theme 'adw-gtk3-dark'
  gset $g icon-theme 'Papirus-Dark'
  gset $g accent-color 'purple'
  gset $g monospace-font-name 'JetBrainsMono Nerd Font Mono 11'
  gset $g enable-hot-corners false

  # Nautilus (file manager)
  n=org.gnome.nautilus
  gset $n.preferences default-folder-viewer 'list-view'
  gset $n.preferences date-time-format 'detailed'
  gset $n.preferences show-image-thumbnails 'always'
  gset $n.preferences show-directory-item-counts 'always'
  gset $n.preferences show-create-link true
  gset $n.list-view use-tree-view true
  gset $n.list-view default-visible-columns "['name', 'size', 'type', 'date_modified']"
  gset $n.icon-view default-zoom-level 'medium'
  gset org.gtk.gtk4.Settings.FileChooser sort-directories-first true
  # "Open in Terminal" uses kitty
  gset org.gnome.desktop.default-applications.terminal exec 'kitty'
  gset org.gnome.desktop.default-applications.terminal exec-arg ''

  if is_dry; then
    dry "would enable the extension blur-my-shell@aunetx (gnome-extensions enable)"
  elif command -v gnome-extensions >/dev/null 2>&1; then
    gnome-extensions enable blur-my-shell@aunetx 2>/dev/null || warn "Install the 'Blur my Shell' extension, then re-run"
  else
    warn "gnome-extensions not found, Blur my Shell not enabled"
  fi
  # Purple Papirus folders (optional): get https://github.com/PapirusDevelopmentTeam/papirus-folders and run:
  #   papirus-folders -t Papirus-Dark -C violet
}

restart_nautilus() {
  if ! command -v nautilus >/dev/null 2>&1; then warn "nautilus not found, nothing to restart"; return 0; fi
  if is_dry; then dry "would run: nautilus -q (closes open file windows) after asking"; return 0; fi
  warn "nautilus -q closes ALL open file windows, including running copy jobs"
  if ask "Quit Nautilus now?"; then
    nautilus -q 2>/dev/null || warn "nautilus -q failed"
  else
    info "Nautilus left running; new settings apply to new windows or after you log out"
  fi
}

main() {
  local rc=0
  echo
  bold "🎨 GNOME rice: $DOTFILES"
  if is_dry; then warn "dry-run: nothing will be changed or started"; fi
  echo

  bold "🔎 Checks"
  check_gnome
  echo

  bold "💾 Saving your current settings"
  backup_dconf
  echo

  bold "🔗 Linking files"
  link_files
  echo

  bold "⚙️  GNOME settings"
  if is_dry; then
    apply_settings
  elif ask "Change GNOME settings now (theme, icons, accent, fonts, Nautilus, terminal)?"; then
    apply_settings
    ok "applied $GS_OK setting(s), skipped $GS_SKIPPED"
  else
    info "settings not changed. Run ./apply.sh again when you want them."
  fi
  if [[ "$RESTART_NAUTILUS" == "1" ]]; then restart_nautilus; fi
  echo

  summary || rc=1
  echo
  if [[ "$rc" != "0" ]]; then
    err "finished with problems"
  elif is_dry; then
    bold "👀 Dry-run finished, nothing was changed."
  else
    bold "🎉 Done. Log out and back in for everything to apply."
  fi
  echo
  return "$rc"
}

main

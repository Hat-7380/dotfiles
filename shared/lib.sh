#!/usr/bin/env bash
# Helpers shared by every installer. Source it, don't run it.
# The caller sets DOTFILES (absolute path of the repo root) before sourcing.
#
# Settings (all optional; ../install.sh sets them and passes them to the other installers):
#   DOTFILES_DRY_RUN=1       only show what would happen, change nothing (0 or 1; anything
#                            else is refused, so a typo can never start a real run)
#   DOTFILES_FORCE_OMARCHY=1 allow package installs on Omarchy (set by --force-omarchy)
#   DOTFILES_BACKUP=<folder> where replaced files go (default ~/.dotfiles-backup/<timestamp>)
#   DOTFILES_STATS=<file>    collects the counts so the summary can add up several scripts
#   DOTFILES_OS_RELEASE=<f>  os-release file to read (default /etc/os-release; for tests)
#   DOTFILES_ALLOW_ROOT=1    allow running as root (not recommended, see below)
#
# Works with macOS bash 3.2 and Linux bash 5: no arrays, no mapfile, no ${var,,}.

: "${DOTFILES:?DOTFILES must be set before sourcing shared/lib.sh}"
: "${HOME:?HOME is not set}"

bold()  { printf '\033[1m%s\033[0m\n' "$*"; }
info()  { printf '  \033[34m•\033[0m %s\n' "$*"; }
ok()    { printf '  \033[32m✓\033[0m %s\n' "$*"; }
warn()  { printf '  \033[33m!\033[0m %s\n' "$*"; }
err()   { printf '  \033[31m✗\033[0m %s\n' "$*" >&2; }
dry()   { printf '  \033[36m~\033[0m %s\n' "$*"; }   # a "would do" line in dry-run mode
die()   { err "$*"; exit 1; }

# is_dry: true when DOTFILES_DRY_RUN=1
is_dry() { [[ "${DOTFILES_DRY_RUN:-0}" == "1" ]]; }

# ── sanity checks on the environment ─────────────────────────
case "$HOME" in
  /|"") err "HOME is '$HOME'; refusing to continue"; return 1 ;;
  /*)   ;;
  *)    err "HOME must be an absolute path (got: $HOME)"; return 1 ;;
esac
if [[ ! -d "$HOME" ]]; then err "HOME is not a folder: $HOME"; return 1; fi
case "$DOTFILES" in
  /*) ;;
  *)  err "DOTFILES must be an absolute path (got: $DOTFILES)"; return 1 ;;
esac

# Running as root would create backup folders and new config folders owned by root,
# so you could no longer read your own old files. Scripts ask for sudo only where needed.
if [[ "$(id -u 2>/dev/null || echo 1)" == "0" && "${DOTFILES_ALLOW_ROOT:-0}" != "1" ]]; then
  err "do not run this as root or with sudo: run it as your normal user (it asks for sudo itself where needed). To override: DOTFILES_ALLOW_ROOT=1"
  return 1
fi

# Only 0 or 1 (or unset) are valid. Any other word would silently count as "not a dry-run".
case "${DOTFILES_DRY_RUN:-0}" in
  0|1) ;;
  *)   err "DOTFILES_DRY_RUN must be 0 or 1 (got: '$DOTFILES_DRY_RUN')"; return 1 ;;
esac

DOTFILES_BACKUP="${DOTFILES_BACKUP:-$HOME/.dotfiles-backup/$(date +%Y%m%d-%H%M%S)}"
while [[ "$DOTFILES_BACKUP" == */ ]]; do DOTFILES_BACKUP="${DOTFILES_BACKUP%/}"; done
case "$DOTFILES_BACKUP" in
  /?*) ;;
  *)   err "DOTFILES_BACKUP must be an absolute folder path (got: '$DOTFILES_BACKUP')"; return 1 ;;
esac
export DOTFILES_BACKUP

# A stats file from the environment is only trusted if it looks like ours:
# a plain file we own, named dotfiles-stats.*. Anything else is ignored, never written to.
if [[ -n "${DOTFILES_STATS:-}" ]]; then
  case "$DOTFILES_STATS" in
    */dotfiles-stats.*)
      if [[ ! -f "$DOTFILES_STATS" || ! -O "$DOTFILES_STATS" || -L "$DOTFILES_STATS" ]]; then
        DOTFILES_STATS=""
      fi
      ;;
    *) DOTFILES_STATS="" ;;
  esac
fi
DOTFILES_STATS="${DOTFILES_STATS:-}"

# ── counters (for the summary) ───────────────────────────────
_N_LINKED=0; _N_SKIPPED=0; _N_BACKED=0; _N_CLONED=0; _N_FAILED=0

# _stat <linked|skipped|backed|cloned|failed>
_stat() {
  case "$1" in
    linked)  _N_LINKED=$((_N_LINKED + 1)) ;;
    skipped) _N_SKIPPED=$((_N_SKIPPED + 1)) ;;
    backed)  _N_BACKED=$((_N_BACKED + 1)) ;;
    cloned)  _N_CLONED=$((_N_CLONED + 1)) ;;
    failed)  _N_FAILED=$((_N_FAILED + 1)) ;;
  esac
  if [[ -n "$DOTFILES_STATS" ]]; then
    printf '%s\n' "$1" >> "$DOTFILES_STATS" 2>/dev/null || true
  fi
}

# _count <kind>: counts from the shared file if there is one, else from this process
_count() {
  local n
  if [[ -n "$DOTFILES_STATS" && -r "$DOTFILES_STATS" ]]; then
    n="$(grep -c "^$1\$" "$DOTFILES_STATS" 2>/dev/null || true)"
    printf '%s' "${n:-0}"
    return 0
  fi
  case "$1" in
    linked)  printf '%s' "$_N_LINKED" ;;
    skipped) printf '%s' "$_N_SKIPPED" ;;
    backed)  printf '%s' "$_N_BACKED" ;;
    cloned)  printf '%s' "$_N_CLONED" ;;
    failed)  printf '%s' "$_N_FAILED" ;;
  esac
}

# summary: prints the counts, and the backup folder only if something was backed up.
# Returns 1 if anything failed.
summary() {
  local linked skipped backed cloned failed pre=""
  linked="$(_count linked)"; skipped="$(_count skipped)"; backed="$(_count backed)"
  cloned="$(_count cloned)"; failed="$(_count failed)"
  if is_dry; then pre="would be "; fi

  bold "📋 Summary"
  info "${pre}linked: $linked   ${pre}skipped: $skipped   ${pre}backed up: $backed"
  if [[ "$cloned" -gt 0 ]]; then info "${pre}cloned: $cloned"; fi
  if [[ "$backed" -gt 0 ]]; then
    if is_dry; then info "old files would go to $DOTFILES_BACKUP"
    else info "your old files are in $DOTFILES_BACKUP"; fi
  fi
  if [[ "$failed" -gt 0 ]]; then
    err "failed: $failed (see messages above)"
    return 1
  fi
  return 0
}

# ── asking the user ──────────────────────────────────────────

# confirm_yn <question>: asks "[y/N]" on the terminal. Only an explicit yes returns 0.
# Without a terminal it does not guess: it says so and returns 1.
confirm_yn() {
  local reply=""
  if [[ ! -t 0 ]]; then
    warn "no terminal to ask on, skipped: $1"
    return 1
  fi
  printf '  %s [y/N] ' "$1"
  read -r reply || reply=""
  case "$reply" in
    y|Y|yes|YES|Yes) return 0 ;;
  esac
  return 1
}

# ── system detection ─────────────────────────────────────────

# is_arch: true on Arch Linux and Arch-based systems (ID or ID_LIKE contains "arch").
# The os-release file is read as plain text, it is never sourced.
is_arch() {
  local f="${DOTFILES_OS_RELEASE:-/etc/os-release}" line v
  [[ -r "$f" ]] || return 1
  while IFS= read -r line || [[ -n "$line" ]]; do
    case "$line" in
      ID=*|ID_LIKE=*)
        v="${line#*=}"; v="${v//\"/}"; v="${v//\'/}"
        case " $v " in *" arch "*) return 0 ;; esac
        ;;
    esac
  done < "$f"
  return 1
}

# is_omarchy: true when this looks like Omarchy (an Arch-based distro that ships its own
# zsh/kitty/shell setup). Conservative: any one of these signs is enough.
#   - the folder ~/.local/share/omarchy (where Omarchy installs itself) or /usr/share/omarchy
#   - an omarchy-version, omarchy-menu or omarchy command on PATH
#   - the install log /var/log/omarchy-install.log
#   - the word "omarchy" in the NAME, ID, ID_LIKE or PRETTY_NAME lines of os-release
# Plain Arch (is_arch) is NOT enough: only these signs count.
is_omarchy() {
  local f="${DOTFILES_OS_RELEASE:-/etc/os-release}" line c
  if [[ -d "$HOME/.local/share/omarchy" || -d /usr/share/omarchy ]]; then return 0; fi
  for c in omarchy-version omarchy-menu omarchy; do
    if command -v "$c" >/dev/null 2>&1; then return 0; fi
  done
  if [[ -e /var/log/omarchy-install.log ]]; then return 0; fi
  if [[ -r "$f" ]]; then
    while IFS= read -r line || [[ -n "$line" ]]; do
      case "$line" in
        NAME=*|ID=*|ID_LIKE=*|PRETTY_NAME=*)
          case "$line" in *[Oo][Mm][Aa][Rr][Cc][Hh][Yy]*) return 0 ;; esac
          ;;
      esac
    done < "$f"
  fi
  return 1
}

# allow_packages: succeeds if installing system packages is allowed on this system.
# On Omarchy it fails (and says why) unless DOTFILES_FORCE_OMARCHY=1 (--force-omarchy).
allow_packages() {
  if is_omarchy; then
    if [[ "${DOTFILES_FORCE_OMARCHY:-0}" == "1" ]]; then
      warn "Omarchy detected and --force-omarchy given: package changes may clash with Omarchy's own setup"
      return 0
    fi
    warn "Omarchy detected: skipping system packages (it manages its own). Use --force-omarchy to override."
    return 1
  fi
  return 0
}

# allow_chsh: succeeds if changing the login shell is allowed. On Omarchy it never is.
allow_chsh() {
  if is_omarchy; then
    warn "Omarchy detected: not changing your login shell (Omarchy sets up its own)"
    return 1
  fi
  return 0
}

# ── paths ────────────────────────────────────────────────────

# _inside_repo <path>: true if <path> is, or would be, an entry inside the repo folder,
# for example because a folder above it is a symlink into the repo. Moving such a path
# would change the repo itself. The folders above are resolved physically (symlinks
# followed) and compared by inode with -ef, so letter case on a case-insensitive
# filesystem (macOS default) does not matter. The path itself is not followed.
_inside_repo() {
  local d p
  d="$(dirname -- "$1")"
  # the folder may not exist yet (mkdir -p comes later): use the nearest one that does
  while [[ ! -d "$d" && "$d" != "/" && "$d" != "." ]]; do d="$(dirname -- "$d")"; done
  p="$(cd -P -- "$d" 2>/dev/null && pwd -P)" || return 1
  while :; do
    if [[ "$p" -ef "$DOTFILES" ]]; then return 0; fi
    if [[ "$p" == "/" || -z "$p" ]]; then break; fi
    p="$(dirname -- "$p")"
  done
  return 1
}

# _backup_path <original path>: a free path inside $DOTFILES_BACKUP that mirrors the original
#   ~/.config/btop/btop.conf  ->  $DOTFILES_BACKUP/.config/btop/btop.conf
#   Outside $HOME:  /etc/foo  ->  $DOTFILES_BACKUP/_outside-home/etc/foo
#   If that name is taken, .1, .2 ... is added, so nothing is ever overwritten.
_backup_path() {
  local dst="$1" h="${HOME%/}" rel p n=1
  case "$dst" in
    "$h"/*) rel="${dst#"$h"/}" ;;
    *)      rel="_outside-home/${dst#/}" ;;
  esac
  while [[ "$rel" == /* ]]; do rel="${rel#/}"; done
  p="$DOTFILES_BACKUP/$rel"
  while [[ -e "$p" || -L "$p" ]]; do
    p="$DOTFILES_BACKUP/$rel.$n"
    n=$((n + 1))
  done
  printf '%s\n' "$p"
}

# ── link ─────────────────────────────────────────────────────

# link <file in repo, relative to $DOTFILES> <absolute target path>
# - source missing in the repo: warn and skip
# - target is inside the repo (for example a folder above it links into the repo): skip
# - target already links to the source: skip
# - anything else at the target is MOVED (never deleted) into $DOTFILES_BACKUP, same sub-path;
#   if it is still there after the move, stop; if the repo file vanished, put the old
#   file back and count this one target as failed
# - then the link is made with plain `ln -s` (never -f)
# With DOTFILES_DRY_RUN=1 it only prints what it would do and touches nothing.
link() {
  local rel="${1:?link: repo path missing}" dst="${2:?link: target path missing}" src bak bakdir

  case "$rel" in
    /*|..|../*|*/..|*/../*) die "link: bad repo path: $rel" ;;
  esac
  case "$dst" in
    /*) ;;
    *)  die "link: target must be an absolute path: $dst" ;;
  esac
  while [[ "$dst" == */ ]]; do dst="${dst%/}"; done    # a trailing slash would follow a symlink
  if [[ -z "$dst" ]]; then die "link: refusing to use / as a target"; fi
  case "/$dst/" in
    */../*|*/./*) die "link: target must not contain . or .. parts: $dst" ;;
  esac
  src="$DOTFILES/$rel"

  if [[ ! -e "$src" ]]; then
    warn "missing in repo, skipped: $rel"
    _stat skipped
    return 0
  fi

  if _inside_repo "$dst"; then
    warn "$dst is inside the repo (a folder above it links into the repo), skipped"
    _stat skipped
    return 0
  fi

  if [[ -L "$dst" && "$dst" -ef "$src" ]]; then
    ok "$dst (already linked)"
    _stat skipped
    return 0
  fi

  if ! is_dry; then
    mkdir -p -- "$(dirname -- "$dst")" || die "cannot create the folder for $dst"
  fi

  bak=""
  if [[ -e "$dst" || -L "$dst" ]]; then
    bak="$(_backup_path "$dst")"
    if is_dry; then
      dry "would move old $dst → $bak"
    else
      bakdir="$(dirname -- "$bak")"
      (umask 077; mkdir -p -- "$bakdir") || die "cannot create backup folder $bakdir; nothing was changed"
      # -n: never overwrite. The name was free a moment ago; this also covers a race.
      mv -n -- "$dst" "$bak" || die "could not move $dst to $bak; nothing was changed"
      if [[ -e "$dst" || -L "$dst" ]]; then
        die "$dst is still there after the backup move; stopping. Check $bak"
      fi
      if [[ ! -e "$src" ]]; then
        # Safety net: the "target" was the repo file after all. Put it back and skip only
        # this target (a counted failure); the other links still run.
        if mv -n -- "$bak" "$dst"; then
          rmdir "$bakdir" 2>/dev/null || true
          warn "the repo file $src vanished when $dst was moved; it was put back, this target is skipped"
          _stat failed
          return 0
        fi
        die "the repo file $src vanished and could not be put back; it is at $bak, move it back by hand"
      fi
      info "backed up old $(basename -- "$dst") → $bak"
    fi
    _stat backed
  fi

  if is_dry; then
    dry "would link $dst → $src"
  else
    if ! ln -s -- "$src" "$dst"; then
      if [[ -n "$bak" ]]; then
        mv -n -- "$bak" "$dst" || true
        die "could not link $dst; the old file was put back"
      fi
      die "could not link $dst"
    fi
    ok "$dst"
  fi
  _stat linked
}

# clone_if_missing <git url> <folder>
# A failed clone is a warning (counted as failed), not a crash.
clone_if_missing() {
  local repo="${1:?clone_if_missing: url missing}" dir="${2:?clone_if_missing: folder missing}" name
  name="$(basename -- "$dir")"

  if [[ -d "$dir" ]]; then
    ok "$name (already installed)"
    _stat skipped
    return 0
  fi
  if [[ -e "$dir" || -L "$dir" ]]; then
    warn "$dir exists but is not a folder, skipped"
    _stat skipped
    return 0
  fi
  if is_dry; then
    dry "would clone $repo → $dir"
    _stat cloned
    return 0
  fi
  if ! command -v git >/dev/null 2>&1; then
    warn "git not found, cannot clone $name"
    _stat failed
    return 0
  fi
  if GIT_TERMINAL_PROMPT=0 git clone --depth=1 -q -- "$repo" "$dir"; then
    ok "$name"
    _stat cloned
  else
    warn "could not clone $repo"
    _stat failed
  fi
  return 0
}

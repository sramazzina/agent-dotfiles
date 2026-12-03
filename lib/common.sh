# Shared helpers for install.sh components. Sourced, not executed.
# Expects REPO_ROOT, DRY_RUN and FAILED to be set by install.sh.

# AGENT_DOTFILES_TS overrides the backup timestamp (tests only).
BACKUP_TS="${AGENT_DOTFILES_TS:-$(date +%Y%m%d-%H%M%S)}"
BACKUP_DIR="$HOME/.agent-dotfiles-backups/$BACKUP_TS"
BACKUP_READY=0

log() {
  local prefix=""
  [ "$DRY_RUN" = 1 ] && prefix="DRY-RUN "
  printf '%s%s\n' "$prefix" "$*"
}

have() { command -v "$1" >/dev/null 2>&1; }

# Pick the run's backup dir once, lazily: never reuse a dir left by an earlier run.
init_backup_dir() {
  [ "$BACKUP_READY" = 1 ] && return 0
  local base="$BACKUP_DIR" n=0
  while [ -e "$BACKUP_DIR" ]; do
    n=$((n + 1)); BACKUP_DIR="$base-$n"
  done
  BACKUP_READY=1
}

# Move an existing file/dir/link into the run's backup dir, preserving its path relative to $HOME.
backup_path() {
  local path="$1" rel dest
  rel="${path#"$HOME"/}"
  init_backup_dir
  dest="$BACKUP_DIR/$rel"
  if [ "$DRY_RUN" = 0 ]; then
    mkdir -p "$(dirname "$dest")"
    mv -n "$path" "$dest"
    if [ -e "$path" ] || [ -L "$path" ] || ! { [ -e "$dest" ] || [ -L "$dest" ]; }; then
      log "failed: backup of $path"
      FAILED=1
      return 1
    fi
  fi
  log "backed-up: $path -> $dest"
}

# Idempotent symlink: link_to <target> <source>. Existing non-matching entries are backed up first.
link_to() {
  local target="$1" source="$2"
  if [ -L "$target" ] && [ "$(readlink "$target")" = "$source" ]; then
    log "unchanged: $target"
    return 0
  fi
  # Never back up the clone itself (or anything inside it), e.g. a clone living at ~/.agent-dotfiles.
  if [ ! -L "$target" ] && [ -e "$target" ]; then
    case "$(readlink -f "$target")" in
      "$REPO_ROOT"|"$REPO_ROOT"/*) log "unchanged: $target"; return 0 ;;
    esac
  fi
  if [ -e "$target" ] || [ -L "$target" ]; then
    backup_path "$target" || return 0
  fi
  if [ "$DRY_RUN" = 0 ]; then
    if ! { mkdir -p "$(dirname "$target")" && ln -s "$source" "$target"; }; then
      log "failed: link $target"
      FAILED=1
      return 0
    fi
  fi
  log "linked: $target"
}

# Copy (not move) an existing file into the run's backup dir; the original stays until replaced.
copy_to_backup() {
  local path="$1" rel dest
  rel="${path#"$HOME"/}"
  init_backup_dir
  dest="$BACKUP_DIR/$rel"
  if [ "$DRY_RUN" = 0 ]; then
    if ! { mkdir -p "$(dirname "$dest")" && cp -p "$path" "$dest"; }; then
      log "failed: backup of $path"
      FAILED=1
      return 1
    fi
  fi
  log "backed-up: $path -> $dest"
}

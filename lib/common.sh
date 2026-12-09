# Shared helpers for install.sh components. Sourced, not executed.
# Expects REPO_ROOT, DRY_RUN and FAILED to be set by install.sh.

# AGENT_DOTFILES_TS overrides the backup timestamp (tests only).
BACKUP_TS="${AGENT_DOTFILES_TS:-$(date +%Y%m%d-%H%M%S)}"
BACKUP_DIR="$HOME/.agent-dotfiles-backups/$BACKUP_TS"
BACKUP_READY=0

CHECK_OK=0
CHECK_MISSING=0
CHECK_DRIFT=0
CHECK_SKIPPED=0
CHECK_PREV=""   # previous counted prefix, so "backed-up" + "linked" counts one item once

# Print a status line and count it. Does not go through log, so it is never counted twice.
report_status() {
  local status="$1" item="$2" detail="${3:-}"
  case "$status" in
    ok) CHECK_OK=$((CHECK_OK + 1)) ;;
    missing) CHECK_MISSING=$((CHECK_MISSING + 1)) ;;
    drift) CHECK_DRIFT=$((CHECK_DRIFT + 1)) ;;
    skipped) CHECK_SKIPPED=$((CHECK_SKIPPED + 1)) ;;
    *) echo "report_status: bad status: $status" >&2; return 2 ;;
  esac
  if [ -n "$detail" ]; then
    printf '%s: %s (%s)\n' "$status" "$item" "$detail"
  else
    printf '%s: %s\n' "$status" "$item"
  fi
}

# Check mode only: count a log line by its prefix and set LOG_STATUS (ok|missing|drift|skipped).
# LOG_STATUS stays empty for lines that are not counted (no status prefix, or second half of one item).
count_log_line() {
  local prefix="${1%%:*}" prev="$CHECK_PREV"
  CHECK_PREV="$prefix"
  LOG_STATUS=""
  case "$prefix" in
    unchanged|mcp-ok) LOG_STATUS=ok ;;
    created|missing|seeded|mcp-added) LOG_STATUS=missing ;;
    linked) [ "$prev" = backed-up ] || LOG_STATUS=missing ;;
    changed|backed-up|drift|appended|stale) LOG_STATUS=drift ;;
    skipped) LOG_STATUS=skipped ;;
  esac
  case "$LOG_STATUS" in
    ok) CHECK_OK=$((CHECK_OK + 1)) ;;
    missing) CHECK_MISSING=$((CHECK_MISSING + 1)) ;;
    drift) CHECK_DRIFT=$((CHECK_DRIFT + 1)) ;;
    skipped) CHECK_SKIPPED=$((CHECK_SKIPPED + 1)) ;;
  esac
}

print_check_summary() {
  echo "check: $CHECK_OK ok, $CHECK_MISSING missing, $CHECK_DRIFT drift, $CHECK_SKIPPED skipped"
  if [ $((CHECK_MISSING + CHECK_DRIFT)) = 0 ] && [ "$FAILED" = 0 ]; then
    echo "aligned"
  else
    echo "not aligned"
  fi
}

log() {
  local prefix=""
  if [ "$CHECK" = 1 ]; then
    count_log_line "$*"
    # Show the normalized status, e.g. "linked: x" becomes "missing: x".
    [ -z "$LOG_STATUS" ] || set -- "$LOG_STATUS: ${*#*: }"
  elif [ "$DRY_RUN" = 1 ]; then
    prefix="DRY-RUN "
  fi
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

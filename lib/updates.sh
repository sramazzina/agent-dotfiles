# Update check: --check-updates (look, write the cache) and --upgrade (apply). Sourced, not executed.
# Needs lib/common.sh, lib/env.sh and lib/github_release.sh sourced first.
#
# Component contract (an id is "tool_<name>", "dotfiles", "oh_my_zsh", "zsh_plugins", ...):
#   <id>_outdated        prints nothing (current), ONE detail line (an update is available, e.g.
#                        "0.44.1 -> 0.45.0") or "skip <reason>" (cannot update now); returns non-zero
#                        when it cannot tell. Called inside $(...): it must ONLY print.
#   <id>_upgrade         optional; what --upgrade runs for an outdated id (default: <id>_apply).
#   <id>_always_upgrade  optional marker, instead of _outdated: the id has no cheap "is it current"
#                        test, so every --upgrade re-applies it.
#   <id>_notice          optional; prints one notice line or nothing. A notice is shown, never applied.
# An id whose <id>_status (when defined) does not say "ok" is not installed: it is left out silently.
# An id that defines none of the functions above is left out silently too.

UPDATE_CACHE_DIR="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles"
UPDATE_IDS=()

# Prints the first version number of <text> (v0.45.0, bun-v1.2.5, "uv 0.5.1 (abc)" -> 0.45.0, 1.2.5, 0.5.1).
# Returns 1 when there is none.
version_normalize() {
  local re='[0-9]+(\.[0-9]+)*'
  [[ "$1" =~ $re ]] || return 1
  printf '%s\n' "${BASH_REMATCH[0]}"
}

# Exit 0 iff <latest> is a strictly newer version than <installed>. Exit 1 otherwise, also when
# either side has no version number.
version_newer() {
  local a b top
  a="$(version_normalize "$1")" || return 1
  b="$(version_normalize "$2")" || return 1
  [ "$a" != "$b" ] || return 1
  top="$(printf '%s\n%s\n' "$a" "$b" | sort -V | tail -n 1)"
  [ "$top" = "$b" ]
}

# gh_release_outdated <owner/repo> <installed-version-text>: the _outdated body of a GitHub-release tool.
# Prints "<installed> -> <latest>" when the latest release is newer. Returns 1 when it cannot tell
# (no version in the installed text, or the API call failed).
gh_release_outdated() {
  local installed latest
  installed="$(version_normalize "$2")" || return 1
  latest="$(gh_latest_tag "$1")" || return 1
  version_newer "$installed" "$latest" || return 0
  printf '%s → %s\n' "$installed" "$(version_normalize "$latest")"
}

# version_detail_outdated <installed-text> <latest-text>: prints "<installed> → <latest>" (numbers only)
# when <latest> is newer. Returns 1 when either side has no version number.
version_detail_outdated() {
  local installed latest
  installed="$(version_normalize "$1")" || return 1
  latest="$(version_normalize "$2")" || return 1
  version_newer "$installed" "$latest" || return 0
  printf '%s → %s\n' "$installed" "$latest"
}

# json_version_outdated <url> <installed-text>: the _outdated body of a tool whose vendor publishes
# {"version": "x.y.z", ...} at <url> (no token is sent). Returns 1 when it cannot tell.
json_version_outdated() {
  local json latest
  json="$(curl -fsSL --max-time 30 "$1")" || return 1
  latest="$(printf '%s' "$json" | jq -r '.version // empty')" || return 1
  [ -n "$latest" ] || return 1
  version_detail_outdated "$2" "$latest"
}

# Notice: apt packages that could be upgraded. Count only; this never runs apt update or sudo.
apt_upgradable_notice() {
  local out line n=0
  out="$("${APT_CMD:-apt}" list --upgradable 2>/dev/null)" || return 0
  while IFS= read -r line; do
    case "$line" in *"upgradable from"*) n=$((n + 1)) ;; esac
  done <<<"$out"
  if [ "$n" -gt 0 ]; then printf '%s apt packages upgradable (sudo apt upgrade)\n' "$n"; fi
  return 0
}

# Fills UPDATE_IDS: dotfiles first, the tools (not claude) in ENV_TOOLS order, then the shell items.
updates_build_ids() {
  local name
  UPDATE_IDS=(dotfiles)
  for name in "${ENV_TOOLS[@]}"; do
    [ "$name" = claude ] || UPDATE_IDS+=("tool_${name//-/_}")
    [ "$name" != nvm ] || UPDATE_IDS+=(tool_node_lts)
  done
  UPDATE_IDS+=(oh_my_zsh zsh_plugins)
}

# True when <id> takes part in the update check: installed (or no status) and at least one update function.
updates_id_active() {
  local id="$1" st fn defined=0
  for fn in outdated always_upgrade notice; do
    if declare -F "${id}_$fn" >/dev/null; then defined=1; fi
  done
  [ "$defined" = 1 ] || return 1
  if declare -F "${id}_status" >/dev/null; then
    st="$("${id}_status")" || return 1
    [ "${st%% *}" = ok ] || return 1
  fi
}

# --- dotfiles: the checkout this install.sh runs from. Acts only on a clean "main"; never merges. ---

dotfiles_status() {
  [ "$(git -C "$REPO_ROOT" rev-parse --abbrev-ref HEAD 2>/dev/null)" = main ] || { echo "skipped not on main"; return 0; }
  [ -z "$(git -C "$REPO_ROOT" status --porcelain --untracked-files=no 2>/dev/null)" ] || { echo "skipped local changes"; return 0; }
  echo ok
}

dotfiles_outdated() {
  local behind ahead
  behind="$(git_behind "$REPO_ROOT")" || return 1
  [ "$behind" -gt 0 ] || return 0
  ahead="$(git_ahead "$REPO_ROOT")" || return 1
  if [ "$ahead" -gt 0 ]; then echo "skip diverged from origin/main"; else echo "$behind commits"; fi
}

dotfiles_upgrade() { git -C "$REPO_ROOT" pull --ff-only -q; }

# Prints why <id> is left out when it is dotfiles with a status other than ok (the user must see it).
# Returns 1 when there is nothing to report.
updates_dotfiles_skip_reason() {
  local st
  [ "$1" = dotfiles ] || return 1
  st="$(dotfiles_status)" || return 1
  [ "${st%% *}" != ok ] || return 1
  printf '%s' "${st#skipped }"
}

# Prints the notice of <id>, if it defines one and has something to say. Never fails.
updates_notice_of() {
  local out=""
  declare -F "${1}_notice" >/dev/null || return 0
  out="$("${1}_notice")" || out=""
  printf '%s' "${out%%$'\n'*}"
}

# "skip <reason>" -> "<reason>"
updates_skip_reason() {
  local r="${1#skip}"
  printf '%s' "${r# }"
}

# Prints the cache-format lines: "item <id> <detail>", "skip <id> <reason>", "unknown <id>", "note <text>".
updates_collect() {
  local id out rc note
  updates_build_ids
  for id in "${UPDATE_IDS[@]}" apt_upgradable; do
    if note="$(updates_dotfiles_skip_reason "$id")"; then printf 'skip %s %s\n' "$id" "$note"; continue; fi
    updates_id_active "$id" || continue
    if declare -F "${id}_outdated" >/dev/null; then
      rc=0
      out="$("${id}_outdated")" || rc=$?
      out="${out%%$'\n'*}"
      if [ "$rc" != 0 ]; then
        printf 'unknown %s\n' "$id"
      else
        case "$out" in
          "") ;;
          skip|"skip "*) printf 'skip %s %s\n' "$id" "$(updates_skip_reason "$out")" ;;
          *) printf 'item %s %s\n' "$id" "$out" ;;
        esac
      fi
    fi
    note="$(updates_notice_of "$id")"
    if [ -n "$note" ]; then printf 'note %s\n' "$note"; fi
  done
  return 0
}

# Writes <content> to <file> through a temp file in the same directory, so a reader never sees half of it.
updates_write_atomic() {
  local file="$1" tmp
  tmp="$(mktemp "$file.XXXXXX")" || return 1
  if cat > "$tmp" && mv -f "$tmp" "$file"; then return 0; fi
  rm -f "$tmp"
  return 1
}

# PATH and platform gate for the update modes (same dirs as env_main). Returns 2 on an unsupported platform.
updates_prepare() {
  path_prepend "$HOME/.bun/bin"
  path_prepend "$HOME/.opencode/bin"
  path_prepend "$HOME/.local/bin"
  env_platform_gate || return 2
}

# --check-updates: collect, write the cache, print a summary. Always exits 0 (a failed look is not an error);
# a second check running at the same time makes this one a silent no-op.
updates_check_main() {
  local dir="$UPDATE_CACHE_DIR" lines kind rest count=0
  mkdir -p "$dir" || return 0
  exec 9>"$dir/check.lock"
  flock -n 9 || return 0
  env_load_tools
  lines="$(updates_collect)" || lines=""
  { printf '%s\n' "$lines" | grep -E '^(item|note) ' || true; } | updates_write_atomic "$dir/updates" || true
  date +%s | updates_write_atomic "$dir/last-check" || true
  while IFS=' ' read -r kind rest; do
    case "$kind" in
      item) echo "outdated: ${rest%% *} (${rest#* })"; count=$((count + 1)) ;;
      skip) echo "skipped: ${rest%% *} (${rest#* })" ;;
      unknown) echo "unknown: $rest" ;;
      note) echo "note: $rest" ;;
    esac
  done <<<"$lines"
  echo "updates: $count available"
  return 0
}

# --upgrade: apply every outdated id (one failure does not stop the others), re-apply the
# _always_upgrade ids, show the notices, drop the cache of pending updates.
updates_upgrade_main() {
  local id out rc note
  env_load_tools
  updates_build_ids
  if [ -n "${DOTFILES_UPGRADE_REEXEC:-}" ]; then
    env_main || return "$?"
    agents_main
  fi
  for id in "${UPDATE_IDS[@]}"; do
    declare -F "${id}_outdated" >/dev/null || continue
    # after the re-exec the checkout is already current: run the normal install, then the rest
    if [ "$id" = dotfiles ] && [ -n "${DOTFILES_UPGRADE_REEXEC:-}" ]; then continue; fi
    if note="$(updates_dotfiles_skip_reason "$id")"; then log "skipped: $id ($note)"; continue; fi
    updates_id_active "$id" || continue
    rc=0
    out="$("${id}_outdated")" || rc=$?
    out="${out%%$'\n'*}"
    if [ "$rc" != 0 ]; then log "unknown: $id"; continue; fi
    case "$out" in
      "") continue ;;
      skip|"skip "*) log "skipped: $id ($(updates_skip_reason "$out"))"; continue ;;
    esac
    if [ "$id" = dotfiles ]; then updates_dotfiles_pull_reexec "$out"; continue; fi
    updates_run_upgrade "$id" "$out"
  done
  for id in "${UPDATE_IDS[@]}"; do
    declare -F "${id}_always_upgrade" >/dev/null || continue
    updates_id_active "$id" || continue
    updates_run_upgrade "$id" always
  done
  for id in "${UPDATE_IDS[@]}" apt_upgradable; do
    updates_id_active "$id" || continue
    note="$(updates_notice_of "$id")"
    if [ -n "$note" ]; then log "note: $note"; fi
  done
  rm -f "$UPDATE_CACHE_DIR/updates"
  return 0
}

# Runs <id>_upgrade (or <id>_apply) and logs the result; a failure sets FAILED=1.
updates_run_upgrade() {
  local id="$1" detail="$2" fn="${1}_apply"
  declare -F "${id}_upgrade" >/dev/null && fn="${id}_upgrade"
  if "$fn"; then
    log "upgraded: $id ($detail)"
  else
    log "failed: $id"
    # shellcheck disable=SC2034 # FAILED is read by install.sh (exit code)
    FAILED=1
  fi
}

# Pulls the dotfiles checkout and restarts "install.sh --upgrade" from the new code (once: the marker
# variable stops a second restart). A failed pull is logged and the run goes on with the old code.
updates_dotfiles_pull_reexec() {
  if ! dotfiles_upgrade; then
    log "failed: dotfiles"
    # shellcheck disable=SC2034 # FAILED is read by install.sh (exit code)
    FAILED=1
    return 0
  fi
  log "pulled: dotfiles ($1), restarting from the new code"
  exec env DOTFILES_UPGRADE_REEXEC=1 "$REPO_ROOT/install.sh" --upgrade
}

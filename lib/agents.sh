# Agents component (Claude Code adapter): links, settings merge, MCP, dev profile. Sourced, not executed.

check_prerequisites() {
  local tool
  for tool in git jq claude gh serena serena-hooks uvx node npx; do
    if ! have "$tool"; then
      log "missing: $tool"
      [ "$CHECK" = 1 ] || case "$tool" in jq|claude) FAILED=1 ;; esac
    fi
  done
  if [ "$DRY_RUN" = 1 ]; then
    return 0   # auth probes would touch claude/gh; the contract says dry-run leaves them alone
  fi
  if have gh && ! gh auth status >/dev/null 2>&1; then
    log "skipped: gh-auth (not logged in)"
  fi
  if have claude && ! claude auth status >/dev/null 2>&1; then
    log "skipped: claude-auth (not logged in)"
  fi
}

link_all() {
  local f d name
  link_to "$HOME/.dotfiles" "$REPO_ROOT"
  link_to "$HOME/.claude/CLAUDE.md" "$REPO_ROOT/agents/claude/CLAUDE.md"
  link_to "$HOME/.claude/profiles/dev.md" "$REPO_ROOT/agents/claude/dev.md"
  # opencode falls back to ~/.claude/CLAUDE.md without this file; link the neutral rules (no Claude-only routing).
  # Same XDG rule as nvim_config_dir in lib/env.sh. link_to creates the directory only when missing.
  link_to "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/AGENTS.md" "$REPO_ROOT/AGENTS.md"
  for d in "$REPO_ROOT"/skills/*/; do
    [ -d "$d" ] || continue
    name="$(basename "$d")"
    link_to "$HOME/.claude/skills/$name" "$REPO_ROOT/skills/$name"
  done
}

# Report (never touch) a leftover legacy anchor from before the rename.
check_legacy_anchor() {
  if [ -e "$HOME/.agent-dotfiles" ] || [ -L "$HOME/.agent-dotfiles" ]; then
    log "drift: legacy anchor $HOME/.agent-dotfiles (migrate to ~/.dotfiles)"
  fi
}

# Report (never delete) links into this clone whose source no longer exists.
scan_stale() {
  local l t
  for l in "$HOME"/.claude/rules/* "$HOME"/.claude/skills/* "${XDG_CONFIG_HOME:-$HOME/.config}/opencode/AGENTS.md"; do
    [ -L "$l" ] || continue
    t="$(readlink "$l")"
    case "$t" in
      "$REPO_ROOT"/*) [ -e "$l" ] || log "stale: $l" ;;
    esac
  done
}

# Merge agents/claude/settings.fragment.json into ~/.claude/settings.json.
# enforce keys always win (hooks replaced as a whole); seed keys only when absent.
merge_settings() {
  local frag="$REPO_ROOT/agents/claude/settings.fragment.json"
  local target="$HOME/.claude/settings.json" local_json merged tmp mode k
  if ! have jq; then
    log "skipped: settings (jq missing)"
    [ "$CHECK" = 1 ] || FAILED=1
    return 0
  fi
  # Write through a symlinked settings.json so the user's link survives.
  if [ -L "$target" ]; then
    if [ ! -e "$target" ]; then
      log "failed: settings (dangling symlink $target)"
      FAILED=1
      return 0
    fi
    target="$(readlink -f "$target")"
  fi
  local_json="{}"
  if [ -e "$target" ]; then
    if ! jq -e 'type == "object"' "$target" >/dev/null 2>&1; then
      log "failed: settings (invalid JSON in $target; left untouched)"
      FAILED=1
      return 0
    fi
    local_json="$(cat "$target")"
  fi
  merged="$(jq -n --argjson l "$local_json" --slurpfile f "$frag" '
    $f[0] as $f
    | (($l * ($f.enforce | del(.hooks))) | .hooks = $f.enforce.hooks) as $m0
    | (reduce (["allow","ask","deny"][] | select($f.enforce.permissions[.] != null)) as $p ($m0;
        .permissions[$p] = (($l.permissions[$p] // []) + ($f.enforce.permissions[$p] - ($l.permissions[$p] // []))))) as $m1
    | (reduce (["soft_deny","allow","hard_deny","environment"][] | select($f.enforce.autoMode[.]? != null)) as $p ($m1;
        .autoMode[$p] = (($l.autoMode[$p] // []) + ($f.enforce.autoMode[$p] - ($l.autoMode[$p] // []))))) as $m
    | reduce ($f.seed | keys[]) as $k ($m; if has($k) then . else .[$k] = $f.seed[$k] end)')" || {
    log "failed: settings (merge)"
    FAILED=1
    return 0
  }
  if [ "$(jq -S . <<<"$local_json")" = "$(jq -S . <<<"$merged")" ]; then
    log "unchanged: $target"
    return 0
  fi
  while IFS= read -r k; do
    log "changed: settings.$k"
  done < <(jq -rn --argjson l "$local_json" --argjson m "$merged" --slurpfile f "$frag" \
    '$f[0].enforce | keys[] | select($l[.] != $m[.])')
  while IFS= read -r k; do
    log "seeded: settings.$k"
  done < <(jq -rn --argjson l "$local_json" --slurpfile f "$frag" \
    '$f[0].seed | keys[] | . as $k | select($l | has($k) | not)')
  # --check: the "changed: settings.<k>" lines above already count the drift; a backup line would count it twice
  [ "$CHECK" = 1 ] && return 0
  [ "$DRY_RUN" = 1 ] && { [ -e "$target" ] && copy_to_backup "$target"; return 0; }
  mode=600
  if [ -e "$target" ]; then
    mode="$(stat -c %a "$target")"
    copy_to_backup "$target" || return 0
  fi
  if ! mkdir -p "$(dirname "$target")"; then
    log "failed: settings (mkdir)"
    FAILED=1
    return 0
  fi
  if ! tmp="$(mktemp "$target.XXXXXX")"; then
    log "failed: settings (mktemp)"
    FAILED=1
    return 0
  fi
  if ! { printf '%s\n' "$merged" > "$tmp" && chmod "$mode" "$tmp"; }; then
    rm -f "$tmp"
    log "failed: settings (write)"
    FAILED=1
    return 0
  fi
  if ! mv -f "$tmp" "$target"; then
    rm -f "$tmp"
    log "failed: settings (mv)"
    FAILED=1
    return 0
  fi
}

# Register user-scope MCP servers from mcp/servers.json (read-only compare against ~/.claude.json).
# Only type/url/command/args and header NAMES are read from the live config; values never are.
register_mcp() {
  local manifest="$REPO_ROOT/mcp/servers.json" cfg="$HOME/.claude.json"
  local tool name transport cur drift var hdr rc srv missing
  for tool in claude jq; do
    if ! have "$tool"; then
      log "skipped: mcp ($tool missing)"
      [ "$CHECK" = 1 ] || FAILED=1
      return 0
    fi
  done
  if [ -e "$cfg" ] && ! jq -e 'type == "object"' "$cfg" >/dev/null 2>&1; then
    log "failed: mcp (cannot read $cfg)"
    FAILED=1
    return 0
  fi
  if ! jq -e '.servers | type == "array"' "$manifest" >/dev/null 2>&1; then
    log "failed: mcp (invalid manifest)"
    FAILED=1
    return 0
  fi
  while IFS= read -r srv; do
    name="$(jq -r .name <<<"$srv")"
    transport="$(jq -r .transport <<<"$srv")"
    cur=""
    [ -e "$cfg" ] && cur="$(jq -c --arg n "$name" '.mcpServers[$n] // empty | {type, url, command, args, headers: ((.headers // {}) | keys)}' "$cfg")"
    if [ -n "$cur" ]; then
      drift="$(jq -rn --argjson s "$srv" --argjson c "$cur" '
        [ (if ($c.type // "stdio") != $s.transport then "type" else empty end),
          (if $s.transport == "http" then
             (if $c.url != $s.url then "url" else empty end),
             (if ($c.headers | sort) != (($s.headers // {}) | keys | sort) then "headers" else empty end)
           else
             (if $c.command != $s.command then "command" else empty end),
             (if ($c.args // []) != ($s.agents.claude.args // $s.args // []) then "args" else empty end)
           end) ] | join(",")')"
      if [ -n "$drift" ]; then
        log "drift: mcp $name ($drift)"
      else
        log "mcp-ok: $name"
      fi
      continue
    fi
    # Absent: verify every referenced env var is set, then build argv piece by piece (no eval).
    local -a add=(claude mcp add --scope user)
    missing=""
    if [ "$transport" = http ]; then
      add+=(--transport http "$name" "$(jq -r .url <<<"$srv")")
      while IFS=$'\t' read -r hdr var; do
        [ -n "$hdr" ] || continue
        if [ -z "${!var:-}" ]; then missing="$var"; break; fi
        add+=(-H "$hdr: ${!var}")
      done < <(jq -r '(.headers // {}) | to_entries[] | [.key, .value.env] | @tsv' <<<"$srv")
    else
      add+=("$name" -- "$(jq -r .command <<<"$srv")")
      while IFS= read -r var; do add+=("$var"); done \
        < <(jq -r '(.agents.claude.args // .args // [])[]' <<<"$srv")
    fi
    if [ -n "$missing" ]; then
      if [ "$CHECK" = 1 ]; then
        log "missing: mcp $name (env $missing unset)"   # not registered yet: counted as missing, not as a failure
      else
        log "skipped: mcp $name (env $missing unset)"
        FAILED=1
      fi
      continue
    fi
    if [ "$DRY_RUN" = 0 ]; then
      rc=0
      "${add[@]}" >/dev/null 2>&1 || rc=$?
      if [ "$rc" != 0 ]; then
        log "failed: mcp $name (claude mcp add exit $rc)"
        FAILED=1
        continue
      fi
    fi
    log "mcp-added: $name"
  done < <(jq -c '.servers[]' "$manifest")
}

# Ensure <line> is in <file>: create, append, or leave unchanged. Honors DRY_RUN.
add_import() {
  local file="$1" line="$2"
  if [ ! -e "$file" ]; then
    [ "$DRY_RUN" = 1 ] || printf '%s\n' "$line" > "$file" || { log "failed: $file (write)"; FAILED=1; return 0; }
    log "created: $file"
  elif tr -d '\r' < "$file" | grep -qxF "$line"; then
    log "unchanged: $file"
  else
    if [ "$DRY_RUN" = 0 ]; then
      { [ ! -s "$file" ] || [ -z "$(tail -c1 "$file")" ] || printf '\n'; printf '%s\n' "$line"; } >> "$file" \
        || { log "failed: $file (append)"; FAILED=1; return 0; }
    fi
    log "appended: $file"
  fi
}

# Rewrite legacy "@~/.agent-dotfiles/" imports in <file> to "@~/.dotfiles/", dropping resulting duplicates. Honors DRY_RUN.
rewrite_legacy_imports() {
  local file="$1" tmp
  [ -f "$file" ] || return 0
  grep -q '^@~/\.agent-dotfiles/' "$file" || return 0
  if [ "$DRY_RUN" = 0 ]; then
    tmp="$(mktemp "$file.XXXXXX")" || { log "failed: $file (rewrite)"; FAILED=1; return 0; }
    { awk '
      /^@~\/\.agent-dotfiles\// { sub(/^@~\/\.agent-dotfiles\//, "@~/.dotfiles/") }
      /^@~\/\.dotfiles\// { if (seen[$0]++) next }
      { print }
    ' "$file" > "$tmp" && mv "$tmp" "$file"; } || { rm -f "$tmp"; log "failed: $file (rewrite)"; FAILED=1; return 0; }
  fi
  log "changed: $file (legacy imports)"
}

# Opt one project into the dev profile: CLAUDE.local.md imports + repo-local git exclude. Never commits.
enable_dev() {
  local dir="$1" file excl lang f available="" seen=""
  if [ ! -d "$dir" ]; then
    echo "not a directory: $dir" >&2
    exit 2
  fi
  for f in "$REPO_ROOT"/languages/*.md; do
    [ -e "$f" ] && available="$available $(basename "$f" .md)"
  done
  for lang in ${LANGS[@]+"${LANGS[@]}"}; do
    if [[ ! "$lang" =~ ^[A-Za-z0-9_-]+$ ]] || [ ! -f "$REPO_ROOT/languages/$lang.md" ]; then
      echo "unknown language: $lang" >&2
      echo "available:$available" >&2
      exit 2
    fi
  done
  file="$dir/CLAUDE.local.md"
  rewrite_legacy_imports "$file"
  add_import "$file" '@~/.claude/profiles/dev.md'
  for lang in ${LANGS[@]+"${LANGS[@]}"}; do
    case " $seen " in *" $lang "*) continue ;; esac
    seen="$seen $lang"
    add_import "$file" "@~/.dotfiles/languages/$lang.md"
  done

  if git -C "$dir" rev-parse --is-inside-work-tree >/dev/null 2>&1; then
    if git -C "$dir" check-ignore -q CLAUDE.local.md; then
      log "unchanged: ignore (CLAUDE.local.md already ignored)"
    else
      excl="$(git -C "$dir" rev-parse --git-path info/exclude)"
      case "$excl" in /*) ;; *) excl="$dir/$excl" ;; esac
      if [ "$DRY_RUN" = 0 ]; then
        # shellcheck disable=SC2034 # FAILED is the run-wide flag read by install.sh
        { mkdir -p "$(dirname "$excl")" \
          && { [ ! -s "$excl" ] || [ -z "$(tail -c1 "$excl")" ] || printf '\n' >> "$excl"; } \
          && printf '%s\n' 'CLAUDE.local.md' >> "$excl"; } \
          || { log "failed: $excl (write)"; FAILED=1; return 0; }
      fi
      log "appended: $excl"
    fi
  else
    log "skipped: ignore (not a git repo)"
  fi

  [ -e "$HOME/.claude/profiles/dev.md" ] || log "skipped: dev-profile-check (run install.sh first)"
  echo "First session in this project will ask to approve the external import — accept it."
}

agents_main() {
  check_prerequisites
  link_all
  check_legacy_anchor
  scan_stale
  merge_settings
  register_mcp
}

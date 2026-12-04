# Tests for the --check alignment report (agents component).

# Stub every tool agents_main looks for so an aligned machine has no missing prerequisite.
stub_tools() {
  local t
  for t in gh serena serena-hooks uvx node npx; do
    printf '#!/usr/bin/env bash\nexit 0\n' > "$TEST_HOME/bin/$t"
    chmod +x "$TEST_HOME/bin/$t"
  done
}

test_check_fresh_home_not_aligned() {
  setup_home
  run_install --only agents --check
  assert_eq 1 "$RC" "exit"
  assert_contains "$OUT" "missing:" "missing line"
  assert_contains "$OUT" "not aligned" "verdict"
  [ ! -e "$HOME/.claude/CLAUDE.md" ] || fail "--check changed the disk"
}

test_check_after_install_aligned() {
  setup_home
  stub_tools
  run_install
  assert_eq 0 "$RC" "install exit"
  # The claude stub registers nothing; write the live config the real CLI would have produced.
  cat > "$HOME/.claude.json" <<'JSON'
{"mcpServers":{
 "context7":{"type":"http","url":"https://mcp.context7.com/mcp","headers":{"CONTEXT7_API_KEY":"x"}},
 "serena":{"type":"stdio","command":"serena","args":["start-mcp-server","--context","claude-code","--project-from-cwd"],"env":{}}}}
JSON
  run_install --only agents --check
  assert_eq 0 "$RC" "check exit: $OUT"
  assert_contains "$OUT" "0 missing, 0 drift" "counts"
  assert_not_contains "$OUT" "not aligned" "verdict"
  assert_contains "$OUT" "aligned" "verdict"
}

test_check_without_jq_finishes() {
  setup_home
  local shim="$TEST_HOME/shim" d f
  mkdir -p "$shim"
  while IFS= read -r d; do
    [ -d "$d" ] || continue
    for f in "$d"/*; do
      { [ -x "$f" ] && [ ! -d "$f" ]; } || continue
      [ "$(basename "$f")" = jq ] && continue
      [ -e "$shim/$(basename "$f")" ] || ln -s "$f" "$shim/$(basename "$f")"
    done
  done < <(tr ':' '\n' <<<"$PATH")
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$shim" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" --only agents --check 2>&1)"
  RC=$?
  set -e
  assert_eq 1 "$RC" "exit"
  assert_contains "$OUT" "missing: jq" "jq line"
  assert_contains "$OUT" "check: " "summary line"
  assert_contains "$OUT" "skipped: settings" "dependent step skipped"
}

test_check_one_drifted_setting_counts_once() {
  setup_home
  stub_tools
  run_install
  assert_eq 0 "$RC" "install exit"
  jq '.idleCompaction = true' "$HOME/.claude/settings.json" > "$HOME/s.tmp" && mv "$HOME/s.tmp" "$HOME/.claude/settings.json"
  local before; before="$(backup_dirs)"
  run_install --only agents --check
  assert_eq 1 "$(printf '%s\n' "$OUT" | grep -c '^drift: settings\.')" "one drift line for the key"
  assert_contains "$OUT" "drift: settings.idleCompaction" "the key"
  assert_not_contains "$OUT" "backups" "no misleading backup line"
  assert_not_contains "$OUT" "backed-up" "no backup line"
  assert_contains "$OUT" ", 1 drift," "counted once"
  assert_eq "$before" "$(backup_dirs)" "no backup made"
}
backup_dirs() { { ls -d "$HOME"/.agent-dotfiles-backups/*/ 2>/dev/null || true; } | wc -l; }

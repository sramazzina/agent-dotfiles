# Tests for install.sh prerequisites and linking (Task 3).

test_fresh_install_links() {
  setup_home
  run_install
  assert_symlink_to "$HOME/.dotfiles" "$REPO_ROOT"
  assert_symlink_to "$HOME/.claude/CLAUDE.md" "$REPO_ROOT/agents/claude/CLAUDE.md"
  assert_symlink_to "$HOME/.claude/profiles/dev.md" "$REPO_ROOT/agents/claude/dev.md"
  { [ ! -e "$HOME/.claude/rules/java.md" ] && [ ! -L "$HOME/.claude/rules/java.md" ]; } || fail "rules layer still linked"
  assert_symlink_to "$HOME/.claude/skills/serena-query-project" "$REPO_ROOT/skills/serena-query-project"
  assert_contains "$OUT" "linked: $HOME/.claude/CLAUDE.md" "summary"
}

test_rerun_is_noop() {
  setup_home
  run_install
  run_install
  assert_eq "0" "$(printf '%s\n' "$OUT" | grep -c '^linked:' || true)" "linked lines on rerun"
  assert_eq "0" "$(printf '%s\n' "$OUT" | grep -c '^backed-up:' || true)" "backed-up lines on rerun"
  assert_contains "$OUT" "unchanged: $HOME/.claude/CLAUDE.md" "unchanged"
  [ ! -e "$HOME/.dotfiles-backups" ] || fail "backup dir created"
}

test_existing_real_files_backed_up() {
  setup_home
  mkdir -p "$HOME/.claude/skills/serena-query-project"
  echo old > "$HOME/.claude/CLAUDE.md"
  echo olds > "$HOME/.claude/skills/serena-query-project/SKILL.md"
  run_install
  assert_symlink_to "$HOME/.claude/CLAUDE.md" "$REPO_ROOT/agents/claude/CLAUDE.md"
  assert_symlink_to "$HOME/.claude/skills/serena-query-project" "$REPO_ROOT/skills/serena-query-project"
  local b
  b="$(ls -d "$HOME"/.dotfiles-backups/*/)"
  assert_eq "old" "$(cat "$b/.claude/CLAUDE.md")" "backed-up file"
  assert_eq "olds" "$(cat "$b/.claude/skills/serena-query-project/SKILL.md")" "backed-up dir"
  assert_contains "$OUT" "backed-up: $HOME/.claude/CLAUDE.md -> " "summary"
}

test_synced_untouched() {
  setup_home
  mkdir -p "$HOME/.claude/skills/synced"
  echo x > "$HOME/.claude/skills/synced/x"
  local ino; ino="$(stat -c %i "$HOME/.claude/skills/synced")"
  run_install
  assert_eq "x" "$(cat "$HOME/.claude/skills/synced/x")" "synced content"
  [ ! -L "$HOME/.claude/skills/synced" ] || fail "synced became a link"
  assert_eq "$ino" "$(stat -c %i "$HOME/.claude/skills/synced")" "synced inode"
  assert_not_contains "$OUT" "synced" "summary mentions synced"
  [ ! -e "$HOME/.dotfiles-backups" ] || fail "synced was backed up"
}

test_anchor_moved_clone() {
  setup_home
  ln -s /tmp/elsewhere "$HOME/.dotfiles"
  run_install
  assert_symlink_to "$HOME/.dotfiles" "$REPO_ROOT"
  assert_contains "$OUT" "backed-up: $HOME/.dotfiles -> " "summary"
  assert_symlink_to "$(ls -d "$HOME"/.dotfiles-backups/*/)/.dotfiles" "/tmp/elsewhere"
}

test_stale_link_reported() {
  setup_home
  mkdir -p "$HOME/.claude/rules"
  ln -s "$REPO_ROOT/rules/gone.md" "$HOME/.claude/rules/gone.md"
  run_install
  assert_contains "$OUT" "stale: $HOME/.claude/rules/gone.md" "stale"
  [ -L "$HOME/.claude/rules/gone.md" ] || fail "stale link removed"
}

test_old_rules_link_reported_stale() {
  setup_home
  mkdir -p "$HOME/.claude/rules"
  ln -s "$REPO_ROOT/rules/java.md" "$HOME/.claude/rules/java.md"
  run_install
  assert_contains "$OUT" "stale: $HOME/.claude/rules/java.md" "stale"
  [ -L "$HOME/.claude/rules/java.md" ] || fail "old link removed"
}

test_dry_run_changes_nothing() {
  setup_home
  local before after
  before="$(find "$HOME" | sort)"
  run_install --dry-run
  after="$(find "$HOME" | sort)"
  assert_eq "0" "$RC" "exit code"
  assert_eq "$before" "$after" "filesystem"
  echo old > "$HOME/.claude/CLAUDE.md" 2>/dev/null || { mkdir -p "$HOME/.claude"; echo old > "$HOME/.claude/CLAUDE.md"; }
  run_install --dry-run
  assert_eq "old" "$(cat "$HOME/.claude/CLAUDE.md")" "real file kept in dry-run"
  [ ! -L "$HOME/.claude/CLAUDE.md" ] || fail "dry-run linked over real file"
  [ ! -e "$HOME/.dotfiles-backups" ] || fail "dry-run created backup dir"
  [ -n "$OUT" ] || fail "no output"
  assert_eq "0" "$(printf '%s\n' "$OUT" | grep -vc '^DRY-RUN ' || true)" "lines without DRY-RUN prefix"
  assert_contains "$OUT" "DRY-RUN linked: $HOME/.claude/CLAUDE.md" "planned link"
}

test_runs_from_other_cwd() {
  setup_home
  cd /
  run_install
  assert_symlink_to "$HOME/.claude/CLAUDE.md" "$REPO_ROOT/agents/claude/CLAUDE.md"
  assert_symlink_to "$HOME/.dotfiles" "$REPO_ROOT"
}

test_usage_error() {
  setup_home
  run_install --bogus
  assert_eq "2" "$RC" "exit code"
}

test_clone_at_anchor_location() {
  setup_home
  mkdir "$HOME/.dotfiles"
  cp -a "$REPO_ROOT/install.sh" "$REPO_ROOT/lib" "$REPO_ROOT/agents" "$REPO_ROOT/languages" "$REPO_ROOT/skills" "$HOME/.dotfiles/"
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$PATH" "$HOME/.dotfiles/install.sh" --only agents 2>&1)"
  set -e
  [ -d "$HOME/.dotfiles" ] && [ ! -L "$HOME/.dotfiles" ] || fail "anchor not a real dir"
  [ -f "$HOME/.dotfiles/install.sh" ] || fail "repo damaged"
  assert_contains "$OUT" "unchanged: $HOME/.dotfiles" "anchor"
  [ ! -e "$HOME/.dotfiles-backups" ] || fail "repo was backed up"
  assert_symlink_to "$HOME/.claude/CLAUDE.md" "$HOME/.dotfiles/agents/claude/CLAUDE.md"
  [ -f "$HOME/.dotfiles/languages/java.md" ] || fail "language file missing"
}

test_backups_never_collide() {
  setup_home
  export DOTFILES_TS=20000101-000000
  mkdir -p "$HOME/.claude"
  echo one > "$HOME/.claude/CLAUDE.md"
  run_install
  rm "$HOME/.claude/CLAUDE.md"; echo two > "$HOME/.claude/CLAUDE.md"
  run_install
  local n; n="$(ls -d "$HOME"/.dotfiles-backups/*/ | wc -l)"
  assert_eq "2" "$n" "backup dirs"
  assert_eq "one" "$(cat "$HOME/.dotfiles-backups/20000101-000000/.claude/CLAUDE.md")" "first backup"
  assert_eq "two" "$(cat "$HOME/.dotfiles-backups/20000101-000000-1/.claude/CLAUDE.md")" "second backup"
}

test_link_failure_is_reported_and_run_continues() {
  setup_home
  mkdir -p "$HOME/.claude/profiles"
  chmod 555 "$HOME/.claude/profiles"
  run_install
  chmod 755 "$HOME/.claude/profiles"
  assert_eq 1 "$RC" "exit"
  assert_contains "$OUT" "failed: link $HOME/.claude/profiles/" "failed line"
  [ -f "$HOME/.claude/settings.json" ] || fail "settings step did not run"
}

test_clone_at_dotfiles_has_no_legacy_trace() {
  setup_home
  mkdir "$HOME/.dotfiles"
  cp -a "$REPO_ROOT/install.sh" "$REPO_ROOT/lib" "$REPO_ROOT/agents" "$REPO_ROOT/languages" "$REPO_ROOT/skills" "$HOME/.dotfiles/"
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$PATH" "$HOME/.dotfiles/install.sh" --only agents 2>&1)"
  CHECK_OUT="$(env PATH="$TEST_HOME/bin:$PATH" "$HOME/.dotfiles/install.sh" --check --only agents 2>&1)"
  set -e
  assert_contains "$OUT" "unchanged: $HOME/.dotfiles" "anchor"
  [ ! -e "$HOME/.dotfiles-backups" ] || fail "repo was backed up"
  case "$OUT$CHECK_OUT" in *agent-dotfiles*) fail "output mentions legacy name" ;; esac
}

test_legacy_real_dir_reported_not_touched() {
  setup_home
  mkdir "$HOME/.agent-dotfiles"
  cp -a "$REPO_ROOT/install.sh" "$REPO_ROOT/lib" "$REPO_ROOT/agents" "$REPO_ROOT/languages" "$REPO_ROOT/skills" "$HOME/.agent-dotfiles/"
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$PATH" "$HOME/.agent-dotfiles/install.sh" --only agents 2>&1)"
  set -e
  assert_symlink_to "$HOME/.dotfiles" "$(cd "$HOME/.agent-dotfiles" && pwd -P)"
  assert_contains "$OUT" "drift: legacy anchor $HOME/.agent-dotfiles (migrate to ~/.dotfiles)" "legacy"
  [ -d "$HOME/.agent-dotfiles" ] || fail "legacy dir touched"
  [ ! -L "$HOME/.agent-dotfiles" ] || fail "legacy dir became a link"
  [ -f "$HOME/.agent-dotfiles/install.sh" ] || fail "legacy content lost"
}

test_legacy_dangling_link_reported() {
  setup_home
  ln -s "$TEST_HOME/gone" "$HOME/.agent-dotfiles"
  run_install --only agents
  assert_contains "$OUT" "drift: legacy anchor $HOME/.agent-dotfiles (migrate to ~/.dotfiles)" "legacy"
  [ -L "$HOME/.agent-dotfiles" ] || fail "dangling link removed"
}

test_check_counts_legacy_anchor_as_drift() {
  setup_home
  mkdir "$HOME/.agent-dotfiles"
  run_install --only agents
  run_install --check --only agents
  assert_eq 1 "$RC" "not aligned"
  assert_contains "$OUT" "drift: legacy anchor" "reported in check"
}

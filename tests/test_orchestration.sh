# Default-run (no --only) contract: env, then agents. All tests run the full install.
source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# Bare machine: Ubuntu os-release, shims, nothing installed (SHIM_INSTALLED empty).
bare_machine() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  export SHIM_INSTALLED="" INSTALL_ALL=1
}
calls() { cat "$TEST_HOME/calls.log"; }
backup_count() { ls -d "$HOME"/.agent-dotfiles-backups/*/ 2>/dev/null | wc -l; }

# Full install (no --only) with a hermetic PATH: shims first, then a copy of /usr/bin without the
# commands in HIDDEN_CMDS and $EXTRA_HIDDEN, so host tools cannot hide what is under test.
run_full_clean() {
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"
  ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  if [ ! -L /bin ]; then ln -s /bin/* "$sb"/ 2>/dev/null || true; fi
  for n in $HIDDEN_CMDS ${EXTRA_HIDDEN:-}; do rm -f "$sb/$n"; done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$sb" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" "$@" 2>&1)"
  RC=$?
  set -e
}

# Path, type, size and symlink target of everything under $HOME. Excluded: calls.log (the shims
# append to it by design) and the dirs the harness writes before the run: bin (shims) and
# cleanbin (hermetic PATH). Nothing else is excluded.
home_snapshot() {
  find "$HOME" \( -path "$TEST_HOME/bin" -o -path "$TEST_HOME/cleanbin" \) -prune -o \
    -path "$TEST_HOME/calls.log" -prune -o -printf '%p %y %s %l\n' | sort
}

test_default_runs_env_then_agents() {
  bare_machine
  run_full_clean
  local env_line agent_line
  env_line="$(printf '%s\n' "$OUT" | grep -n '^platform: ' | head -1 | cut -d: -f1)"
  agent_line="$(printf '%s\n' "$OUT" | grep -n 'CLAUDE.md' | head -1 | cut -d: -f1)"
  [ -n "$env_line" ] || fail "no env log line"
  [ -n "$agent_line" ] || fail "no agent log line"
  [ "$env_line" -lt "$agent_line" ] || fail "env line $env_line does not precede agent line $agent_line"
  assert_contains "$OUT" "apt_packages" "env step ran"
  [ -L "$HOME/.claude/CLAUDE.md" ] || fail "agents component did not link CLAUDE.md"
}

test_env_failure_continues_to_agents() {
  bare_machine
  SHIM_FAIL=curl run_full_clean
  assert_eq 1 "$RC" "exit code"
  # a curl | sh tool in the middle failed, the later steps still ran
  assert_contains "$OUT" "failed: tool_uv" "mid-env tool failure"
  assert_contains "$OUT" "changed: zshrc" "later env step ran"
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  [ -L "$HOME/.claude/CLAUDE.md" ] || fail "agents component did not run after env failure"
}

test_dry_run_bare_machine_no_changes() {
  bare_machine
  local before after
  before="$(home_snapshot)"
  run_full_clean --dry-run
  after="$(home_snapshot)"
  assert_eq "$before" "$after" "files under HOME"
  assert_contains "$OUT" "would apply" "dry-run reports actions"
  assert_not_contains "$(calls)" "sudo" "no sudo call at all"
}

test_check_full_bare_machine() {
  bare_machine
  run_full_clean --check
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "check: " "summary line"
  assert_contains "$OUT" "missing: " "missing items"
  assert_not_contains "$(calls)" "sudo" "no sudo"
  assert_not_contains "$(calls)" "apt-get install" "no install"
  # "curl" alone also matches the dpkg-query for the curl package: look for the curl shim itself
  if grep -q '^curl ' "$TEST_HOME/calls.log"; then fail "curl was called in check mode"; fi
}

test_check_bare_machine_without_claude_and_jq() {
  bare_machine
  rm -f "$TEST_HOME/bin/claude"
  EXTRA_HIDDEN="claude jq" run_full_clean --check
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "check: " "summary line (run did not abort)"
  assert_contains "$OUT" "missing: tool_claude" "claude reported missing"
  assert_not_contains "$OUT" "failed:" "nothing counted as failed"
  assert_not_contains "$(calls)" "sudo" "no sudo"
}

test_second_run_quiet() {
  bare_machine
  run_full_clean
  # Run 1 really created the links. Its installers are shims that download nothing, so between the
  # runs the test brings the machine to the state a successful run leaves: detect files of the
  # script-installed tools, the oh-my-zsh tree, and the packages as installed (SHIM_INSTALLED).
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  make_repos_ok
  SHIM_INSTALLED="$(all_pkgs) gh" run_full_clean
  assert_eq 0 "$RC" "second run rc"
  local lines
  lines="$(printf '%s\n' "$OUT" | grep -E '^(changed|created|backed-up|linked|failed|would apply):' || true)"
  assert_eq "changed: tool_neovim" "$lines" "only neovim changes"
  assert_eq 0 "$(backup_count)" "no backup dir"
}

# Default-run (no --only) contract: env, then agents. All tests run the full install.
source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# Bare machine: Ubuntu os-release, shims, nothing installed (SHIM_INSTALLED empty).
bare_machine() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  export SHIM_INSTALLED="" INSTALL_ALL=1
}
calls() { cat "$TEST_HOME/calls.log"; }
backup_count() { { ls -d "$HOME"/.dotfiles-backups/*/ 2>/dev/null || true; } | wc -l; }

# Full install (no --only) with a hermetic PATH: shims first, then a copy of /usr/bin without the
# commands in HIDDEN_CMDS and $EXTRA_HIDDEN, so host tools cannot hide what is under test.
run_full_clean() {
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"
  ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  if [ ! -L /bin ]; then ln -s /bin/* "$sb"/ 2>/dev/null || true; fi
  for n in $HIDDEN_CMDS ${EXTRA_HIDDEN:-}; do rm -f "$sb/$n"; done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:${PATH_LOCAL_BIN:+$HOME/.local/bin:}$sb" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" "$@" 2>&1)"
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
  # the claude stub of setup_home sits first on PATH: remove it so that only the hidden-command logic counts
  rm -f "$TEST_HOME/bin/claude"
  EXTRA_HIDDEN="claude jq" run_full_clean --check
  # precondition: on the PATH of the run, neither command resolves
  local c
  for c in jq claude; do
    if env PATH="$TEST_HOME/bin:$TEST_HOME/cleanbin" sh -c "command -v $c" >/dev/null 2>&1; then fail "$c is still on the test PATH"; fi
  done
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "check: " "summary line (run did not abort)"
  assert_contains "$OUT" "missing: tool_claude" "claude reported missing"
  assert_not_contains "$OUT" "failed:" "nothing counted as failed"
  assert_not_contains "$(calls)" "sudo" "no sudo"
}

test_second_run_quiet() {
  # Bare machine, stateful shims: run 1 really applies every env item, run 2 must be quiet.
  # Exercised for real: apt universe (already ok), apt packages (stateful apt-get/dpkg-query), bat/fd links,
  # gh and docker repos (keyring and source written under the hermetic apt dirs, via sudo that really
  # runs), the curl|sh tools (claude herdr herdr-core opencode uv bun nvm, tree-sitter via the nvm default Node npm stub), the release tools (lazygit
  # lazydocker procs glow: JSON, archive and checksum fixtures), neovim (nvim stub), oh-my-zsh (+ template
  # .zshrc cleanup), plugins (git clone creates the dir), theme and .zshrc links, login shell (chsh
  # state read back by getent). Not stateful: apt_universe (ok from the start).
  bare_machine
  setup_stateful_shims
  export SHIM_LOGIN_SHELL=/bin/bash
  # The fresh-machine case: ~/.local/bin is NOT on the starting PATH, and no claude exists anywhere (the
  # setup_home stub is removed and the host's own claude is hidden). The claude installer creates
  # ~/.local/bin/claude and the uv installer's shim creates serena and serena-hooks; env must put the
  # user bin dirs on PATH itself, or agents reports them missing and the release tools reinstall.
  rm -f "$TEST_HOME/bin/claude"
  export EXTRA_HIDDEN="claude uv uvx serena serena-hooks"
  run_full_clean
  assert_eq 0 "$RC" "first run rc"
  assert_not_contains "$OUT" "missing: " "no prerequisite missing in run 1 (user bin dirs are on PATH)"
  local items="apt_universe apt_packages local_bin_links gh_cli docker tool_claude tool_herdr tool_herdr_core tool_opencode tool_uv tool_serena tool_bun tool_nvm tool_tree_sitter tool_neovim tool_lazygit tool_lazydocker tool_procs tool_glow nvim_config oh_my_zsh zsh_plugins zsh_theme zshrc login_shell" i
  for i in $items; do
    case "$i" in apt_universe) continue ;; esac   # already ok on a bare Ubuntu: nothing to apply
    assert_contains "$OUT" "changed: $i" "run 1 applied $i"
  done
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  # the claude stub registers no MCP server: write the live config the real CLI would have produced
  cat > "$HOME/.claude.json" <<'JSON'
{"mcpServers":{
 "context7":{"type":"http","url":"https://mcp.context7.com/mcp","headers":{"CONTEXT7_API_KEY":"x"}},
 "serena":{"type":"stdio","command":"serena","args":["start-mcp-server","--context","claude-code","--project-from-cwd"],"env":{}}}}
JSON
  local inode before_backups; inode="$(stat -c %i "$HOME/.zshrc")"; before_backups="$(backup_count)"
  run_full_clean
  assert_eq 0 "$RC" "second run rc"
  for i in $items; do
    assert_contains "$OUT" "unchanged: $i" "run 2 left $i alone"
  done
  local lines
  lines="$(printf '%s\n' "$OUT" | grep -E '^(changed|created|backed-up|linked|failed|would apply):' || true)"
  assert_eq "" "$lines" "run 2 prints no changed/created/... line"
  assert_not_contains "$OUT" "backed-up:" "no backup"
  assert_not_contains "$OUT" "created:" "nothing created"
  assert_eq "$before_backups" "$(backup_count)" "no new backup dir"
  assert_eq "$inode" "$(stat -c %i "$HOME/.zshrc")" ".zshrc link is the same object"
  run_full_clean --check
  assert_eq 0 "$RC" "--check after a run"
  assert_contains "$OUT" "aligned" "check says aligned"
}

test_nvm_node_on_path_for_agents() {
  # node and npx come from the nvm default version: env puts its bin dir on PATH for the agents component.
  bare_machine
  make_repos_ok
  mkdir -p "$HOME/.nvm/node/bin"
  printf '#!/bin/sh\n' > "$HOME/.nvm/node/bin/node"; cp "$HOME/.nvm/node/bin/node" "$HOME/.nvm/node/bin/npx"
  chmod +x "$HOME/.nvm/node/bin/node" "$HOME/.nvm/node/bin/npx"
  cat > "$HOME/.nvm/nvm.sh" <<'NVM'
nvm() {
  case "$1 $2" in
    "which default") echo "$HOME/.nvm/node/bin/node" ;;
    "version lts/*") echo v20.18.0 ;;
    *) return 1 ;;
  esac
}
NVM
  SHIM_INSTALLED="$(all_pkgs) gh" EXTRA_HIDDEN="node npx" run_full_clean --check
  assert_not_contains "$OUT" "missing: node" "node found through the nvm default"
  assert_not_contains "$OUT" "missing: npx" "npx found through the nvm default"
  # control: without the nvm bin dir the same run reports node missing
  rm -rf "$HOME/.nvm/node"
  SHIM_INSTALLED="$(all_pkgs) gh" EXTRA_HIDDEN="node npx" run_full_clean --check
  assert_contains "$OUT" "missing: node" "control: node missing without it"
}

test_env_user_bin_dirs_on_path_without_duplicates() {
  # env_main prepends the user bin dirs once, even when one is already on PATH
  local out
  setup_home
  out="$(PATH="$HOME/.bun/bin:/usr/bin" bash -c '
    REPO_ROOT="$1"; DRY_RUN=0; CHECK=0; FAILED=0
    source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/env.sh"
    OS_RELEASE_FILE=/nonexistent; env_main >/dev/null 2>&1 || true
    printf "%s" "$PATH"' _ "$REPO_ROOT")"
  assert_eq "$HOME/.local/bin:$HOME/.opencode/bin:$HOME/.bun/bin:/usr/bin" "$out" "PATH after env_main"
}

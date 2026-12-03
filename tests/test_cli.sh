# CLI flag tests: --only, --check, --help. Sourced by tests/run.sh.
source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

test_only_invalid_value() {
  setup_home
  run_install --only foo
  assert_eq 2 "$RC" "exit code"
  assert_contains "$OUT" "Usage" "usage text"
}

test_enable_dev_rejects_only_and_check() {
  setup_home
  mkdir -p "$TEST_HOME/p"
  run_install --enable-dev "$TEST_HOME/p" --only env
  assert_eq 2 "$RC" "exit code with --only"
  run_install --enable-dev "$TEST_HOME/p" --check
  assert_eq 2 "$RC" "exit code with --check"
}

test_only_env_skips_agents() {
  setup_home
  setup_env_shims
  write_os_release ubuntu debian noble
  INSTALL_ALL=1 run_install --only env --dry-run
  assert_eq 0 "$RC" "exit code"
  [ ! -e "$HOME/.claude/CLAUDE.md" ] || fail "agents component ran"
  assert_not_contains "$OUT" "CLAUDE.md" "agents output"
}

test_help_lists_new_flags() {
  setup_home
  run_install --help
  assert_contains "$OUT" "--only" "help"
  assert_contains "$OUT" "--check" "help"
}

source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

env_ready() { setup_home; setup_env_shims; write_os_release "$@"; }

test_gate_ubuntu_x86_64_passes() {
  env_ready ubuntu debian noble; make_repos_ok
  SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_eq 0 "$RC" "exit code"
  assert_contains "$OUT" "platform: ubuntu noble x86_64" "platform line"
}

test_gate_mint_uses_ubuntu_codename() {
  env_ready linuxmint "ubuntu debian" wilma noble; make_repos_ok
  SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_eq 0 "$RC" "exit code"
  assert_contains "$OUT" "platform: linuxmint noble x86_64" "platform line"
}

test_gate_aarch64_passes() {
  env_ready ubuntu debian noble; make_repos_ok
  SHIM_UNAME=aarch64 SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_eq 0 "$RC" "exit code"
  assert_contains "$OUT" "platform: ubuntu noble aarch64" "platform line"
}

test_gate_platform_line_not_counted() {
  env_ready ubuntu debian noble; make_repos_ok
  SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  # the total must equal the item lines only: the platform line is not counted
  local items; items="$(printf '%s\n' "$OUT" | grep -c '^ok: ')"
  assert_contains "$OUT" "check: $items ok, 0 missing, 0 drift, 0 skipped" "summary"
  [ "$items" -ge 5 ] || fail "expected at least 5 ok items, got $items"
}

test_gate_refuses_fedora() {
  env_ready fedora ""  40
  # the platform gate stops the run before any installer: safe on the host PATH
  INSTALL_ALL=1 ALLOW_FULL_INSTALL=1 run_install
  assert_eq 2 "$RC" "exit code"
  assert_contains "$OUT" "unsupported platform" "refusal"
  [ ! -e "$HOME/.claude/CLAUDE.md" ] || fail "agents component ran"
}

test_gate_refuses_armv7() {
  env_ready ubuntu debian noble
  SHIM_UNAME=armv7l run_install --only env
  assert_eq 2 "$RC" "exit code"
  assert_contains "$OUT" "unsupported platform" "refusal"
}

test_gate_refuses_without_apt_get() {
  env_ready ubuntu debian noble
  rm "$TEST_HOME/bin/apt-get"
  # hide a real apt-get: PATH has only the shim dir and a few basics
  local sb="$TEST_HOME/basics" t
  mkdir -p "$sb"
  for t in bash env dirname basename readlink date mkdir cat; do ln -s "$(command -v "$t")" "$sb/$t"; done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$sb" "$(command -v bash)" "$REPO_ROOT/install.sh" --only env 2>&1)"; RC=$?
  set -e
  assert_eq 2 "$RC" "exit code"
  assert_contains "$OUT" "apt-get" "refusal mentions apt-get"
}

test_only_agents_skips_gate() {
  env_ready fedora "" 40
  run_install
  assert_eq 0 "$RC" "exit code"
  assert_not_contains "$OUT" "platform:" "gate must not run"
}

# Step engine: drive env_step directly with fake steps.
step_harness() {
  ( source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/env.sh"
    DRY_RUN="$1"; CHECK="$2"; FAILED=0; shift 2
    eval "$STEP_DEF"
    "$@"; echo "FAILED=$FAILED" )
}

test_step_ok_unchanged() {
  setup_home
  STEP_DEF='t_status() { echo ok; }; t_apply() { echo APPLIED; }'
  OUT="$(step_harness 0 0 env_step t)"
  assert_contains "$OUT" "unchanged: t" "ok"
  assert_not_contains "$OUT" "APPLIED" "no apply"
}

test_step_missing_applies() {
  setup_home
  STEP_DEF='t_status() { echo missing; }; t_apply() { :; }'
  OUT="$(step_harness 0 0 env_step t)"
  assert_contains "$OUT" "changed: t" "changed"
}

test_step_dry_run_does_not_apply() {
  setup_home
  STEP_DEF='t_status() { echo missing; }; t_apply() { echo APPLIED; }'
  OUT="$(step_harness 1 0 env_step t)"
  assert_contains "$OUT" "would apply: t" "dry-run"
  assert_not_contains "$OUT" "APPLIED" "no apply"
}

test_step_failure_is_loud_and_continues() {
  setup_home
  STEP_DEF='t_status() { echo missing; }; t_apply() { return 1; }; u_status() { echo ok; }'
  OUT="$(step_harness 0 0 env_step t; step_harness 0 0 env_step u)"
  assert_contains "$OUT" "failed: t" "failed"
  OUT="$(step_harness 0 0 eval 'env_step t; env_step u')"
  assert_contains "$OUT" "unchanged: u" "next step runs"
  assert_contains "$OUT" "FAILED=1" "FAILED set"
}

test_step_check_reports_status_with_detail() {
  setup_home
  STEP_DEF='t_status() { echo "missing ranger zoxide"; }; t_apply() { echo APPLIED; }'
  OUT="$(step_harness 1 1 eval 'env_step t; echo "n=$CHECK_MISSING"')"
  assert_contains "$OUT" "missing: t (ranger zoxide)" "detail"
  assert_contains "$OUT" "n=1" "counted once"
  assert_not_contains "$OUT" "APPLIED" "no apply"
  assert_not_contains "$OUT" "would apply" "no log line in check"
}

test_step_check_ok_counts_once() {
  setup_home
  STEP_DEF='t_status() { echo ok; }'
  OUT="$(step_harness 1 1 eval 'env_step t; echo "n=$CHECK_OK"')"
  assert_contains "$OUT" "ok: t" "line"
  assert_contains "$OUT" "n=1" "counted once"
}

test_env_sudo_runs_sudo_v_once() {
  setup_home; setup_env_shims
  ( PATH="$TEST_HOME/bin:$PATH"; source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/env.sh"; DRY_RUN=0; CHECK=0; FAILED=0
    env_sudo apt-get update; env_sudo apt-get install -y x )
  assert_eq 1 "$(grep -c '^sudo -v' "$TEST_HOME/calls.log")" "sudo -v count"
  assert_contains "$(cat "$TEST_HOME/calls.log")" "sudo apt-get install -y x" "sudo call"
}

test_env_sudo_failure() {
  setup_home; setup_env_shims
  OUT="$(PATH="$TEST_HOME/bin:$PATH"; SHIM_FAIL=sudo; export SHIM_FAIL; source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/env.sh"; DRY_RUN=0; CHECK=0; FAILED=0
    env_sudo true && echo RC0; echo "FAILED=$FAILED")"
  assert_contains "$OUT" "failed: sudo" "loud"
  assert_contains "$OUT" "FAILED=1" "flag"
  assert_not_contains "$OUT" "RC0" "return 1"
  # Guard: only the shim writes calls.log, so this proves the real /usr/bin/sudo never ran.
  assert_contains "$(cat "$TEST_HOME/calls.log")" "sudo -v" "shim sudo was used"
}

test_env_sudo_refused_in_dry_run() {
  setup_home; setup_env_shims
  ( source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/env.sh"; DRY_RUN=1; CHECK=0; FAILED=0
    env_sudo true 2>/dev/null && exit 9; exit 0 )
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "sudo" "sudo never called"
}

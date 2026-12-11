source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

env_ready() { setup_home; setup_env_shims; write_os_release ubuntu debian noble; }

test_apt_installs_only_missing() {
  env_ready; make_repos_ok
  SHIM_INSTALLED="$(all_pkgs | sed 's/ranger//; s/zoxide//') gh" run_install --only env
  local installs; installs="$(grep 'apt-get install' "$TEST_HOME/calls.log")"
  assert_eq 1 "$(printf '%s\n' "$installs" | grep -c .)" "one install line"
  case "$installs" in *"ranger zoxide") ;; *) fail "install line should end with 'ranger zoxide': $installs" ;; esac
  assert_contains "$installs" "sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y" "noninteractive via env_sudo"
}

test_apt_all_present_no_install() {
  env_ready; make_repos_ok
  SHIM_INSTALLED="$(all_pkgs) gh" run_install --only env
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "apt-get install" "no install"
  assert_contains "$OUT" "unchanged: apt_packages" "unchanged"
}

test_apt_list_ignores_comments() {
  env_ready; make_repos_ok
  printf '# a comment\ngit\n  # indented comment\n\nranger\n' > "$TEST_HOME/list.txt"
  APT_LIST_FILE="$TEST_HOME/list.txt" SHIM_INSTALLED="gh" run_install --only env
  local installs; installs="$(grep 'apt-get install' "$TEST_HOME/calls.log")"
  case "$installs" in *"-y git ranger") ;; *) fail "unexpected install line: $installs" ;; esac
  assert_not_contains "$installs" "comment" "comment not passed"
  assert_not_contains "$installs" "#" "hash not passed"
}

test_bat_fd_links() {
  env_ready
  printf '#!/bin/sh\n' > "$TEST_HOME/bin/batcat"; printf '#!/bin/sh\n' > "$TEST_HOME/bin/fdfind"
  chmod +x "$TEST_HOME/bin/batcat" "$TEST_HOME/bin/fdfind"
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_eq "$TEST_HOME/bin/batcat" "$(readlink "$HOME/.local/bin/bat")" "bat link"
  assert_eq "$TEST_HOME/bin/fdfind" "$(readlink "$HOME/.local/bin/fd")" "fd link"
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_contains "$OUT" "unchanged: local_bin_links" "second run"
}

test_apt_check_reports_missing() {
  env_ready
  SHIM_INSTALLED="$(all_pkgs | sed 's/ranger//; s/zoxide//')" run_install --check --only env
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "missing: apt_packages (ranger zoxide)" "report"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "sudo" "no sudo in check"
}

test_universe_ok_when_enabled() {
  env_ready; make_repos_ok
  SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path
  assert_contains "$OUT" "unchanged: apt_universe" "unchanged"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "add-apt-repository" "not called"
}

# Regression #54: grep -q closes the pipe on the first match; a producer still writing gets SIGPIPE and,
# under pipefail, the status wrongly became drift. The shim prints 400 KB after the universe line.
test_universe_ok_with_large_apt_cache_output() {
  env_ready; make_repos_ok
  SHIM_APT_BIG=1 SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_contains "$OUT" "ok: apt_universe" "enabled universe is not drift"
  assert_not_contains "$OUT" "drift: apt_universe" "no false drift"
}

test_universe_disabled_is_enabled_via_sudo() {
  env_ready; make_repos_ok
  SHIM_NO_UNIVERSE=1 SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path
  assert_contains "$OUT" "changed: apt_universe" "changed"
  assert_contains "$(cat "$TEST_HOME/calls.log")" "sudo add-apt-repository -y universe" "recorded via sudo"
}

test_universe_disabled_is_drift_in_check() {
  env_ready; make_repos_ok
  SHIM_NO_UNIVERSE=1 SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_contains "$OUT" "drift: apt_universe (universe disabled)" "drift, not missing"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "add-apt-repository" "no change in check"
}

test_universe_skipped_on_debian() {
  setup_home; setup_env_shims; write_os_release debian "" bookworm
  make_repos_ok
  SHIM_NO_UNIVERSE=1 SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_contains "$OUT" "skipped: apt_universe" "check: skipped"
  assert_contains "$OUT" "1 skipped" "counted as skipped"
  assert_eq 0 "$RC" "skipped does not break alignment"
  SHIM_NO_UNIVERSE=1 SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path
  assert_contains "$OUT" "skipped: apt_universe" "real run: skipped"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "add-apt-repository" "never called on Debian"
}

test_local_bin_foreign_entries_left_alone() {
  env_ready
  printf '#!/bin/sh\n' > "$TEST_HOME/bin/batcat"; printf '#!/bin/sh\n' > "$TEST_HOME/bin/fdfind"
  chmod +x "$TEST_HOME/bin/batcat" "$TEST_HOME/bin/fdfind"
  mkdir -p "$HOME/.local/bin"
  # bat: a regular file of the user; fd: a symlink to something else
  echo "my own bat" > "$HOME/.local/bin/bat"; chmod +x "$HOME/.local/bin/bat"
  ln -s /somewhere/else "$HOME/.local/bin/fd"
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_eq "my own bat" "$(cat "$HOME/.local/bin/bat")" "regular file untouched"
  [ ! -L "$HOME/.local/bin/bat" ] || fail "bat became a link"
  assert_eq "/somewhere/else" "$(readlink "$HOME/.local/bin/fd")" "foreign link untouched"
  assert_contains "$OUT" "unchanged: local_bin_links" "nothing to do"
  assert_eq "0" "$(ls "$HOME"/.dotfiles-backups 2>/dev/null | wc -l)" "no backup of the foreign entries"
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path --check
  assert_contains "$OUT" "ok: local_bin_links" "check: ok"
}

test_apt_list_unreadable_fails_loud() {
  env_ready; make_repos_ok
  APT_LIST_FILE="$TEST_HOME/no-such-list.txt" SHIM_INSTALLED="gh" run_install --check --only env
  assert_contains "$OUT" "missing: apt_packages (package list unreadable: $TEST_HOME/no-such-list.txt)" "check reports it"
  assert_eq 1 "$RC" "check not aligned"
  APT_LIST_FILE="$TEST_HOME/no-such-list.txt" SHIM_INSTALLED="gh" run_install --only env
  assert_contains "$OUT" "failed: apt_packages" "real run fails loud"
  assert_eq 1 "$RC" "exit code"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "apt-get install" "no empty install"
}

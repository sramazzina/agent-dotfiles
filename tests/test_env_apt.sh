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

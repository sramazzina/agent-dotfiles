source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

env_ready() { setup_home; setup_env_shims; write_os_release "$@"; }

test_gh_repo_added_when_missing() {
  env_ready ubuntu debian noble
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  local calls; calls="$(cat "$TEST_HOME/calls.log")"
  assert_contains "$calls" "cli.github.com/packages stable main" "gh source line"
  assert_contains "$calls" "arch=amd64" "gh arch"
  assert_contains "$calls" "githubcli-archive-keyring.gpg" "gh keyring"
  assert_contains "$calls" "apt-get install -y gh" "gh install"
  assert_contains "$OUT" "changed: gh_cli" "gh changed"
}

test_gh_unchanged_when_present() {
  env_ready ubuntu debian noble
  : > "$APT_SOURCES_DIR/github-cli.list"
  SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path
  assert_contains "$OUT" "unchanged: gh_cli" "gh unchanged"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "cli.github.com" "no gh repo work"
}

test_docker_skipped_when_present() {
  env_ready ubuntu debian noble
  printf '#!/bin/sh\n' > "$TEST_HOME/bin/docker"; chmod +x "$TEST_HOME/bin/docker"
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "download.docker.com" "docker repo untouched"
  assert_contains "$OUT" "unchanged: docker" "docker unchanged"
}

test_docker_mint_uses_noble() {
  env_ready linuxmint "ubuntu debian" wilma noble
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  local calls; calls="$(cat "$TEST_HOME/calls.log")"
  assert_contains "$calls" "linux/ubuntu noble stable" "docker source line"
  assert_contains "$calls" "docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin" "docker packages"
  assert_contains "$calls" "usermod -aG docker" "docker group"
  assert_contains "$OUT" "note: log out and in again for the docker group" "group note"
}

test_docker_debian_uses_debian_path() {
  env_ready debian "" bookworm
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_contains "$(cat "$TEST_HOME/calls.log")" "linux/debian bookworm stable" "debian source line"
}

test_docker_arm64_arch() {
  env_ready ubuntu debian noble
  SHIM_UNAME=aarch64 SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_contains "$(grep 'download.docker.com' "$TEST_HOME/calls.log")" "arch=arm64" "docker arch"
}

test_repo_failure_propagates() {
  env_ready ubuntu debian noble
  SHIM_FAIL=sudo SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "failed: gh_cli" "gh failed"
  assert_contains "$OUT" "failed: docker" "docker failed"
  assert_not_contains "$OUT" "changed: docker" "no false success"
}

test_repos_check_no_sudo() {
  env_ready ubuntu debian noble
  SHIM_INSTALLED="$(all_pkgs)" run_install_clean_path --check
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "missing: gh_cli" "gh missing"
  assert_contains "$OUT" "missing: docker" "docker missing"
  assert_not_contains "$(cat "$TEST_HOME/calls.log")" "sudo" "no sudo in check"
}

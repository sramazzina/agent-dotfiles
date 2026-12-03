source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# Everything ok (repos, tools, shell), then tests break what they need.
shell_ready() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  make_repos_ok
}
run_shell() { SHIM_INSTALLED="${SHIM_INSTALLED:-$(all_pkgs) gh}" run_install_clean_path "$@"; }
calls() { cat "$TEST_HOME/calls.log"; }
# git shim that really creates the clone target (last argument), so a second run sees it.
git_creating_shim() {
  printf '#!/bin/sh\necho "git $*" >> "%s/calls.log"\nfor last; do :; done\nmkdir -p "$last"\n' "$TEST_HOME" > "$TEST_HOME/bin/git"
  chmod +x "$TEST_HOME/bin/git"
}
backup_count() { ls -d "$HOME"/.agent-dotfiles-backups/*/ 2>/dev/null | wc -l; }
write_old_zshrc() {
  rm -f "$HOME/.zshrc"   # shell_ready linked it to the repo file: never write through the link
  cat > "$HOME/.zshrc" <<'RC'
export PATH="$HOME/bin:$PATH"
export GITHUB_TOKEN="ghp_x1"
  export OPENROUTER_API_KEY=sk-x2
# export COMMENTED=nope
RC
}

test_zshrc_secret_names_only() {
  shell_ready; write_old_zshrc
  local mode
  for mode in --dry-run --check ""; do
    run_shell $mode
    assert_contains "$OUT" "note: move to ~/.config/exports/: GITHUB_TOKEN OPENROUTER_API_KEY" "names ($mode)"
    assert_not_contains "$OUT" "ghp_x1" "value 1 ($mode)"
    assert_not_contains "$OUT" "sk-x2" "value 2 ($mode)"
    assert_not_contains "$OUT" "COMMENTED" "comment ignored ($mode)"
    case "$mode" in
      --check)
        assert_contains "$OUT" "drift: zshrc" "check drift"
        assert_contains "$OUT" "0 missing, 1 drift" "note line is not counted"
        assert_eq 1 "$RC" "check not aligned" ;;
      --dry-run) assert_eq 0 "$RC" "dry rc"; assert_eq 0 "$(backup_count)" "dry run backs up nothing" ;;
    esac
  done
  assert_eq 0 "$RC" "real rc"
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  grep -q 'ghp_x1' "$HOME"/.agent-dotfiles-backups/*/.zshrc || fail "backup lost the old file"
}

test_zshrc_link_idempotent() {
  shell_ready; write_old_zshrc
  run_shell
  assert_eq 1 "$(backup_count)" "one backup dir"
  run_shell
  assert_contains "$OUT" "unchanged: zshrc" "second run"
  assert_not_contains "$OUT" "note: move" "no note when already linked"
  assert_eq "changed: tool_neovim" "$(printf %s "$OUT" | grep '^changed:')" "only neovim changes"
  assert_eq 1 "$(backup_count)" "no new backup dir"
  assert_eq 0 "$RC" "rc"
}

test_zshrc_old_symlink_backed_up_as_link() {
  shell_ready
  printf 'export SECRET_VIA_LINK=zzz-value\n' > "$TEST_HOME/old-rc"
  ln -sfn "$TEST_HOME/old-rc" "$HOME/.zshrc"
  run_shell --check
  assert_contains "$OUT" "note: move to ~/.config/exports/: SECRET_VIA_LINK" "target parsed (check)"
  run_shell
  assert_contains "$OUT" "note: move to ~/.config/exports/: SECRET_VIA_LINK" "target parsed"
  assert_not_contains "$OUT" "zzz-value" "no value"
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  assert_symlink_to "$(ls -d "$HOME"/.agent-dotfiles-backups/*/)/.zshrc" "$TEST_HOME/old-rc"
}

test_plugins_cloned_once() {
  shell_ready; git_creating_shim
  rm -rf "$HOME/.oh-my-zsh/custom/plugins"
  run_shell
  assert_eq 2 "$(grep -c '^git clone --depth 1 https://github.com/zsh-users/' "$TEST_HOME/calls.log")" "two clones"
  assert_contains "$(calls)" "git clone --depth 1 https://github.com/zsh-users/zsh-autosuggestions $HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions" "autosuggestions"
  assert_contains "$(calls)" "git clone --depth 1 https://github.com/zsh-users/zsh-syntax-highlighting $HOME/.oh-my-zsh/custom/plugins/zsh-syntax-highlighting" "highlighting"
  assert_contains "$OUT" "changed: zsh_plugins" "changed"
  run_shell
  assert_eq 2 "$(grep -c '^git clone' "$TEST_HOME/calls.log")" "no further clone"
  assert_contains "$OUT" "unchanged: zsh_plugins" "unchanged"
}

test_plugin_clone_failure_propagates() {
  shell_ready
  rm -rf "$HOME/.oh-my-zsh/custom/plugins"
  SHIM_FAIL=git run_shell
  assert_contains "$OUT" "failed: zsh_plugins" "failed"
  assert_eq 1 "$RC" "rc"
}

test_zsh_custom_override() {
  shell_ready; git_creating_shim
  rm -rf "$HOME/.oh-my-zsh/custom/plugins"
  ZSH_CUSTOM="$TEST_HOME/zc" run_shell
  assert_contains "$(calls)" "$TEST_HOME/zc/plugins/zsh-autosuggestions" "custom dir used"
  assert_symlink_to "$TEST_HOME/zc/themes/robbyrussell.zsh-theme" "$REPO_ROOT/shell/zsh/themes/robbyrussell.zsh-theme"
}

test_theme_linked() {
  shell_ready
  rm -f "$HOME/.oh-my-zsh/custom/themes/robbyrussell.zsh-theme"
  run_shell
  assert_contains "$OUT" "changed: zsh_theme" "changed"
  assert_symlink_to "$HOME/.oh-my-zsh/custom/themes/robbyrussell.zsh-theme" "$REPO_ROOT/shell/zsh/themes/robbyrussell.zsh-theme"
}

test_login_shell_chsh_recorded() {
  shell_ready
  SHIM_LOGIN_SHELL=/bin/bash run_shell
  assert_contains "$(calls)" "/zsh ${USER:-$(id -un)}" "chsh target user"
  grep -Eq "^sudo chsh -s /[^ ]*/zsh " "$TEST_HOME/calls.log" || fail "sudo chsh -s <zsh> not recorded"
  assert_contains "$OUT" "changed: login_shell" "changed"
  : > "$TEST_HOME/calls.log"
  SHIM_LOGIN_SHELL=/usr/bin/zsh run_shell
  assert_not_contains "$(calls)" "chsh" "no chsh when zsh"
  assert_contains "$OUT" "unchanged: login_shell" "unchanged"
}

test_login_shell_failure_and_check() {
  shell_ready
  SHIM_LOGIN_SHELL=/bin/bash SHIM_FAIL=sudo run_shell
  assert_contains "$OUT" "failed: login_shell" "failed"
  assert_eq 1 "$RC" "rc"
  : > "$TEST_HOME/calls.log"
  SHIM_LOGIN_SHELL=/bin/bash run_shell --check
  assert_contains "$OUT" "drift: login_shell (login shell is /bin/bash)" "check drift"
  assert_not_contains "$(calls)" "sudo" "no sudo in check"
}

test_oh_my_zsh_installer_runs_unattended_as_user() {
  shell_ready; rm -rf "$HOME/.oh-my-zsh"; rm -f "$HOME/.zshrc"
  SHIM_CURL_MATCH=ohmyzsh SHIM_CURL_BODY='mkdir -p "$HOME/.oh-my-zsh/custom"; : > "$HOME/.oh-my-zsh/oh-my-zsh.sh"; echo "RUNZSH=$RUNZSH CHSH=$CHSH KEEP_ZSHRC=$KEEP_ZSHRC" > "$HOME/omz-env"' run_shell
  assert_contains "$OUT" "changed: oh_my_zsh" "changed"
  assert_eq "RUNZSH=no CHSH=no KEEP_ZSHRC=yes" "$(cat "$HOME/omz-env")" "installer env"
  assert_contains "$(calls)" "curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh" "official script"
  assert_not_contains "$(grep '^sudo ' "$TEST_HOME/calls.log" || true)" "ohmyzsh" "never sudo"
}

test_oh_my_zsh_failure_propagates() {
  shell_ready; rm -rf "$HOME/.oh-my-zsh"
  SHIM_FAIL=curl run_shell
  assert_contains "$OUT" "failed: oh_my_zsh" "failed"
  assert_eq 1 "$RC" "rc"
}

# The unattended installer writes a template ~/.zshrc when none exists, even with KEEP_ZSHRC=yes.
OMZ_BODY='mkdir -p "$HOME/.oh-my-zsh/custom"; : > "$HOME/.oh-my-zsh/oh-my-zsh.sh"; [ -e "$HOME/.zshrc" ] || [ -L "$HOME/.zshrc" ] || echo "export OMZ_TEMPLATE_VAR=1" > "$HOME/.zshrc"'

test_oh_my_zsh_template_does_not_survive() {
  shell_ready; rm -rf "$HOME/.oh-my-zsh"; rm -f "$HOME/.zshrc"
  SHIM_CURL_MATCH=ohmyzsh SHIM_CURL_BODY="$OMZ_BODY" run_shell
  assert_eq 0 "$RC" "rc"
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  assert_eq 0 "$(backup_count)" "template is not backed up"
  assert_not_contains "$OUT" "note: move" "template is not reported"
}

test_oh_my_zsh_keeps_original_zshrc_for_backup_and_report() {
  shell_ready; rm -rf "$HOME/.oh-my-zsh"; write_old_zshrc
  SHIM_CURL_MATCH=ohmyzsh SHIM_CURL_BODY="$OMZ_BODY" run_shell
  assert_contains "$OUT" "note: move to ~/.config/exports/: GITHUB_TOKEN OPENROUTER_API_KEY" "names of the original"
  assert_symlink_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
  grep -q 'ghp_x1' "$HOME"/.agent-dotfiles-backups/*/.zshrc || fail "original not backed up"
}

test_shell_check_mode_changes_nothing() {
  shell_ready; rm -rf "$HOME/.oh-my-zsh"; rm -f "$HOME/.zshrc"
  SHIM_LOGIN_SHELL=/bin/bash run_shell --check
  local i
  for i in oh_my_zsh zsh_plugins zsh_theme zshrc; do assert_contains "$OUT" "missing: $i" "$i missing"; done
  assert_contains "$OUT" "drift: login_shell" "a non-zsh login shell is drift"
  assert_eq 1 "$RC" "rc"
  assert_not_contains "$(calls)" "git clone" "no clone"
  assert_not_contains "$(calls)" "ohmyzsh" "no installer"
  [ ! -e "$HOME/.zshrc" ] || fail "check wrote ~/.zshrc"
}

test_repo_zshrc_has_no_home_literal() {
  assert_eq 0 "$(grep -c '/home/sramazzina' "$REPO_ROOT/shell/zsh/.zshrc" || true)" "home literal"
  assert_eq 0 "$(grep -ci 'p10k\|powerlevel' "$REPO_ROOT/shell/zsh/.zshrc" || true)" "p10k"
  assert_eq 0 "$(grep -c 'PATHvim' "$REPO_ROOT/shell/zsh/.zshrc" || true)" "broken line"
  local want
  for want in 'load_exports' 'NVM_DIR' 'nvm.sh' 'bash_completion' '.opencode/bin' '.local/bin' 'BUN_INSTALL' 'sdkman-init.sh'; do
    grep -q -- "$want" "$REPO_ROOT/shell/zsh/.zshrc" || fail "missing $want"
  done
  if command -v zsh >/dev/null 2>&1; then
    zsh -n "$REPO_ROOT/shell/zsh/.zshrc" || fail "zsh -n failed"
  else
    echo "SKIPPED zsh -n: zsh is not installed on this host" >&2
  fi
}

test_link_steps_report_changed_after_an_earlier_failure() {
  shell_ready
  rm -f "$HOME/.local/bin/uv" "$HOME/.zshrc" "$HOME/.oh-my-zsh/custom/themes/robbyrussell.zsh-theme"
  SHIM_FAIL=curl run_shell
  assert_contains "$OUT" "failed: tool_uv" "earlier step failed"
  assert_contains "$OUT" "changed: zshrc" "zshrc"
  assert_contains "$OUT" "changed: zsh_theme" "theme"
  assert_not_contains "$OUT" "failed: zshrc" "no false failure"
  assert_not_contains "$OUT" "failed: zsh_theme" "no false failure"
  assert_eq 1 "$RC" "rc"
}

test_login_shell_missing_without_passwd_entry() {
  shell_ready
  printf '#!/bin/sh\nexit 2\n' > "$TEST_HOME/bin/getent"
  run_shell --check
  assert_contains "$OUT" "missing: login_shell" "no passwd entry is missing, not drift"
}

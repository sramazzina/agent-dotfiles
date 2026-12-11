# Tests for the opencode global AGENTS.md link (issue #69).

test_opencode_agents_link_created() {
  setup_home
  mkdir -p "$HOME/.config/opencode"
  echo '{}' > "$HOME/.config/opencode/service.json"
  run_install
  assert_symlink_to "$HOME/.config/opencode/AGENTS.md" "$REPO_ROOT/AGENTS.md"
  assert_eq "{}" "$(cat "$HOME/.config/opencode/service.json")" "service.json untouched"
  assert_contains "$OUT" "linked: $HOME/.config/opencode/AGENTS.md" "summary"
}

test_opencode_agents_link_check_ok() {
  setup_home
  run_install
  run_install --only agents --check
  assert_contains "$OUT" "ok: $HOME/.config/opencode/AGENTS.md" "ok line"
  assert_not_contains "$OUT" "missing: $HOME/.config/opencode/AGENTS.md" "missing line"
}

test_opencode_agents_link_check_missing_and_drift() {
  setup_home
  run_install --only agents --check
  assert_contains "$OUT" "missing: $HOME/.config/opencode/AGENTS.md" "missing"
  [ ! -e "$HOME/.config/opencode" ] || fail "--check created the opencode dir"
  mkdir -p "$HOME/.config/opencode"
  ln -s /tmp/elsewhere "$HOME/.config/opencode/AGENTS.md"
  run_install --only agents --check
  assert_contains "$OUT" "drift: $HOME/.config/opencode/AGENTS.md" "drift"
}

test_opencode_agents_real_file_backed_up() {
  setup_home
  mkdir -p "$HOME/.config/opencode"
  echo mine > "$HOME/.config/opencode/AGENTS.md"
  run_install
  assert_symlink_to "$HOME/.config/opencode/AGENTS.md" "$REPO_ROOT/AGENTS.md"
  assert_eq "mine" "$(cat "$(ls -d "$HOME"/.dotfiles-backups/*/)/.config/opencode/AGENTS.md")" "backup"
  assert_contains "$OUT" "backed-up: $HOME/.config/opencode/AGENTS.md -> " "summary"
}

test_opencode_agents_link_honors_xdg() {
  setup_home
  export XDG_CONFIG_HOME="$HOME/xdg"
  run_install
  assert_symlink_to "$HOME/xdg/opencode/AGENTS.md" "$REPO_ROOT/AGENTS.md"
  [ ! -e "$HOME/.config/opencode/AGENTS.md" ] || fail "linked under ~/.config despite XDG_CONFIG_HOME"
}

test_opencode_agents_link_dry_run_writes_nothing() {
  setup_home
  run_install --dry-run
  assert_contains "$OUT" "linked: $HOME/.config/opencode/AGENTS.md" "dry-run line"
  [ ! -e "$HOME/.config/opencode" ] || fail "dry-run created the opencode dir"
}

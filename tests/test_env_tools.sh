source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# Repos ok, tools NOT ok (tests opt in with make_tools_ok).
env_ready() {
  setup_home; setup_env_shims; write_os_release "$@"
  : > "$APT_SOURCES_DIR/github-cli.list"
  printf '#!/bin/sh\n' > "$TEST_HOME/bin/docker"; chmod +x "$TEST_HOME/bin/docker"
}
run_tools() { SHIM_INSTALLED="${SHIM_INSTALLED:-$(all_pkgs) gh}" run_install_clean_path "$@"; }
calls() { cat "$TEST_HOME/calls.log"; }

test_tools_skip_when_present() {
  env_ready ubuntu debian noble; make_tools_ok
  run_tools
  local c h; c="$(calls)"
  for h in claude.ai herdr.dev opencode.ai astral.sh bun.sh nvm-sh; do assert_not_contains "$c" "$h" "no curl for $h"; done
  for h in claude herdr herdr_core opencode uv bun nvm; do assert_contains "$OUT" "unchanged: tool_$h" "unchanged $h"; done
}

test_tool_install_never_sudo() {
  env_ready ubuntu debian noble
  SHIM_CURL_BODY='true' run_tools
  local h c; c="$(grep '^sudo ' "$TEST_HOME/calls.log" || true)"
  for h in claude.ai herdr.dev opencode.ai nvm-sh astral.sh bun.sh; do assert_not_contains "$c" "$h" "sudo with $h"; done
  assert_contains "$(calls)" "curl -fsSL https://claude.ai/install.sh" "claude installer fetched"
  assert_contains "$(calls)" "curl -fsSL https://herdr.dev/install.sh" "herdr fetched"
  assert_contains "$(calls)" "curl -fsSL https://releases.herdr.dev/core/install.sh" "herdr core fetched"
  assert_contains "$(calls)" "curl -LsSf https://astral.sh/uv/install.sh" "uv fetched"
  assert_contains "$(calls)" "curl -fsSL https://bun.sh/install" "bun fetched"
}

test_tool_installer_creates_file_through_pipe() {
  env_ready ubuntu debian noble
  SHIM_CURL_MATCH=claude.ai SHIM_CURL_BODY='mkdir -p "$HOME/.local/bin"; : > "$HOME/.local/bin/claude"' run_tools
  [ -e "$HOME/.local/bin/claude" ] || fail "installer body did not run through the pipe"
  assert_contains "$OUT" "changed: tool_claude" "claude changed"
}

test_tool_curl_failure_propagates() {
  env_ready ubuntu debian noble
  SHIM_FAIL=curl SHIM_CURL_BODY='true' run_tools
  assert_eq 1 "$RC" "exit code"
  local t
  for t in claude herdr herdr_core opencode uv bun nvm; do assert_contains "$OUT" "failed: tool_$t" "failed $t"; done
  assert_not_contains "$OUT" "changed: tool_claude" "no false success"
}

test_opencode_no_modify_path() {
  env_ready ubuntu debian noble
  SHIM_CURL_MATCH=opencode.ai SHIM_CURL_BODY='echo "installer-args: $*" >> "'"$TEST_HOME"'/calls.log"' run_tools
  assert_contains "$(calls)" "curl -fsSL https://opencode.ai/v2/install" "opencode fetched"
  assert_contains "$(calls)" "installer-args: --no-modify-path" "opencode args"
}

test_uv_no_modify_path_env() {
  env_ready ubuntu debian noble
  SHIM_CURL_MATCH=astral.sh SHIM_CURL_BODY='echo "uv-env: [${UV_NO_MODIFY_PATH:-unset}]" >> "'"$TEST_HOME"'/calls.log"' run_tools
  assert_contains "$(calls)" "uv-env: [1]" "UV_NO_MODIFY_PATH=1"
}

test_bun_does_not_touch_zshrc() {
  env_ready ubuntu debian noble
  local target="$TEST_HOME/repo-zshrc"
  echo "# guarded bun lines live here" > "$target"
  ln -s "$target" "$HOME/.zshrc"
  echo "# bashrc" > "$HOME/.bashrc"
  # Stub that mimics the real bun installer: it creates ~/.bun and edits the rc file of $SHELL
  # (same dispatch as `case $(basename "$SHELL")` in https://bun.sh/install).
  local body
  body='mkdir -p "$HOME/.bun/bin"; : > "$HOME/.bun/bin/bun"
case $(basename "$SHELL") in
  zsh) printf "\n# bun\nexport BUN_INSTALL=x\n" >> "$HOME/.zshrc" ;;
  bash) printf "\n# bun\nexport BUN_INSTALL=x\n" >> "$HOME/.bashrc" ;;
  fish) mkdir -p "$HOME/.config/fish"; printf "# bun\n" >> "$HOME/.config/fish/config.fish" ;;
  *) ;;
esac'
  SHELL=/usr/bin/zsh SHIM_CURL_MATCH=bun.sh SHIM_CURL_BODY="$body" run_tools
  assert_eq "# guarded bun lines live here" "$(cat "$target")" "zshrc target unchanged"
  assert_eq "# bashrc" "$(cat "$HOME/.bashrc")" "bashrc unchanged"
  # the zshrc item then replaces the user's link; the old link (and its target) survive in the backup
  assert_symlink_to "$(ls -d "$HOME"/.dotfiles-backups/*/)/.zshrc" "$target"
  [ -e "$HOME/.bun/bin/bun" ] || fail "bun must land in the real HOME"
  assert_contains "$OUT" "changed: tool_bun" "bun changed"
}

nvim_reports() {  # nvim_reports <version>: an nvim shim whose first line is "NVIM v<version>"
  printf '#!/bin/sh\necho "NVIM v%s"\necho "Build type: Release"\n' "$1" > "$TEST_HOME/bin/nvim"
}

test_neovim_missing_installs_pinned_version() {
  env_ready ubuntu debian noble; make_tools_ok
  rm "$TEST_HOME/bin/nvim"
  run_tools
  assert_eq 1 "$(grep -c '^nvim-script -v 0.12.7 --remove-apt$' "$TEST_HOME/calls.log")" "called once with the pin"
  assert_contains "$OUT" "changed: tool_neovim" "neovim changed"
}

test_neovim_pinned_version_unchanged() {
  env_ready ubuntu debian noble; make_tools_ok
  nvim_reports 0.12.7
  run_tools
  assert_eq 0 "$RC" "rc"
  assert_contains "$OUT" "unchanged: tool_neovim" "unchanged"
  assert_not_contains "$(calls)" "nvim-script" "script not called"
}

test_neovim_other_version_is_drift_then_applied() {
  env_ready ubuntu debian noble; make_tools_ok
  nvim_reports 0.10.4
  run_tools --check
  assert_eq 1 "$RC" "check rc"
  assert_contains "$OUT" "drift: tool_neovim" "drift in check"
  assert_contains "$OUT" "installed 0.10.4, pinned 0.12.7" "detail"
  run_tools
  assert_eq 1 "$(grep -c '^nvim-script -v 0.12.7 --remove-apt$' "$TEST_HOME/calls.log")" "applied with the pin"
  assert_contains "$OUT" "changed: tool_neovim" "changed"
}

test_neovim_check_and_dry_run_never_call_script() {
  env_ready ubuntu debian noble; make_tools_ok
  nvim_reports 0.10.4
  run_tools --check
  run_tools --dry-run
  assert_contains "$OUT" "would apply: tool_neovim" "dry-run plan"
  assert_not_contains "$(calls)" "nvim-script" "not called in check/dry-run"
}

test_neovim_failure_reported() {
  env_ready ubuntu debian noble; make_tools_ok
  nvim_reports 0.10.4
  printf '#!/bin/sh\nexit 1\n' > "$TEST_HOME/nvim-script"
  run_tools
  assert_eq 1 "$RC" "rc"
  assert_contains "$OUT" "failed: tool_neovim" "failed neovim"
}

test_neovim_status_missing_in_check() {
  env_ready ubuntu debian noble; make_tools_ok
  rm "$TEST_HOME/bin/nvim"
  run_tools --check
  assert_eq 1 "$RC" "rc"
  assert_contains "$OUT" "missing: tool_neovim" "missing"
}

test_nvm_drift_when_apt_nodejs() {
  env_ready ubuntu debian noble; make_tools_ok
  SHIM_INSTALLED="$(all_pkgs) gh nodejs" run_tools --check
  assert_contains "$OUT" "drift: tool_nvm (apt nodejs also installed)" "drift"
}

test_nvm_missing_without_installed_lts() {
  env_ready ubuntu debian noble; make_tools_ok
  printf 'nvm() { if [ "$1 $2" = "version lts/*" ]; then echo N/A; return 3; fi; return 1; }\n' > "$HOME/.nvm/nvm.sh"
  run_tools --check
  assert_contains "$OUT" "missing: tool_nvm" "no installed LTS"
}

test_nvm_apply_profile_devnull_then_install_lts() {
  env_ready ubuntu debian noble; make_tools_ok
  rm -rf "$HOME/.nvm"
  local body
  body='echo "nvm-profile: [${PROFILE:-unset}]" >> "'"$TEST_HOME"'/calls.log"
mkdir -p "$HOME/.nvm"
printf "nvm() { echo \"nvm-cmd: \$*\" >> \"%s/calls.log\"; if [ \"\$1 \$2\" = \"version lts/*\" ]; then echo v20.18.0; fi; }\n" "'"$TEST_HOME"'" > "$HOME/.nvm/nvm.sh"'
  SHIM_CURL_API_BODY='{"tag_name":"v9.9.9"}' SHIM_CURL_MATCH=nvm-sh SHIM_CURL_BODY="$body" run_tools
  assert_contains "$(calls)" "api.github.com/repos/nvm-sh/nvm/releases/latest" "latest tag resolved"
  assert_contains "$(calls)" "raw.githubusercontent.com/nvm-sh/nvm/v9.9.9/install.sh" "nvm url uses resolved tag"
  assert_contains "$(calls)" "nvm-profile: [/dev/null]" "PROFILE=/dev/null"
  assert_contains "$(calls)" "nvm-cmd: install --lts" "nvm install --lts"
  assert_contains "$OUT" "changed: tool_nvm" "nvm changed"
}

test_nvm_apply_creates_nvm_dir_before_installer() {
  # Real nvm installer refuses when NVM_DIR is set (the repo .zshrc exports it) but the directory is absent.
  env_ready ubuntu debian noble; make_tools_ok
  rm -rf "$HOME/.nvm"
  local body
  body='if [ -n "${NVM_DIR:-}" ] && [ ! -d "$NVM_DIR" ]; then echo "You have \$NVM_DIR set to \"$NVM_DIR\", but that directory does not exist." >&2; exit 1; fi
echo "nvm-dir-present" >> "'"$TEST_HOME"'/calls.log"
printf "nvm() { if [ \"\$1 \$2\" = \"version lts/*\" ]; then echo v20.18.0; fi; }\n" > "$NVM_DIR/nvm.sh"'
  NVM_DIR="$HOME/.nvm" SHIM_CURL_API_BODY='{"tag_name":"v9.9.9"}' SHIM_CURL_MATCH=nvm-sh SHIM_CURL_BODY="$body" run_tools
  assert_contains "$(calls)" "nvm-dir-present" "installer ran with NVM_DIR present"
  assert_contains "$OUT" "changed: tool_nvm" "nvm changed"
}

test_nvm_apply_pins_install_dir_when_xdg_set() {
  # Real installer installs to $NVM_DIR, else $XDG_CONFIG_HOME/nvm, else ~/.nvm; status only looks at ~/.nvm.
  env_ready ubuntu debian noble; make_tools_ok
  rm -rf "$HOME/.nvm"
  unset NVM_DIR
  export XDG_CONFIG_HOME="$HOME/.config"
  local body
  body='d="${NVM_DIR:-${XDG_CONFIG_HOME:+$XDG_CONFIG_HOME/nvm}}"; d="${d:-$HOME/.nvm}"
mkdir -p "$d"
printf "nvm() { if [ \"\$1 \$2\" = \"version lts/*\" ]; then echo v20.18.0; fi; }\n" > "$d/nvm.sh"'
  SHIM_CURL_API_BODY='{"tag_name":"v9.9.9"}' SHIM_CURL_MATCH=nvm-sh SHIM_CURL_BODY="$body" run_tools
  [ -r "$HOME/.nvm/nvm.sh" ] || fail "nvm not installed in ~/.nvm despite XDG_CONFIG_HOME"
  assert_contains "$OUT" "changed: tool_nvm" "nvm changed"
}

test_install_nvim_english() {
  local n; n="$(grep -c -E 'Installa|versione|manca|Scarico' "$REPO_ROOT/tools/install-nvim.sh" || true)"
  assert_eq 0 "$n" "italian words"
  bash -n "$REPO_ROOT/tools/install-nvim.sh"
}

test_install_nvim_supports_remove_apt() {
  assert_contains "$(grep -e '--remove-apt' "$REPO_ROOT/tools/install-nvim.sh")" "REMOVE_APT=1" "flag parsed"
}

test_nvm_api_failure_fails_without_fetching_installer() {
  env_ready ubuntu debian noble; make_tools_ok
  rm -rf "$HOME/.nvm"
  SHIM_CURL_API_BODY='{"tag_name":null}' run_tools
  assert_contains "$OUT" "failed: tool_nvm" "null tag fails"
  assert_not_contains "$(calls)" "raw.githubusercontent.com" "installer not fetched"
  : > "$TEST_HOME/calls.log"
  SHIM_FAIL=curl run_tools
  assert_contains "$OUT" "failed: tool_nvm" "curl failure fails"
  assert_not_contains "$(calls)" "raw.githubusercontent.com" "installer not fetched"
}

test_nvm_missing_with_apt_nodejs_still_installs() {
  env_ready ubuntu debian noble; make_tools_ok
  rm -rf "$HOME/.nvm"
  SHIM_INSTALLED="$(all_pkgs) gh nodejs" SHIM_CURL_API_BODY='{"tag_name":"v1.2.3"}' SHIM_CURL_MATCH=nvm-sh \
    SHIM_CURL_BODY='mkdir -p "$HOME/.nvm"; echo "nvm() { :; }" > "$HOME/.nvm/nvm.sh"' run_tools
  assert_contains "$(calls)" "nvm-sh/nvm/v1.2.3/install.sh" "installer fetched"
  assert_contains "$OUT" "changed: tool_nvm" "nvm changed"
}

test_nvm_drift_real_run_reports_without_installing() {
  env_ready ubuntu debian noble; make_tools_ok
  SHIM_INSTALLED="$(all_pkgs) gh nodejs" run_tools
  assert_contains "$OUT" "unchanged: tool_nvm (drift: apt nodejs also installed)" "drift reported"
  assert_not_contains "$(calls)" "nvm-sh" "installer not called"
  assert_not_contains "$(calls)" "api.github.com" "no api call"
}

# A uv shim that records its arguments and, on `uv tool install`, creates serena and serena-hooks.
fx_uv_shim() {
  mkdir -p "$HOME/.local/bin"
  cat > "$HOME/.local/bin/uv" <<'UV'
#!/bin/sh
echo "uv $*" >> "$TEST_HOME/calls.log"
if [ "$1 $2" = "tool install" ]; then
  for b in serena serena-hooks; do printf '#!/bin/sh\n' > "$HOME/.local/bin/$b"; chmod +x "$HOME/.local/bin/$b"; done
fi
exit 0
UV
  chmod +x "$HOME/.local/bin/uv"
}

test_serena_skip_when_present() {
  env_ready ubuntu debian noble; make_tools_ok
  fx_uv_shim
  run_tools
  assert_contains "$OUT" "unchanged: tool_serena" "unchanged"
  assert_not_contains "$(calls)" "uv tool install" "uv not called"
}

test_serena_installs_via_uv_never_sudo() {
  env_ready ubuntu debian noble; make_tools_ok
  fx_uv_shim
  rm -f "$HOME/.local/bin/serena" "$HOME/.local/bin/serena-hooks"
  run_tools
  assert_contains "$OUT" "changed: tool_serena" "changed"
  assert_contains "$(calls)" "uv tool install --python 3.13 --prerelease allow serena-agent" "uv args"
  assert_not_contains "$(grep '^sudo ' "$TEST_HOME/calls.log" || true)" "uv" "never sudo"
  { [ -x "$HOME/.local/bin/serena" ] && [ -x "$HOME/.local/bin/serena-hooks" ]; } || fail "binaries not created"
}

test_serena_missing_when_only_one_binary() {
  env_ready ubuntu debian noble; make_tools_ok
  rm -f "$HOME/.local/bin/serena-hooks"
  run_tools --check
  assert_contains "$OUT" "missing: tool_serena" "both binaries are needed"
}

test_serena_failure_reported() {
  env_ready ubuntu debian noble; make_tools_ok
  printf '#!/bin/sh\nexit 1\n' > "$HOME/.local/bin/uv"; chmod +x "$HOME/.local/bin/uv"
  rm -f "$HOME/.local/bin/serena"
  run_tools
  assert_eq 1 "$RC" "rc"
  assert_contains "$OUT" "failed: tool_serena" "failed"
}

test_install_nvim_token_never_on_argv() {
  local hits
  hits="$(grep -nE 'Bearer \$\{?GITHUB_TOKEN|--header[^#]*GITHUB_TOKEN|-H[[:space:]]+"[^"]*GITHUB_TOKEN' "$REPO_ROOT/tools/install-nvim.sh" || true)"
  assert_eq "" "$hits" "no argv header carries the token"
  assert_contains "$(cat "$REPO_ROOT/tools/install-nvim.sh")" "-H @<(printf" "curl reads the header from a pipe"
}

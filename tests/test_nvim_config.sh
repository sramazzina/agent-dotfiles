source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# neovim starter config: kickstart.nvim init.lua seeded once when no nvim config dir exists.
# The kickstart URL is a fixture served by the curl shim through SHIM_CURL_MAP.

KICKSTART_RE='nvim-lua/kickstart\.nvim/master/init\.lua$'

nvc_ready() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  : > "$APT_SOURCES_DIR/github-cli.list"
  make_tools_ok
  FX="$TEST_HOME/fx"; mkdir -p "$FX"
  echo "-- kickstart fixture" > "$FX/kickstart.lua"
  export SHIM_CURL_MAP="$FX/map"
  printf '%s\t%s\n' "$KICKSTART_RE" "$FX/kickstart.lua" > "$SHIM_CURL_MAP"
  rm -rf "$HOME/.config/nvim"   # make_tools_ok created it; these tests start from a fresh home
}
run_nvc() { SHIM_INSTALLED="${SHIM_INSTALLED:-$(all_pkgs) gh}" run_install_clean_path "$@"; }

test_nvim_config_seeded_on_fresh_home() {
  nvc_ready
  run_nvc
  assert_eq 0 "$RC" "rc"
  assert_eq "-- kickstart fixture" "$(cat "$HOME/.config/nvim/init.lua")" "init.lua is the fixture"
  assert_contains "$OUT" "changed: nvim_config" "changed"
  assert_contains "$(calls)" "raw.githubusercontent.com/nvim-lua/kickstart.nvim/master/init.lua" "kickstart url"
}

test_nvim_config_existing_dir_untouched() {
  nvc_ready
  mkdir -p "$HOME/.config/nvim"
  run_nvc
  assert_contains "$OUT" "unchanged: nvim_config" "unchanged"
  assert_eq "" "$(ls -A "$HOME/.config/nvim")" "dir still empty"
  assert_not_contains "$(calls)" "kickstart" "no download"
}

test_nvim_config_failed_download_leaves_nothing() {
  nvc_ready
  : > "$SHIM_CURL_MAP"
  run_nvc
  assert_eq 1 "$RC" "rc"
  assert_contains "$OUT" "failed: nvim_config" "failed"
  [ ! -e "$HOME/.config/nvim" ] || fail "nvim dir must not exist after a failed download"
  assert_eq "" "$(ls -A "$HOME/.config" 2>/dev/null)" "no temp file left in ~/.config"
}

test_nvim_config_honours_xdg_config_home() {
  nvc_ready
  export XDG_CONFIG_HOME="$HOME/cfg"
  run_nvc
  assert_eq "-- kickstart fixture" "$(cat "$HOME/cfg/nvim/init.lua")" "init.lua under XDG_CONFIG_HOME"
  [ ! -e "$HOME/.config/nvim" ] || fail "\$HOME/.config/nvim must stay absent"
  unset XDG_CONFIG_HOME
}

test_nvim_config_check_reports_missing() {
  nvc_ready
  run_nvc --check
  assert_contains "$OUT" "missing: nvim_config" "missing"
  [ ! -e "$HOME/.config/nvim" ] || fail "--check must write nothing"
}

test_apt_list_has_kickstart_prereqs() {
  local p
  for p in make gcc xclip; do
    grep -qx "$p" "$REPO_ROOT/packages/apt.txt" || fail "packages/apt.txt lacks $p"
  done
}

source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# Update check (--check-updates, --upgrade, --check outdated lines). GitHub releases are fixtures served
# by the curl shim through SHIM_CURL_MAP; installed tools are shims that print a version.

upd_ready() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  unset XDG_CACHE_HOME SHIM_FAIL SHIM_APT_UPGRADABLE
  : > "$APT_SOURCES_DIR/github-cli.list"
  make_tools_ok
  rm -f "$TEST_HOME/bin/lazygit" "$TEST_HOME/bin/lazydocker" "$TEST_HOME/bin/procs"
  export TMPDIR="$TEST_HOME/tmp"; mkdir -p "$TMPDIR"
  FX="$TEST_HOME/fx"; mkdir -p "$FX"
  export SHIM_CURL_MAP="$FX/map"; : > "$SHIM_CURL_MAP"
  CACHE="$HOME/.cache/dotfiles"
}

# run_upd <install.sh args>: no --only (the update modes refuse it); PATH is the shims plus a copy of
# /usr/bin without the tools under test.
run_upd() {
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"
  ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  if [ ! -L /bin ]; then ln -s /bin/* "$sb"/ 2>/dev/null || true; fi
  for n in $HIDDEN_CMDS; do rm -f "$sb/$n"; done
  set +e
  # shellcheck disable=SC2034 # OUT and RC are read by the tests that call this helper
  OUT="$(env PATH="$TEST_HOME/bin:$sb" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" "$@" 2>&1)"
  # shellcheck disable=SC2034 # read by the calling tests
  RC=$?
  set -e
}
calls() { cat "$TEST_HOME/calls.log"; }

# shim_bin <name> <stdout text>: an installed tool that prints <text> for any arguments.
shim_bin() {
  printf '#!/bin/sh\necho "%s"\n' "$2" > "$TEST_HOME/bin/$1"; chmod +x "$TEST_HOME/bin/$1"
}

# upd_release <tool> <repo> <tag> <asset name>: release JSON with one asset (the binary prints "<tool>-new").
upd_release() {
  local tool="$1" repo="$2" tag="$3" name="$4" dir="$FX/$1-d"
  mkdir -p "$dir"
  printf '#!/bin/sh\necho %s-new\n' "$tool" > "$dir/$tool"; chmod +x "$dir/$tool"
  case "$name" in
    *.zip) (cd "$dir" && zip -q "$FX/$name" "$tool") ;;
    *) tar -czf "$FX/$name" -C "$dir" "$tool" ;;
  esac
  printf '{"tag_name":"%s","assets":[{"name":"%s","browser_download_url":"https://github.com/%s/releases/download/%s/%s"}]}\n' \
    "$tag" "$name" "$repo" "$tag" "$name" > "$FX/$tool.json"
  printf '%s\t%s\n' "download/$tag/${name//./\\.}\$" "$FX/$name" >> "$SHIM_CURL_MAP"
  printf '%s\t%s\n' "api\\.github\\.com/repos/$repo/releases/latest\$" "$FX/$tool.json" >> "$SHIM_CURL_MAP"
}
upd_lazygit() { upd_release lazygit jesseduffield/lazygit "$1" "lazygit_${1#v}_linux_x86_64.tar.gz"; }
upd_lazydocker() { upd_release lazydocker jesseduffield/lazydocker "$1" "lazydocker_${1#v}_Linux_x86_64.tar.gz"; }
upd_procs() { upd_release procs dalance/procs "$1" "procs-$1-x86_64-linux.zip"; }

test_version_newer() {
  source "$REPO_ROOT/lib/updates.sh"
  version_newer 0.44.1 0.45.0 || fail "0.44.1 -> 0.45.0 is newer"
  ! version_newer 0.45.0 v0.45.0 || fail "same version after normalization"
  ! version_newer "uv 0.5.1 (abc 2024-01-01)" 0.5.1 || fail "uv --version text, same version"
  version_newer 1.2.3 bun-v1.2.5 || fail "bun tag is newer"
  ! version_newer 1.10.0 1.9.0 || fail "1.9.0 is older than 1.10.0 (numeric, not text, order)"
  ! version_newer "" 1.0.0 || fail "no installed version is not newer"
}

test_check_updates_lists_outdated_release_tool() {
  upd_ready
  shim_bin lazygit "commit=abc123, build date=2024-01-01, build source=binaryRelease, version=0.44.1, os=linux"
  upd_lazygit v0.45.0
  run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_contains "$(cat "$CACHE/updates")" "item tool_lazygit 0.44.1 → 0.45.0" "updates line"
  assert_contains "$OUT" "outdated: tool_lazygit (0.44.1 → 0.45.0)" "summary"
  case "$(cat "$CACHE/last-check")" in ''|*[!0-9]*) fail "last-check is not a number" ;; esac
}

test_check_updates_current_tool_not_listed() {
  upd_ready
  shim_bin lazygit "commit=abc123, version=0.45.0, os=linux"
  upd_lazygit v0.45.0
  run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_not_contains "$(cat "$CACHE/updates")" "tool_lazygit" "current tool listed"
}

test_check_updates_offline_writes_last_check() {
  upd_ready
  shim_bin lazygit "version=0.44.1"
  SHIM_FAIL=curl run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_not_contains "$(cat "$CACHE/updates")" "item" "no item when offline"
  [ -s "$CACHE/last-check" ] || fail "last-check not written"
  assert_contains "$OUT" "unknown: tool_lazygit" "offline is reported"
}

test_check_updates_missing_tool_skipped() {
  upd_ready
  upd_lazygit v0.45.0
  run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_not_contains "$OUT" "tool_lazygit" "output"
  assert_not_contains "$(cat "$CACHE/updates")" "tool_lazygit" "cache"
}

test_check_updates_apt_notice() {
  upd_ready
  SHIM_APT_UPGRADABLE=12 run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_contains "$(cat "$CACHE/updates")" "note 12 apt packages upgradable (sudo apt upgrade)" "apt note"
  assert_not_contains "$(calls)" "sudo" "no sudo from the check"
  assert_not_contains "$(calls)" "apt-get" "no apt-get from the check"
}

test_check_updates_neovim_pin_notice() {
  upd_ready
  printf '#!/bin/sh\necho "NVIM v0.12.7"\n' > "$TEST_HOME/bin/nvim"
  printf '{"tag_name":"v0.12.8","assets":[]}\n' > "$FX/nvim.json"
  printf '%s\t%s\n' 'api\.github\.com/repos/neovim/neovim/releases/latest$' "$FX/nvim.json" >> "$SHIM_CURL_MAP"
  run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_contains "$(cat "$CACHE/updates")" "note neovim 0.12.8 available, pinned 0.12.7" "neovim note"
  assert_not_contains "$(calls)" "nvim-script" "install-nvim.sh never runs"
}

test_upgrade_applies_only_outdated() {
  upd_ready
  shim_bin lazygit "version=0.44.1"
  shim_bin procs "procs 0.14.12"
  upd_lazygit v0.45.0
  upd_procs v0.14.12
  mkdir -p "$CACHE"; echo "item tool_lazygit 0.44.1 → 0.45.0" > "$CACHE/updates"
  run_upd --upgrade
  assert_eq 0 "$RC" "rc: $OUT"
  assert_contains "$(calls)" "download/v0.45.0/lazygit_0.45.0_linux_x86_64.tar.gz" "lazygit downloaded"
  assert_not_contains "$(calls)" "procs-v0.14.12-x86_64-linux.zip" "procs is current"
  assert_contains "$OUT" "upgraded: tool_lazygit" "log"
  [ ! -e "$CACHE/updates" ] || fail "updates not removed"
}

test_upgrade_failure_continues() {
  upd_ready
  shim_bin lazygit "version=0.44.1"
  shim_bin lazydocker "Version: 0.23.0"
  upd_lazygit v0.45.0
  upd_lazydocker v0.24.1
  grep -v 'download/v0.45.0/lazygit' "$SHIM_CURL_MAP" > "$FX/map2"; mv "$FX/map2" "$SHIM_CURL_MAP"
  run_upd --upgrade
  assert_eq 1 "$RC" "rc"
  assert_contains "$OUT" "failed: tool_lazygit" "lazygit failed"
  assert_contains "$OUT" "upgraded: tool_lazydocker" "lazydocker still upgraded"
}

test_check_shows_outdated_without_changing_exit() {
  upd_ready
  make_repos_ok
  rm -f "$TEST_HOME/bin/lazygit"
  shim_bin lazygit "version=0.44.1"
  upd_lazygit v0.45.0
  SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path --check
  assert_eq 0 "$RC" "rc: $OUT"
  assert_contains "$OUT" "outdated: tool_lazygit (0.44.1 → 0.45.0)" "outdated line"
  assert_contains "$OUT" "aligned" "still aligned"
  assert_not_contains "$OUT" "not aligned" "still aligned"
}

test_check_unknown_outdated_prints_nothing() {
  upd_ready
  make_repos_ok
  shim_bin lazygit "version=0.44.1"
  SHIM_INSTALLED="$(all_pkgs) gh" SHIM_FAIL=curl run_install_clean_path --check
  assert_not_contains "$OUT" "outdated:" "no outdated line"
  assert_not_contains "$OUT" "unknown" "no unknown line"
}

test_update_flags_exclusive() {
  upd_ready
  run_upd --upgrade --check;           assert_eq 2 "$RC" "--upgrade --check"
  run_upd --check-updates --only env;  assert_eq 2 "$RC" "--check-updates --only"
  run_upd --upgrade --dry-run;         assert_eq 2 "$RC" "--upgrade --dry-run"
  run_upd --upgrade --check-updates;   assert_eq 2 "$RC" "both modes"
  run_upd --upgrade --enable-dev "$TEST_HOME"; assert_eq 2 "$RC" "--enable-dev"
}

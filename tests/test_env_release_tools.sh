source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# GitHub-release tools (lazygit, lazydocker, procs). Release JSON, archives and checksums are fixtures
# served by the curl shim through SHIM_CURL_MAP (file of "URL-regex<TAB>fixture-path" lines).

env_ready() {
  setup_home; setup_env_shims; write_os_release "$@"
  : > "$APT_SOURCES_DIR/github-cli.list"
  make_tools_ok
  rm -f "$TEST_HOME/bin/lazygit" "$TEST_HOME/bin/lazydocker" "$TEST_HOME/bin/procs"
  export TMPDIR="$TEST_HOME/tmp"; mkdir -p "$TMPDIR"
  FX="$TEST_HOME/fx"; mkdir -p "$FX"
  export SHIM_CURL_MAP="$FX/map"; : > "$SHIM_CURL_MAP"
}
run_rel() { SHIM_INSTALLED="${SHIM_INSTALLED:-$(all_pkgs) gh}" run_install_clean_path "$@"; }
calls() { cat "$TEST_HOME/calls.log"; }

# fx_release <tool> <repo> <tag> <asset-name-template with ARCH> <checksums yes|no> <asset-arch-names...>
# Creates one archive per arch (the binary prints "<tool>-<archname>"), the release JSON and map lines.
fx_release() {
  local tool="$1" repo="$2" tag="$3" tmpl="$4" sums="$5" a name dir url
  shift 5
  local assets=() sumfile="$FX/$tool.sums"
  : > "$sumfile"
  for a in "$@"; do
    name="${tmpl//ARCH/$a}"; dir="$FX/$tool-$a"; mkdir -p "$dir"
    printf '#!/bin/sh\necho %s-%s\n' "$tool" "$a" > "$dir/$tool"; chmod +x "$dir/$tool"
    case "$name" in
      *.zip) (cd "$dir" && zip -q "$FX/$name" "$tool") ;;
      *) tar -czf "$FX/$name" -C "$dir" "$tool" ;;
    esac
    ( cd "$FX" && sha256sum "$name" >> "$sumfile" )
    url="https://github.com/$repo/releases/download/$tag/$name"
    assets+=("{\"name\":\"$name\",\"browser_download_url\":\"$url\"}")
    printf '%s\t%s\n' "download/$tag/${name//./\\.}\$" "$FX/$name" >> "$SHIM_CURL_MAP"
  done
  if [ "$sums" = yes ]; then
    assets+=("{\"name\":\"checksums.txt\",\"browser_download_url\":\"https://github.com/$repo/releases/download/$tag/checksums.txt\"}")
    printf '%s\t%s\n' "$repo/releases/download/$tag/checksums\\.txt\$" "$sumfile" >> "$SHIM_CURL_MAP"
  fi
  local IFS=,
  printf '{"tag_name":"%s","assets":[%s]}\n' "$tag" "${assets[*]}" > "$FX/$tool.json"
  printf '%s\t%s\n' "api\\.github\\.com/repos/$repo/releases/latest\$" "$FX/$tool.json" >> "$SHIM_CURL_MAP"
}

# fx_all <arch-names: lazygit lazydocker procs> -> all three releases with those arch names
# shellcheck disable=SC2086 # each argument is a space-separated list of arch names: splitting is intended
fx_all() {
  fx_release lazygit jesseduffield/lazygit v9.9.9 'lazygit_9.9.9_linux_ARCH.tar.gz' yes $1
  fx_release lazydocker jesseduffield/lazydocker v9.9.9 'lazydocker_9.9.9_Linux_ARCH.tar.gz' yes $2
  fx_release procs dalance/procs v9.9.9 'procs-v9.9.9-ARCH-linux.zip' no $3
}

test_release_picks_arch_asset() {
  env_ready ubuntu debian noble
  fx_all "x86_64 arm64" "x86_64 arm64" "x86_64 aarch64"
  run_rel
  assert_eq 0 "$RC" "rc x86_64"
  assert_contains "$(calls)" "releases/download/v9.9.9/lazygit_9.9.9_linux_x86_64.tar.gz" "lazygit x86_64"
  assert_contains "$(calls)" "releases/download/v9.9.9/lazydocker_9.9.9_Linux_x86_64.tar.gz" "lazydocker x86_64"
  assert_contains "$(calls)" "releases/download/v9.9.9/procs-v9.9.9-x86_64-linux.zip" "procs x86_64"
  assert_not_contains "$(calls)" "arm64.tar.gz" "no arm64 download"
  assert_not_contains "$(calls)" "aarch64-linux" "no aarch64 download"
  assert_eq "lazygit-x86_64" "$("$HOME/.local/bin/lazygit")" "lazygit content"
  assert_eq "procs-x86_64" "$("$HOME/.local/bin/procs")" "procs content"
  assert_file_mode "$HOME/.local/bin/lazydocker" 755
  assert_contains "$OUT" "changed: tool_lazygit" "lazygit changed"
  assert_contains "$OUT" "changed: tool_lazydocker" "lazydocker changed"
  assert_contains "$OUT" "changed: tool_procs" "procs changed"

  env_ready ubuntu debian noble
  fx_all "x86_64 arm64" "x86_64 arm64" "x86_64 aarch64"
  SHIM_UNAME=aarch64 run_rel
  assert_eq 0 "$RC" "rc aarch64"
  assert_contains "$(calls)" "lazygit_9.9.9_linux_arm64.tar.gz" "lazygit arm64"
  assert_contains "$(calls)" "lazydocker_9.9.9_Linux_arm64.tar.gz" "lazydocker arm64"
  assert_contains "$(calls)" "procs-v9.9.9-aarch64-linux.zip" "procs aarch64"
  assert_not_contains "$(calls)" "x86_64.tar.gz" "no x86_64 download"
  assert_eq "lazygit-arm64" "$("$HOME/.local/bin/lazygit")" "lazygit arm64 content"
  assert_eq "procs-aarch64" "$("$HOME/.local/bin/procs")" "procs aarch64 content"
}

test_release_no_arch_asset_fails_loud_continues() {
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64 arm64" "x86_64"
  SHIM_UNAME=aarch64 run_rel
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "failed: tool_lazygit (no aarch64 asset)" "lazygit loud"
  assert_contains "$OUT" "failed: tool_procs (no aarch64 asset)" "procs loud"
  assert_contains "$OUT" "changed: tool_lazydocker" "next tool still runs"
  [ ! -e "$HOME/.local/bin/lazygit" ] || fail "lazygit must not exist"
  [ -e "$HOME/.local/bin/lazydocker" ] || fail "lazydocker must exist"
}

test_release_tool_skip_when_present() {
  env_ready ubuntu debian noble
  local t
  for t in lazygit lazydocker procs; do printf '#!/bin/sh\n' > "$TEST_HOME/bin/$t"; chmod +x "$TEST_HOME/bin/$t"; done
  fx_all "x86_64" "x86_64" "x86_64"
  run_rel
  assert_eq 0 "$RC" "rc"
  for t in lazygit lazydocker procs; do assert_contains "$OUT" "unchanged: tool_$t" "unchanged $t"; done
  assert_not_contains "$(calls)" "github.com" "no GitHub call"
}

test_release_checksum_mismatch_fails_loud() {
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64" "x86_64"
  sed -i 's/^[0-9a-f]\{64\}/0000000000000000000000000000000000000000000000000000000000000000/' "$FX/lazygit.sums"
  run_rel
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "failed: tool_lazygit (checksum mismatch)" "mismatch loud"
  [ ! -e "$HOME/.local/bin/lazygit" ] || fail "lazygit must not be installed"
  assert_contains "$OUT" "changed: tool_lazydocker" "next tool still runs"
}

test_release_download_failure_propagates() {
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64" "x86_64"
  grep -v 'procs-v9' "$SHIM_CURL_MAP" > "$FX/map2"; mv "$FX/map2" "$SHIM_CURL_MAP"
  printf '%s\t%s\n' 'api\.github\.com/repos/dalance/procs/releases/latest$' "$FX/procs.json" >> "$SHIM_CURL_MAP"
  run_rel
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "failed: tool_procs" "procs failed"
  [ ! -e "$HOME/.local/bin/procs" ] || fail "procs must not be installed"
  assert_contains "$OUT" "changed: tool_lazygit" "other tools unaffected"
}

test_release_api_failure_fails() {
  env_ready ubuntu debian noble
  : > "$SHIM_CURL_MAP"
  run_rel
  assert_eq 1 "$RC" "exit code"
  assert_contains "$OUT" "failed: tool_lazygit" "lazygit failed"
  assert_contains "$OUT" "failed: tool_procs" "procs failed"
}

test_release_cleans_temp_dirs() {
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64" "x86_64"
  sed -i 's/^[0-9a-f]\{64\}/0000000000000000000000000000000000000000000000000000000000000000/' "$FX/lazydocker.sums"
  run_rel
  assert_eq "" "$(ls -A "$TMPDIR")" "no temp leftovers (success and failure)"
}

test_release_uses_github_token() {
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64" "x86_64"
  GITHUB_TOKEN=tok123 SHIM_EXPECT_AUTH="Authorization: Bearer tok123" run_rel
  assert_contains "$(calls)" "curl-auth-header: Authorization expected" "the API call carried the exact auth header"
  # the token must never be on curl's argv (visible in ps) nor in the recorded calls
  assert_not_contains "$(calls)" "tok123" "token not in argv"
  assert_not_contains "$(calls)" "Bearer" "no header text on argv"
  # without a token: no auth header at all
  : > "$TEST_HOME/calls.log"
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64" "x86_64"
  run_rel
  assert_not_contains "$(calls)" "curl-auth-header" "no header without a token"
}

test_release_check_mode_reports_missing() {
  env_ready ubuntu debian noble
  fx_all "x86_64" "x86_64" "x86_64"
  run_rel --check
  assert_eq 1 "$RC" "check not aligned"
  assert_contains "$OUT" "missing: tool_lazygit" "missing lazygit"
  assert_not_contains "$(calls)" "github.com" "check does no network"
}

test_host_github_token_never_reaches_calls_log() {
  export GITHUB_TOKEN=sentinel-not-a-secret
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  make_repos_ok
  rm -rf "$HOME/.nvm"
  SHIM_CURL_API_BODY='{"tag_name":"v9.9.9"}' SHIM_INSTALLED="$(all_pkgs) gh" run_install_clean_path
  assert_contains "$(calls)" "api.github.com/repos/nvm-sh/nvm" "nvm API was called"
  assert_not_contains "$(calls)" "sentinel-not-a-secret" "token leaked into calls.log"
}

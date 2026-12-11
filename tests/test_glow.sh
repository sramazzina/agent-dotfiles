source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# glow (Markdown reader): GitHub release installed into ~/.local/bin; a snap or system (apt, other)
# glow is report-only drift.
# Release JSON, archives and checksums are fixtures served by the curl shim through SHIM_CURL_MAP.

glow_ready() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  : > "$APT_SOURCES_DIR/github-cli.list"
  make_tools_ok
  rm -f "$HOME/.local/bin/glow"
  export TMPDIR="$TEST_HOME/tmp"; mkdir -p "$TMPDIR"
  FX="$TEST_HOME/fx"; mkdir -p "$FX"
  export SHIM_CURL_MAP="$FX/map"; : > "$SHIM_CURL_MAP"
}
run_glow() { SHIM_INSTALLED="${SHIM_INSTALLED:-$(all_pkgs) gh}" run_install_clean_path; }

# fx_glow <tag> <version> <arch-name...>: release with glow_<ver>_Linux_<arch>.tar.gz (binary inside a
# versioned folder, as upstream packs it) plus checksums.txt.
fx_glow() {
  local tag="$1" ver="$2" a name dir assets=() sums="$FX/glow.sums"
  shift 2
  : > "$sums"
  for a in "$@"; do
    name="glow_${ver}_Linux_$a.tar.gz"; dir="$FX/glow-$a/glow_${ver}_Linux_$a"; mkdir -p "$dir"
    printf '#!/bin/sh\necho glow-%s\n' "$a" > "$dir/glow"; chmod +x "$dir/glow"
    tar -czf "$FX/$name" -C "$FX/glow-$a" "glow_${ver}_Linux_$a"
    ( cd "$FX" && sha256sum "$name" >> "$sums" )
    assets+=("{\"name\":\"$name\",\"browser_download_url\":\"https://github.com/charmbracelet/glow/releases/download/$tag/$name\"}")
    printf '%s\t%s\n' "download/$tag/${name//./\\.}\$" "$FX/$name" >> "$SHIM_CURL_MAP"
  done
  assets+=("{\"name\":\"checksums.txt\",\"browser_download_url\":\"https://github.com/charmbracelet/glow/releases/download/$tag/checksums.txt\"}")
  printf '%s\t%s\n' "glow/releases/download/$tag/checksums\\.txt\$" "$sums" >> "$SHIM_CURL_MAP"
  local IFS=,
  printf '{"tag_name":"%s","assets":[%s]}\n' "$tag" "${assets[*]}" > "$FX/glow.json"
  printf '%s\t%s\n' 'api\.github\.com/repos/charmbracelet/glow/releases/latest$' "$FX/glow.json" >> "$SHIM_CURL_MAP"
}

test_glow_installs_arch_asset() {
  glow_ready
  fx_glow v9.9.9 9.9.9 x86_64 arm64
  SHIM_UNAME=aarch64 run_glow
  assert_eq 0 "$RC" "rc"
  assert_contains "$(calls)" "releases/download/v9.9.9/glow_9.9.9_Linux_arm64.tar.gz" "arm64 asset"
  assert_contains "$(calls)" "releases/download/v9.9.9/checksums.txt" "checksums fetched"
  assert_not_contains "$(calls)" "Linux_x86_64.tar.gz" "no x86_64 download"
  assert_eq "glow-arm64" "$("$HOME/.local/bin/glow")" "installed binary"
  assert_contains "$OUT" "changed: tool_glow" "changed"
}

test_glow_snap_is_report_only_drift() {
  glow_ready
  fx_glow v9.9.9 9.9.9 x86_64 arm64
  export GLOW_SNAP_DIR="$TEST_HOME/snap/bin"; mkdir -p "$GLOW_SNAP_DIR"
  printf '#!/bin/sh\necho glow-snap\n' > "$GLOW_SNAP_DIR/glow"; chmod +x "$GLOW_SNAP_DIR/glow"
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"; ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  for n in $HIDDEN_CMDS glow; do rm -f "$sb/$n"; done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$GLOW_SNAP_DIR:$sb" SHIM_INSTALLED="$(all_pkgs) gh" CONTEXT7_API_KEY=dummy \
    "$REPO_ROOT/install.sh" --only env 2>&1)"
  local rc=$?
  local chk; chk="$(env PATH="$TEST_HOME/bin:$GLOW_SNAP_DIR:$sb" SHIM_INSTALLED="$(all_pkgs) gh" CONTEXT7_API_KEY=dummy \
    "$REPO_ROOT/install.sh" --only env --check 2>&1)"
  set -e
  assert_eq 0 "$rc" "rc"
  assert_contains "$OUT" "unchanged: tool_glow (drift: snap install" "real run reports drift"
  assert_contains "$chk" "drift: tool_glow" "check reports drift"
  assert_not_contains "$(calls)" "glow_9.9.9" "no glow asset downloaded"
  assert_not_contains "$(calls)" "snap" "snap never called"
  [ ! -e "$HOME/.local/bin/glow" ] || fail "glow must not be installed next to a snap install"
}

# glow_clean_run <extra-path-dir> <args...>: env run with a clean PATH (no host glow) plus one extra dir.
# Sets OUT and RC.
glow_clean_run() {
  local extra="$1" sb="$TEST_HOME/cleanbin" n
  shift
  mkdir -p "$sb"; ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  for n in $HIDDEN_CMDS glow; do rm -f "$sb/$n"; done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$extra:$sb" SHIM_INSTALLED="$(all_pkgs) gh" CONTEXT7_API_KEY=dummy \
    "$REPO_ROOT/install.sh" --only env "$@" 2>&1)"
  RC=$?
  set -e
}

test_glow_apt_install_is_report_only_drift() {
  glow_ready
  fx_glow v9.9.9 9.9.9 x86_64 arm64
  local sysbin="$TEST_HOME/usrbin"; mkdir -p "$sysbin"
  printf '#!/bin/sh\necho "glow version unknown (built from source)"\n' > "$sysbin/glow"; chmod +x "$sysbin/glow"
  glow_clean_run "$sysbin"
  assert_eq 0 "$RC" "rc"
  assert_contains "$OUT" "unchanged: tool_glow (drift: system install ($sysbin/glow))" "real run reports drift"
  assert_not_contains "$(calls)" "glow_9.9.9" "no glow asset downloaded"
  [ ! -e "$HOME/.local/bin/glow" ] || fail "release must not be installed over a system glow"
  [ -x "$sysbin/glow" ] || fail "system glow must not be removed"
  glow_clean_run "$sysbin" --check
  assert_contains "$OUT" "drift: tool_glow" "check reports drift"
}

test_glow_release_wins_over_system_glow() {
  glow_ready
  fx_glow v9.9.9 9.9.9 x86_64 arm64
  local sysbin="$TEST_HOME/usrbin"; mkdir -p "$sysbin" "$HOME/.local/bin"
  printf '#!/bin/sh\necho sys\n' > "$sysbin/glow"; chmod +x "$sysbin/glow"
  printf '#!/bin/sh\necho rel\n' > "$HOME/.local/bin/glow"; chmod +x "$HOME/.local/bin/glow"
  glow_clean_run "$sysbin" --check
  assert_contains "$OUT" "ok: tool_glow" "release glow is ok"
  assert_not_contains "$OUT" "drift: tool_glow" "release plus system glow is ok, not drift"
  assert_not_contains "$OUT" "missing: tool_glow" "release plus system glow is ok, not missing"
  assert_not_contains "$(calls)" "glow_9.9.9" "nothing downloaded"
}

test_glow_outdated_listed() {
  upd_ready
  rm -f "$HOME/.local/bin/glow"
  printf '#!/bin/sh\necho "glow version 3.0.0 (commit abc123)"\n' > "$HOME/.local/bin/glow"; chmod +x "$HOME/.local/bin/glow"
  upd_release glow charmbracelet/glow v3.1.0 glow_3.1.0_Linux_x86_64.tar.gz
  run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_contains "$(cat "$CACHE/updates")" "item tool_glow 3.0.0 → 3.1.0" "updates line"
}

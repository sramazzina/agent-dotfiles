source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# tree-sitter-cli: installed with `npm install -g` by the nvm default Node (never sudo). nvm, the default
# Node bin dir and npm are stubs: npm records its argv in calls.log and creates the tree-sitter binary.

ts_ready() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  : > "$APT_SOURCES_DIR/github-cli.list"
  make_tools_ok
  TS_BIN="$HOME/.nvm/node/bin"
  rm -f "$TS_BIN/tree-sitter"
  cat > "$TS_BIN/npm" <<NPM
#!/bin/sh
echo "npm \$*" >> "$TEST_HOME/calls.log"
if [ "\$1 \$2 \$3" = "install -g tree-sitter-cli" ]; then
  printf '#!/bin/sh\necho "tree-sitter 0.25.3 (abc123)"\n' > "$TS_BIN/tree-sitter"; chmod +x "$TS_BIN/tree-sitter"
fi
NPM
  chmod +x "$TS_BIN/npm"
  # a bare npm on PATH must never be used: it records itself so tests can detect a fallback
  mkdir -p "$TEST_HOME/bin"
  printf '#!/bin/sh\necho "system-npm $*" >> "%s/calls.log"\n' "$TEST_HOME" > "$TEST_HOME/bin/npm"
  chmod +x "$TEST_HOME/bin/npm"
}
run_ts() { SHIM_INSTALLED="${SHIM_INSTALLED:-$(all_pkgs) gh}" run_install_clean_path "$@"; }

test_tree_sitter_installed_with_nvm_npm() {
  ts_ready
  run_ts
  assert_eq 0 "$RC" "rc"
  assert_contains "$(calls)" "npm install -g tree-sitter-cli" "npm global install"
  assert_not_contains "$(calls)" "sudo npm" "never sudo"
  assert_not_contains "$(calls)" "system-npm" "never the PATH npm"
  assert_contains "$OUT" "changed: tool_tree_sitter" "changed"
  [ -x "$TS_BIN/tree-sitter" ] || fail "tree-sitter must land in the default Node bin"
}

test_tree_sitter_present_unchanged() {
  ts_ready
  printf '#!/bin/sh\necho "tree-sitter 0.25.3 (abc123)"\n' > "$TS_BIN/tree-sitter"; chmod +x "$TS_BIN/tree-sitter"
  run_ts
  assert_eq 0 "$RC" "rc"
  assert_contains "$OUT" "unchanged: tool_tree_sitter" "unchanged"
  assert_not_contains "$(calls)" "npm " "no npm call"
}

test_tree_sitter_without_nvm_fails_loud() {
  ts_ready
  rm -rf "$HOME/.nvm"
  # nvm itself would be installed by its own step: make that step fail so the item is judged without nvm
  SHIM_FAIL=curl run_ts
  assert_contains "$OUT" "failed: tool_tree_sitter" "fails loud"
  assert_not_contains "$(calls)" "npm " "no npm call"
  assert_not_contains "$(calls)" "system-npm" "never the PATH npm"
  assert_not_contains "$(calls)" "sudo npm" "never sudo"
  run_ts --check
  assert_contains "$OUT" "missing: tool_tree_sitter" "check reports missing"
}

test_tree_sitter_outdated_listed() {
  upd_ready
  tree_sitter_world() {
    mkdir -p "$HOME/.nvm/node/bin"
    cat > "$HOME/.nvm/nvm.sh" <<'NVM'
nvm() { if [ "$1 $2" = "which default" ]; then echo "$HOME/.nvm/node/bin/node"; else return 1; fi; }
NVM
    printf '#!/bin/sh\necho "tree-sitter %s (2a835ee0)"\n' "$1" > "$HOME/.nvm/node/bin/tree-sitter"
    chmod +x "$HOME/.nvm/node/bin/tree-sitter"
    printf '{"name":"tree-sitter-cli","version":"%s"}\n' "$2" > "$FX/ts.json"
    printf '%s\t%s\n' 'registry\.npmjs\.org/tree-sitter-cli/latest' "$FX/ts.json" > "$SHIM_CURL_MAP"
  }
  tree_sitter_world 0.25.3 0.25.4
  run_upd --check-updates
  assert_eq 0 "$RC" "rc"
  assert_contains "$(cat "$CACHE/updates")" "item tool_tree_sitter 0.25.3 → 0.25.4" "updates line"
  tree_sitter_world 0.25.4 0.25.4
  run_upd --check-updates
  assert_not_contains "$(cat "$CACHE/updates")" "tool_tree_sitter" "equal versions: no item, no unknown"
}

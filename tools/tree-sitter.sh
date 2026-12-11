# Tool: tree-sitter CLI (needed by nvim-treesitter). Sourced by lib/env.sh. Never runs under sudo.
# Installer: `npm install -g tree-sitter-cli` with the nvm default Node, so the binary lands in that Node's
# global bin dir and survives Node LTS upgrades (`--reinstall-packages-from=current` in tool_node_lts_upgrade).
# The default Node is resolved offline with `nvm which default`, as env_path_nvm does.
# Version format: `tree-sitter --version` prints "tree-sitter <semver> (<commit sha>)" (crates/cli/build.rs
# of tree-sitter/tree-sitter sets TREE_SITTER_VERSION to "<CARGO_PKG_VERSION> (<sha>)"; read on 2026-12-11
# through the GitHub API). tree-sitter is not installed on the machine where this was written, so the output
# was not run locally.
# Latest: https://registry.npmjs.org/tree-sitter-cli/latest, field "version" (0.27.2 on 2026-12-11).

# Prints the default Node's bin dir; returns 1 without nvm or without a default Node.
tool_tree_sitter_bindir() {
  local node
  [ -r "$HOME/.nvm/nvm.sh" ] || return 1
  node="$(NVM_DIR="$HOME/.nvm" bash -c '. "$NVM_DIR/nvm.sh" >/dev/null 2>&1; nvm which default' 2>/dev/null | tail -n 1)" || return 1
  [ -n "$node" ] || return 1
  dirname "$node"
}

tool_tree_sitter_status() {
  local dir
  dir="$(tool_tree_sitter_bindir)" || { echo missing; return 0; }
  if [ -x "$dir/tree-sitter" ]; then echo ok; else echo missing; fi
}

tool_tree_sitter_apply() {
  local dir
  dir="$(tool_tree_sitter_bindir)" || { log "tree-sitter: nvm or its default Node is missing"; return 1; }
  [ -x "$dir/npm" ] || { log "tree-sitter: no npm in $dir"; return 1; }
  # the Node bin dir goes first so npm's `#!/usr/bin/env node` finds the same Node
  PATH="$dir:$PATH" "$dir/npm" install -g tree-sitter-cli
}

# Silent (nothing to compare) when tree-sitter is not installed under the default Node.
tool_tree_sitter_outdated() {
  local dir out re='tree-sitter ([0-9][^ ]*)'
  dir="$(tool_tree_sitter_bindir)" || return 0
  [ -x "$dir/tree-sitter" ] || return 0
  out="$("$dir/tree-sitter" --version 2>/dev/null)" || return 1
  [[ "$out" =~ $re ]] || return 1
  json_version_outdated "https://registry.npmjs.org/tree-sitter-cli/latest" "${BASH_REMATCH[1]}"
}

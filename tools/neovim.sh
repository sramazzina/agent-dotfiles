# Tool: neovim. Sourced by lib/env.sh.
# Runs tools/install-nvim.sh --remove-apt on every real run (it exits early when the latest version is
# installed). The script calls sudo itself, so it is not routed through env_sudo.
# tool_neovim_always marks the item as "apply even when status is ok" (see env_step).
# NVIM_SCRIPT overrides the script path (tests).

tool_neovim_status() {
  if command -v nvim >/dev/null 2>&1; then echo ok; else echo missing; fi
}

tool_neovim_always() { :; }

tool_neovim_apply() {
  "${NVIM_SCRIPT:-$REPO_ROOT/tools/install-nvim.sh}" --remove-apt
}

# Tool: neovim. Sourced by lib/env.sh.
# Neovim is pinned to NVIM_VERSION below. To bump it, change that one line.
# Status compares `nvim --version` (first line "NVIM v0.12.7") with the pin; no network.
# Apply runs tools/install-nvim.sh with the exact pinned version and --remove-apt. The script calls sudo
# itself, so it is not routed through env_sudo.
# NVIM_SCRIPT overrides the script path (tests).

NVIM_VERSION=0.12.7

tool_neovim_status() {
  command -v nvim >/dev/null 2>&1 || { echo missing; return 0; }
  local first installed
  first="$(nvim --version 2>/dev/null | head -n 1)"
  installed="${first#NVIM v}"
  installed="${installed%% *}"
  if [ "$installed" = "$NVIM_VERSION" ]; then
    echo ok
  else
    echo "drift installed ${installed:-unknown}, pinned $NVIM_VERSION"
  fi
}

tool_neovim_apply() {
  "${NVIM_SCRIPT:-$REPO_ROOT/tools/install-nvim.sh}" -v "$NVIM_VERSION" --remove-apt
}

# Notice only: neovim stays pinned. Prints a line when upstream has a newer release than the pin.
tool_neovim_notice() {
  local latest
  latest="$(gh_latest_tag neovim/neovim)" || return 0
  version_newer "$NVIM_VERSION" "$latest" || return 0
  printf 'neovim %s available, pinned %s\n' "$(version_normalize "$latest")" "$NVIM_VERSION"
}

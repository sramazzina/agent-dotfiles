# Tool: uv. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh

tool_uv_status() {
  if [ -e "$HOME/.local/bin/uv" ]; then echo ok; else echo missing; fi
}

tool_uv_apply() {
  ( set -o pipefail; curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh )
}

# Update check. Installed: `uv --version` -> "uv 0.10.5" (checked 2026-12-11). Latest: GitHub release tag of
# astral-sh/uv ("0.13.14"; the installer script itself pins that same version). Upgrade = the installer
# again (_apply), which already runs with UV_NO_MODIFY_PATH=1.
tool_uv_outdated() {
  local out
  out="$(uv --version 2>/dev/null)" || return 1
  gh_release_outdated astral-sh/uv "$out"
}

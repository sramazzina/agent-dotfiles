# Tool: uv. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh

tool_uv_status() {
  if [ -e "$HOME/.local/bin/uv" ]; then echo ok; else echo missing; fi
}

tool_uv_apply() {
  ( set -o pipefail; curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh )
}

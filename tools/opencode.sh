# Tool: opencode. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path

tool_opencode_status() {
  if [ -e "$HOME/.opencode/bin/opencode" ]; then echo ok; else echo missing; fi
}

tool_opencode_apply() {
  ( set -o pipefail; curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path )
}

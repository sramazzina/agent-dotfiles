# Tool: Claude Code. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://claude.ai/install.sh | bash

tool_claude_status() {
  if [ -e "$HOME/.local/bin/claude" ]; then echo ok; else echo missing; fi
}

tool_claude_apply() {
  ( set -o pipefail; curl -fsSL https://claude.ai/install.sh | bash )
}

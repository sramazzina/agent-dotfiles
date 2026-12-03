# Tool: herdr core (creates hc). Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://releases.herdr.dev/core/install.sh | sh

tool_herdr_core_status() {
  if [ -e "$HOME/.local/bin/herdr-core" ]; then echo ok; else echo missing; fi
}

tool_herdr_core_apply() {
  ( set -o pipefail; curl -fsSL https://releases.herdr.dev/core/install.sh | sh )
}

# Tool: herdr. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://herdr.dev/install.sh | sh

tool_herdr_status() {
  if [ -e "$HOME/.local/bin/herdr" ]; then echo ok; else echo missing; fi
}

tool_herdr_apply() {
  ( set -o pipefail; curl -fsSL https://herdr.dev/install.sh | sh )
}

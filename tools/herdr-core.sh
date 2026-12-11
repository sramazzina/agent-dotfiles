# Tool: herdr core (creates hc). Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://releases.herdr.dev/core/install.sh | sh

tool_herdr_core_status() {
  if [ -e "$HOME/.local/bin/herdr-core" ]; then echo ok; else echo missing; fi
}

tool_herdr_core_apply() {
  ( set -o pipefail; curl -fsSL https://releases.herdr.dev/core/install.sh | sh )
}

# Update check. Installed: `herdr-core --version` -> "hc 0.1.23" (checked 2026-12-11). Latest: the manifest
# the installer itself reads, https://releases.herdr.dev/core/latest.json -> {"version": "0.1.23", ...}
# (checked 2026-12-11). Upgrade = _apply.
tool_herdr_core_outdated() {
  local out
  out="$(herdr-core --version 2>/dev/null)" || return 1
  json_version_outdated https://releases.herdr.dev/core/latest.json "$out"
}

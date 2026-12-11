# Tool: herdr. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://herdr.dev/install.sh | sh

tool_herdr_status() {
  if [ -e "$HOME/.local/bin/herdr" ]; then echo ok; else echo missing; fi
}

tool_herdr_apply() {
  ( set -o pipefail; curl -fsSL https://herdr.dev/install.sh | sh )
}

# Update check. Installed: `herdr --version` -> "herdr 0.9.5" (checked 2026-12-11). Latest: the manifest the
# installer itself reads, https://herdr.dev/latest.json -> {"version": "0.9.5", ...} (checked 2026-12-11).
# Upgrade = _apply.
tool_herdr_outdated() {
  local out
  out="$(herdr --version 2>/dev/null)" || return 1
  json_version_outdated https://herdr.dev/latest.json "$out"
}

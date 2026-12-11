# Tool: opencode. Sourced by lib/env.sh. Never runs under sudo.
# Installer: curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path

tool_opencode_status() {
  if [ -e "$HOME/.opencode/bin/opencode" ]; then echo ok; else echo missing; fi
}

tool_opencode_apply() {
  ( set -o pipefail; curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path )
}

# Update check. Installed: `opencode --version` -> "opencode v2.3.2" (checked 2026-12-11). Latest: the
# endpoint the installer itself reads, https://opencode.ai/update/api/latest/cli/npm ->
# {"channel":"latest","name":"cli","version":"2.5.1",...} (checked 2026-12-11). Upgrade = _apply.
tool_opencode_outdated() {
  local out
  out="$(opencode --version 2>/dev/null)" || return 1
  json_version_outdated https://opencode.ai/update/api/latest/cli/npm "$out"
}

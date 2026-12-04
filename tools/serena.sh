# Tool: serena (serena-agent). Sourced by lib/env.sh. Never runs under sudo.
# Installer: uv tool install --python 3.13 --prerelease allow serena-agent
# The agents component needs the serena and serena-hooks commands; no other env item installs them.
# Must come after uv in ENV_TOOLS.

tool_serena_status() {
  if [ -x "$HOME/.local/bin/serena" ] && [ -x "$HOME/.local/bin/serena-hooks" ]; then echo ok; else echo missing; fi
}

tool_serena_apply() {
  local uv="$HOME/.local/bin/uv"
  [ -x "$uv" ] || uv="$(command -v uv)" || { log "failed: tool_serena (uv not found)"; return 1; }
  "$uv" tool install --python 3.13 --prerelease allow serena-agent
}

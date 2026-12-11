# Tool: serena (serena-agent). Sourced by lib/env.sh. Never runs under sudo.
# Installer: uv tool install --python 3.13 --prerelease allow serena-agent
# The agents component needs the serena and serena-hooks commands; no other env item installs them.
# Must come after uv in ENV_TOOLS.

tool_serena_status() {
  if [ -x "$HOME/.local/bin/serena" ] && [ -x "$HOME/.local/bin/serena-hooks" ]; then echo ok; else echo missing; fi
}

# Prints the uv to use: the one in ~/.local/bin, else the first on PATH. Returns 1 when there is none.
tool_serena_uv() {
  local uv="$HOME/.local/bin/uv"
  [ -x "$uv" ] || uv="$(command -v uv)" || return 1
  printf '%s\n' "$uv"
}

tool_serena_apply() {
  local uv
  uv="$(tool_serena_uv)" || { log "failed: tool_serena (uv not found)"; return 1; }
  "$uv" tool install --python 3.13 --prerelease allow serena-agent
}

# Update check. Installed: `uv tool list` -> line "serena-agent v2.0.0" (checked 2026-12-11). Latest: PyPI JSON
# https://pypi.org/pypi/serena-agent/json (checked 2026-12-11). info.version is only the newest FINAL release,
# but the installer uses --prerelease allow, so "latest" is the non-yanked release whose files were uploaded
# last (max upload_time_iso_8601; prereleases included). That avoids PEP 440 ordering in Bash: the tool is
# outdated when that version string differs from the installed one (suffixes kept: 2.2.0rc1 -> 2.2.0rc2 and
# 2.2.0rc1 -> 2.2.0 are both updates). Upgrade = `uv tool upgrade --prerelease allow serena-agent`
# (flag verified with `uv tool upgrade --help` on uv 0.10.5; it keeps the Python chosen at install).
tool_serena_outdated() {
  local uv out installed json latest
  uv="$(tool_serena_uv)" || return 1
  out="$("$uv" tool list 2>/dev/null)" || return 1
  installed="$(printf '%s\n' "$out" | awk '$1 == "serena-agent" { print $2; exit }')"
  installed="${installed#v}"
  [ -n "$installed" ] || return 1
  json="$(curl -fsSL --max-time 30 https://pypi.org/pypi/serena-agent/json)" || return 1
  latest="$(printf '%s' "$json" | jq -r '[.releases | to_entries[]
    | {k: .key, t: ([.value[]? | select((.yanked // false) | not) | .upload_time_iso_8601] | max)}
    | select(.t != null)] | max_by(.t) | .k // empty')" || return 1
  [ -n "$latest" ] || return 1
  [ "$latest" = "$installed" ] || printf '%s → %s\n' "$installed" "$latest"
}

tool_serena_upgrade() {
  local uv
  uv="$(tool_serena_uv)" || { log "failed: tool_serena (uv not found)"; return 1; }
  "$uv" tool upgrade --prerelease allow serena-agent
}

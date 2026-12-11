# Tool: procs. Sourced by lib/env.sh. Installed as the user into ~/.local/bin (no sudo).
# Source: GitHub release assets of dalance/procs (checked against v0.14.12).
#   x86_64: procs-v<ver>-x86_64-linux.zip   aarch64: procs-v<ver>-aarch64-linux.zip
#   (the release also has an x86_64 .rpm and mac/windows zips, which must not match)
#   Checksums: none published, so only download and extract errors fail.

tool_procs_status() {
  if [ -x "$HOME/.local/bin/procs" ] || command -v procs >/dev/null 2>&1; then echo ok; else echo missing; fi
}

tool_procs_apply() {
  gh_release_tool_apply procs dalance/procs \
    '^procs-v.*-x86_64-linux\.zip$' '^procs-v.*-aarch64-linux\.zip$' ''
}

tool_procs_outdated() {
  # `procs --version` prints "procs 0.14.12"
  local out
  out="$(procs --version 2>/dev/null)" || return 1
  gh_release_outdated dalance/procs "$out"
}

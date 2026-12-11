# Tool: lazydocker. Sourced by lib/env.sh. Installed as the user into ~/.local/bin (no sudo).
# Source: GitHub release assets of jesseduffield/lazydocker (checked against v0.25.2).
#   x86_64: lazydocker_<ver>_Linux_x86_64.tar.gz   aarch64: lazydocker_<ver>_Linux_arm64.tar.gz
#   (also Linux_x86, Linux_armv6, Linux_armv7, which must not match; note the capital L)
#   Checksums: asset "checksums.txt", lines "<sha256>  <asset name>".

tool_lazydocker_status() {
  if [ -x "$HOME/.local/bin/lazydocker" ] || command -v lazydocker >/dev/null 2>&1; then echo ok; else echo missing; fi
}

tool_lazydocker_apply() {
  gh_release_tool_apply lazydocker jesseduffield/lazydocker \
    '^lazydocker_.*_Linux_x86_64\.tar\.gz$' '^lazydocker_.*_Linux_arm64\.tar\.gz$' '^checksums\.txt$'
}

tool_lazydocker_outdated() {
  # `lazydocker --version` prints "Version: 0.24.1" on its first line
  local out
  out="$(lazydocker --version 2>/dev/null)" || return 1
  gh_release_outdated jesseduffield/lazydocker "$out"
}

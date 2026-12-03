# Tool: lazygit. Sourced by lib/env.sh. Installed as the user into ~/.local/bin (no sudo).
# Source: GitHub release assets of jesseduffield/lazygit (checked against v0.67.0).
#   x86_64: lazygit_<ver>_linux_x86_64.tar.gz   aarch64: lazygit_<ver>_linux_arm64.tar.gz
#   (also linux_32-bit and linux_armv6, which must not match)
#   Checksums: asset "checksums.txt", lines "<sha256>  <asset name>".

tool_lazygit_status() {
  if [ -x "$HOME/.local/bin/lazygit" ] || command -v lazygit >/dev/null 2>&1; then echo ok; else echo missing; fi
}

tool_lazygit_apply() {
  gh_release_tool_apply lazygit jesseduffield/lazygit \
    '^lazygit_.*_linux_x86_64\.tar\.gz$' '^lazygit_.*_linux_arm64\.tar\.gz$' '^checksums\.txt$'
}

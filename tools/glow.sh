# Tool: glow (Markdown reader). Sourced by lib/env.sh. Installed as the user into ~/.local/bin (no sudo).
# Source: GitHub release assets of charmbracelet/glow (checked on 2026-12-11 against v3.1.0).
#   x86_64: glow_<ver>_Linux_x86_64.tar.gz   aarch64: glow_<ver>_Linux_arm64.tar.gz
#   (also Linux_arm and Linux_i386, which must not match; the archive holds glow_<ver>_Linux_<arch>/glow)
#   Checksums: asset "checksums.txt", lines "<sha256>  <asset name>".
# A snap install (/snap/bin/glow) is drift, reported only: the snap is never removed (no sudo, no snap).
# GLOW_SNAP_DIR (default /snap/bin) is the snap bin dir; tests point it elsewhere.

# ok: ~/.local/bin/glow is executable, or a glow outside the snap dir is on PATH. drift: the only glow
# is the snap one. missing: no glow.
tool_glow_status() {
  local p snapdir="${GLOW_SNAP_DIR:-/snap/bin}"
  if [ -x "$HOME/.local/bin/glow" ]; then echo ok; return 0; fi
  p="$(command -v glow 2>/dev/null)" || { echo missing; return 0; }
  case "$p" in
    "$snapdir"/*|*/snap/*) echo "drift snap install ($p)" ;;
    *) echo ok ;;
  esac
}

tool_glow_report_only() { :; }

tool_glow_apply() {
  gh_release_tool_apply glow charmbracelet/glow \
    '^glow_.*_Linux_x86_64\.tar\.gz$' '^glow_.*_Linux_arm64\.tar\.gz$' '^checksums\.txt$'
}

tool_glow_outdated() {
  # `glow --version` prints "glow version 3.1.0 (<commit>)"
  local out re='version ([0-9][^ ]*)'
  out="$(glow --version 2>/dev/null)" || return 1
  [[ "$out" =~ $re ]] || return 1
  gh_release_outdated charmbracelet/glow "${BASH_REMATCH[1]}"
}

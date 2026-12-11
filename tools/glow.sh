# Tool: glow (Markdown reader). Sourced by lib/env.sh. Installed as the user into ~/.local/bin (no sudo).
# Source: GitHub release assets of charmbracelet/glow (checked on 2026-12-11 against v3.1.0).
#   x86_64: glow_<ver>_Linux_x86_64.tar.gz   aarch64: glow_<ver>_Linux_arm64.tar.gz
#   (also Linux_arm and Linux_i386, which must not match; the archive holds glow_<ver>_Linux_<arch>/glow)
#   Checksums: asset "checksums.txt", lines "<sha256>  <asset name>".
# Only ~/.local/bin/glow (the release) counts as ok. Any other glow on PATH is drift, reported only and never
# removed (no sudo, no snap, no apt): "drift snap install (<path>)" for the snap, "drift system install (<path>)"
# for any other (apt builds print "version unknown", so the update check could not read them).
# GLOW_SNAP_DIR (default /snap/bin) is the snap bin dir; tests point it elsewhere.

# ok: ~/.local/bin/glow is executable. drift: another glow is on PATH (snap or system). missing: no glow.
tool_glow_status() {
  local p snapdir="${GLOW_SNAP_DIR:-/snap/bin}"
  if [ -x "$HOME/.local/bin/glow" ]; then echo ok; return 0; fi
  p="$(command -v glow 2>/dev/null)" || { echo missing; return 0; }
  case "$p" in
    "$snapdir"/*|*/snap/*) echo "drift snap install ($p)" ;;
    *) echo "drift system install ($p)" ;;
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

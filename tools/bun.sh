# Tool: bun. Sourced by lib/env.sh. Never runs under sudo.
#
# Shell rc protection. The real installer (https://bun.sh/install, read 2026-12) ends with
#   case $(basename "$SHELL") in
#   fish) ... appends to ~/.config/fish/config.fish
#   zsh)  ... appends "# bun" + BUN_INSTALL/PATH exports to ~/.zshrc     (line ~194-250)
#   bash) ... appends to ~/.bash_profile or ~/.bashrc (first writable)
#   *)    echo 'Manually add the directory to ~/.bashrc (or similar):'   (prints only, edits nothing)
#   esac
# The script has no opt-out variable. ~/.zshrc is a link to the repo .zshrc, which already holds
# guarded bun lines, so the edit must not happen. We run the installer with SHELL=/bin/sh: its
# basename "sh" falls into the `*)` branch, which only prints a hint. ~/.bun still lands in the
# real HOME (HOME is untouched) and the `completions` step (inside the zsh/bash/fish branches) is skipped.
# tests/test_env_tools.sh test_bun_does_not_touch_zshrc fails if this override is removed.

tool_bun_status() {
  if [ -e "$HOME/.bun/bin/bun" ]; then echo ok; else echo missing; fi
}

tool_bun_apply() {
  ( set -o pipefail; curl -fsSL https://bun.sh/install | SHELL=/bin/sh bash )
}

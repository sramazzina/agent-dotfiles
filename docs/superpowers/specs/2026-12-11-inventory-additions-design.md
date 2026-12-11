# Inventory additions: glow, tree-sitter-cli, neovim starter config — short design

Date: 2026-12-11. Status: approved by the user. Issue: #62.

## Intent
The user needs, on every machine and fast: glow (on sera01 it was a snap that cannot write `~/.config/glow`), tree-sitter-cli (needed by the neovim config), and a neovim starter config from kickstart.nvim so the first `nvim` start installs all plugins by itself. The kickstart config is temporary: the user will later write an own config, store it in this repo and use it instead.

## Facts found (2026-12-11)
- kickstart.nvim `master` `init.lua` uses the built-in `vim.pack` (Neovim >= 0.12; our pin is 0.12.7), not lazy.nvim; `vim.pack` clones missing plugins on first start. It uses nvim-treesitter `main`, which needs the tree-sitter CLI and a C compiler to build parsers. License MIT.
- kickstart prerequisites: git, make, unzip, gcc, ripgrep, fd-find, tree-sitter CLI, a clipboard tool (xclip). Already in `packages/apt.txt`: git, unzip, ripgrep, fd-find (with the `fd` link). Missing: make, gcc, xclip.

## Approaches
Only one sensible way: extend the existing component mechanisms (`tools/*.sh` with `_status`/`_apply`/`_outdated`, `packages/apt.txt`, an `env_step`). A separate script or a vendored copy of kickstart would add a second mechanism for no gain (vendoring was rejected: the user wants the latest kickstart, no pin).

## Design
1. **glow** — `tools/glow.sh`, same pattern as `tools/lazygit.sh`: latest GitHub release of `charmbracelet/glow`, asset for the architecture (x86_64/arm64), checksum verified, into `~/.local/bin`. `tool_glow_outdated` via `gh_release_outdated`. A glow resolved to `/snap/bin/glow` (and none in `~/.local/bin`) reports `drift` with `tool_glow_report_only` (reported, never removed; the user removes the snap).
2. **tree-sitter-cli** — `tools/tree-sitter.sh`, right after `nvm` in `ENV_TOOLS`: `npm install -g tree-sitter-cli` with the nvm default Node (never sudo). Status ok when `tree-sitter` resolves under the nvm default Node's bin. `_outdated` against the npm registry (`npm view tree-sitter-cli version` or registry JSON, 30 s timeout). Kept across Node LTS upgrades by the existing `--reinstall-packages-from=current`.
3. **neovim starter config** — env step `nvim_config` after `tool_neovim`: `missing` when `${XDG_CONFIG_HOME:-$HOME/.config}/nvim` does not exist; apply creates it and downloads `https://raw.githubusercontent.com/nvim-lua/kickstart.nvim/master/init.lua` (curl `-fsSL --max-time 30`, write to a temp file then move, so a failed download leaves no partial config). `ok` when the directory exists, whatever it holds: an existing config is never touched. Not part of the update check (a starter, copied once).
4. **apt** — add `make`, `gcc`, `xclip` to `packages/apt.txt`.
5. **Docs** — user manual component list and update-check section; README "add a tool" unaffected.

## Non-goals / anti-goals
- Never overwrite, merge or update an existing `~/.config/nvim`.
- Never remove a snap or an apt package.
- No pin of kickstart.

## Left to the builder
Exact glow asset regexes and checksum file name (verify against the real release); tree-sitter status/version parsing; test layout following existing tests.

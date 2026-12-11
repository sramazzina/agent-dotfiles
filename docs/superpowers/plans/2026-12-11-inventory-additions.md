# Inventory Additions Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** `install.sh` installs glow, tree-sitter-cli and a kickstart.nvim starter config (plus the missing kickstart apt prerequisites), with update checks for glow and tree-sitter-cli.

**Architecture:** Two new tool files in `tools/` following the existing `_status`/`_apply`/`_outdated` contract, one new env step `nvim_config` in `lib/env.sh`, three packages added to `packages/apt.txt`, user manual updated per task.

**Tech Stack:** Bash, curl + jq, npm (nvm default Node), the repo test runner `bash tests/run.sh` with PATH shims (`tests/lib.sh`, `tests/lib_env.sh`), shellcheck.

**Spec:** `docs/superpowers/specs/2026-12-11-inventory-additions-design.md`

## Global Constraints

- Contract: `tool_<name>_status` prints `ok|missing|drift|skipped` [detail]; `tool_<name>_apply`; optional `tool_<name>_outdated` (nothing / one detail line `<installed> → <latest>` / `skip <reason>`; non-zero = cannot tell), `tool_<name>_report_only`. Read the headers of `lib/env.sh` and `lib/updates.sh`.
- Network: GitHub through `gh_latest_tag` / `gh_release_tool_apply` (`lib/github_release.sh`); any other curl uses `-fsSL --max-time 30`; `GITHUB_TOKEN` never on argv.
- Never sudo for glow, tree-sitter-cli, nvim config. Never remove a snap or apt package. Never touch an existing `${XDG_CONFIG_HOME:-$HOME/.config}/nvim`.
- kickstart URL: `https://raw.githubusercontent.com/nvim-lua/kickstart.nvim/master/init.lua` (latest, no pin).
- apt additions: `make`, `gcc`, `xclip`.
- Bash layer: library files source-only; no hard-coded absolute paths; tests hermetic, no test modifies `shell/zsh/.zshrc`.
- Run the suite in the FOREGROUND: `bash tests/run.sh` (baseline 280 PASS, 1 known FAIL `test_second_run_quiet`). Never poll with `pgrep -f` loops. shellcheck changed Bash files: no new warnings.
- One task = one commit, local, never pushed. No co-author / "Generated with" lines. English.
- Each task updates the matching rows of `docs/user-manual.md` (Software components; update-check list where relevant).

## Review Focus

1. A glow from snap (`/snap/bin/glow`) and none in `~/.local/bin`: reported `drift`, installer never runs `snap` and still installs nothing over it unless the user removes the snap. Test: Task 1 `test_glow_snap_is_report_only_drift`.
2. No nvm / no default Node: tree-sitter step fails loudly (`failed: tool_tree_sitter`) or reports missing, never runs `npm` from apt or under sudo. Test: Task 2 `test_tree_sitter_without_nvm_fails_loud`.
3. kickstart download fails (offline, 404): no `~/.config/nvim` left behind, so the next run retries. Test: Task 3 `test_nvim_config_failed_download_leaves_nothing`.
4. `XDG_CONFIG_HOME` set to a non-default dir: the config goes there, not to `~/.config`. Test: Task 3 `test_nvim_config_honours_xdg_config_home`.
5. An existing but empty `~/.config/nvim` directory: counts as the user's config, untouched. Test: Task 3 `test_nvim_config_existing_dir_untouched`.

---

### Task 1: glow

**Files:**
- Create: `tools/glow.sh`
- Modify: `lib/env.sh` (`ENV_TOOLS`: add `glow` after `procs`), `docs/user-manual.md`
- Test: `tests/test_glow.sh` (fixtures via `SHIM_CURL_MAP` as in `tests/test_env_release_tools.sh` / helpers `upd_release` in `tests/lib_env.sh`)

**Interfaces:**
- Produces: `tool_glow_status` (`ok` when `~/.local/bin/glow` is executable or a non-snap `glow` is on PATH; `drift snap install (/snap/bin/glow)` when the only glow resolves under `/snap/`; else `missing`), `tool_glow_report_only`, `tool_glow_apply` (`gh_release_tool_apply glow charmbracelet/glow <x86_64 regex> <arm64 regex> <checksum regex>` — verify the real asset and checksum names of the latest release, e.g. `glow_<ver>_Linux_x86_64.tar.gz` / `glow_<ver>_Linux_arm64.tar.gz` / `checksums.txt`, and record them with the date in the file header), `tool_glow_outdated` (installed from `glow --version`, latest from `gh_latest_tag charmbracelet/glow`, via the existing `gh_release_outdated`).

- [ ] **Step 1: Write the failing tests** in `tests/test_glow.sh`:
  - `test_glow_installs_arch_asset`: fresh machine, `SHIM_UNAME=aarch64` → arm64 asset downloaded, checksum verified, `~/.local/bin/glow` exists, `changed: tool_glow`.
  - `test_glow_snap_is_report_only_drift`: a `glow` stub in a fake `/snap/bin`-like PATH entry whose resolved path contains `/snap/` and no `~/.local/bin/glow` → output `unchanged: tool_glow (drift: snap install …)` in a real run and `drift: tool_glow` in `--check`; no glow asset downloaded; no `snap` call in `calls.log`. (Make the snap path substitutable, e.g. `GLOW_SNAP_DIR` default `/snap/bin`, so the test needs no real `/snap`.)
  - `test_glow_outdated_listed`: glow prints `glow version 3.0.0 (…)`, tag `v3.1.0` → `--check-updates` cache has `item tool_glow 3.0.0 → 3.1.0`.

- [ ] **Step 2: Run, verify they fail** — `bash tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_glow'` → all FAIL.

- [ ] **Step 3: Implement** `tools/glow.sh` and the `ENV_TOOLS` entry per Interfaces; update the manual's Tools row (purpose: Markdown reader; location `~/.local/bin`; version check; snap = drift).

- [ ] **Step 4: Full suite + shellcheck** — `bash tests/run.sh` → only `test_second_run_quiet` fails; `shellcheck tools/glow.sh lib/env.sh tests/test_glow.sh` → no new warnings.

- [ ] **Step 5: Commit** — `git commit -m "feat(tools): install glow from GitHub releases, report snap installs"`

---

### Task 2: tree-sitter-cli

**Files:**
- Create: `tools/tree-sitter.sh`
- Modify: `lib/env.sh` (`ENV_TOOLS`: add `tree-sitter` right after `nvm`), `docs/user-manual.md`
- Test: `tests/test_tree_sitter.sh`

**Interfaces:**
- Consumes: nvm as installed by `tools/nvm.sh` (`~/.nvm/nvm.sh`, default alias), `env_path_nvm` (puts the default Node bin on PATH after the nvm step in `env_main`).
- Produces: `tool_tree_sitter_status` (`ok` when `tree-sitter` exists in the nvm default Node's bin dir — resolve it offline like `env_path_nvm` does with `nvm which default`; `missing` otherwise, including no nvm); `tool_tree_sitter_apply` (`npm install -g tree-sitter-cli` run with the nvm default Node — source `nvm.sh` in a `bash -c` as `tools/nvm.sh` does; fails when nvm or the default Node is absent; never sudo); `tool_tree_sitter_outdated` (installed from `tree-sitter --version`, e.g. `tree-sitter 0.25.3 (…)`; latest from `https://registry.npmjs.org/tree-sitter-cli/latest` `.version` with curl `-fsSL --max-time 30`; reuse `json_version_outdated` / `version_detail_outdated` from `lib/updates.sh`). Verify the real `tree-sitter --version` output on this machine (the user installed it with npm) and record it in the header.

- [ ] **Step 1: Write the failing tests** in `tests/test_tree_sitter.sh` (nvm stub as in the existing nvm tests; npm stub records argv in `calls.log` and creates the binary in the fake default Node bin):
  - `test_tree_sitter_installed_with_nvm_npm`: nvm present with a default Node, no tree-sitter → `calls.log` has `npm install -g tree-sitter-cli`, no `sudo` line, `changed: tool_tree_sitter`.
  - `test_tree_sitter_present_unchanged`: binary present in the default Node bin → `unchanged: tool_tree_sitter`, no npm call.
  - `test_tree_sitter_without_nvm_fails_loud`: no `~/.nvm` → `failed: tool_tree_sitter` (or `missing` in `--check`), no npm call, no sudo.
  - `test_tree_sitter_outdated_listed`: installed `0.25.3`, registry fixture `{"version":"0.25.4"}` → cache has `item tool_tree_sitter 0.25.3 → 0.25.4`; equal versions → no item.

- [ ] **Step 2: Run, verify they fail** — `bash tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_tree_sitter'` → all FAIL.

- [ ] **Step 3: Implement** per Interfaces; manual row (purpose: tree-sitter CLI for nvim-treesitter; location: nvm default Node global bin; npm; registry version check; kept across Node LTS upgrades).

- [ ] **Step 4: Full suite + shellcheck** (as Task 1, files `tools/tree-sitter.sh lib/env.sh tests/test_tree_sitter.sh`).

- [ ] **Step 5: Commit** — `git commit -m "feat(tools): install tree-sitter-cli with the nvm default Node"`

---

### Task 3: neovim starter config and kickstart prerequisites

**Files:**
- Modify: `lib/env.sh` (new step `nvim_config`, called in `env_main` right after the `ENV_TOOLS` loop, before `oh_my_zsh`), `packages/apt.txt` (add `make`, `gcc`, `xclip`), `docs/user-manual.md`
- Test: `tests/test_nvim_config.sh`

**Interfaces:**
- Produces: `nvim_config_dir` (prints `${XDG_CONFIG_HOME:-$HOME/.config}/nvim`), `nvim_config_status` (`ok` when that dir exists — any content, even empty; else `missing`), `nvim_config_apply` (downloads `https://raw.githubusercontent.com/nvim-lua/kickstart.nvim/master/init.lua` with curl `-fsSL --max-time 30` into a temp file under the parent dir, then creates the dir and moves the file to `<dir>/init.lua`; on any failure removes the temp file and leaves no `<dir>`; returns 1). No `_outdated`: not part of the update check.

- [ ] **Step 1: Write the failing tests** in `tests/test_nvim_config.sh` (kickstart URL served by `SHIM_CURL_MAP` from a fixture `-- kickstart fixture`):
  - `test_nvim_config_seeded_on_fresh_home`: no `~/.config/nvim` → `~/.config/nvim/init.lua` equals the fixture, `changed: nvim_config`.
  - `test_nvim_config_existing_dir_untouched`: empty `~/.config/nvim` exists → still empty after the run, `unchanged: nvim_config`, no kickstart URL in `calls.log`.
  - `test_nvim_config_failed_download_leaves_nothing`: kickstart URL unmapped (curl exits 22) → `failed: nvim_config`, exit 1, `~/.config/nvim` does not exist, no temp file left in `~/.config`.
  - `test_nvim_config_honours_xdg_config_home`: `XDG_CONFIG_HOME=$HOME/cfg` → `$HOME/cfg/nvim/init.lua` created, `~/.config/nvim` absent.
  - `test_nvim_config_check_reports_missing`: `--check` on a fresh home → `missing: nvim_config`, nothing written.
  - `test_apt_list_has_kickstart_prereqs`: `packages/apt.txt` contains `make`, `gcc`, `xclip` lines (existing apt tests must still pass with the longer list).

- [ ] **Step 2: Run, verify they fail** — `bash tests/run.sh 2>&1 | grep -E '^(PASS|FAIL) test_(nvim_config|apt_list_has)'` → all FAIL.

- [ ] **Step 3: Implement** per Interfaces; manual: Software components row "neovim starter config" (seeded once from kickstart.nvim `master` `init.lua` when no config exists; never updated or overwritten; first `nvim` start installs plugins via `vim.pack`; to be replaced later by the user's own config), apt list row mentions the kickstart prerequisites.

- [ ] **Step 4: Full suite + shellcheck** (as Task 1, files `lib/env.sh tests/test_nvim_config.sh`).

- [ ] **Step 5: Commit** — `git commit -m "feat(env): seed neovim with kickstart.nvim and add its apt prerequisites"`

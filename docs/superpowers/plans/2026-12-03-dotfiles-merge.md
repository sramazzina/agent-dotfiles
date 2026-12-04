# Dotfiles merge (env component + alignment check) Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Turn this repo's `install.sh` into one installer for the whole Linux work environment: a new `env` component (apt packages, third-party repos, tools, zsh) next to today's `agents` component, plus a read-only `--check` alignment report.

**Architecture:** `install.sh` stays the entry point and parses flags; shared helpers move to `lib/common.sh`, today's agent steps to `lib/agents.sh` (moved verbatim), env steps to `lib/env.sh` and `tools/<name>.sh`. Every env item implements a `<id>_status` / `<id>_apply` pair driven by one generic `env_step`, so `--check`, `--dry-run` and a real run share one detect logic. Tests run every env step against PATH shims that record calls and never touch the system.

**Tech Stack:** bash, jq, apt; existing bash test harness (`tests/run.sh`, `tests/lib.sh`).

**Spec:** `docs/superpowers/specs/2026-12-03-dotfiles-merge-design.md` (approved 2026-12-03). Read it before any task.

## Global Constraints

- English for all code, comments, messages, docs. The imported `install-nvim.sh` is translated; its logic is kept.
- Supported `env` platform: `/etc/os-release` `ID` or `ID_LIKE` contains `debian` or `ubuntu`, `apt-get` present, `uname -m` is `x86_64` or `aarch64`. Otherwise exit 2 before `agents`.
- `--only agents` must behave exactly like today's `install.sh` (all existing tests green, unchanged assertions).
- Idempotent: a second run logs only `unchanged:` lines for env items; `--check` after a run exits 0.
- Never print, copy or commit secret values; the `.zshrc` report lists variable NAMES only, from a static parse (never `source`).
- Third-party user installers (Claude Code, herdr, herdr core, opencode, nvm, uv, bun) never run under sudo. Root work goes through `env_sudo`, which calls `sudo -v` once.
- Third-party apt sources use `UBUNTU_CODENAME` from os-release when set, else `VERSION_CODENAME`.
- Backups of replaced files go to the existing `~/.agent-dotfiles-backups/<ts>/` mechanism (`backup_path` / `link_to`).
- Anchor `~/.agent-dotfiles` and backup dir name do not change.
- Tests never install real packages and never hit the network.
- Log line style: `<status>: <item>` as today (`created:`, `changed:`, `unchanged:`, `backed-up:`, `missing:`, `failed:`, `skipped:`).
- Exit codes: 0 ok / aligned; 1 any failure or (with `--check`) any `missing`/`drift`; 2 usage error or platform-gate refusal.

## Review Focus

1. A machine where `~/.zshrc` is a regular file holding `export SECRET=value`: the report shows `SECRET` and never `value`, in normal run, `--dry-run` and `--check` — pinned in Task 8.
2. `--check` on a machine where nothing is installed yet (no `claude`, no `jq`): it must still finish and report `missing`, not abort half-way — pinned in Task 2.
3. Linux Mint `/etc/os-release` (`ID=linuxmint`, `ID_LIKE="ubuntu debian"`, `VERSION_CODENAME=wilma`, `UBUNTU_CODENAME=noble`): gate passes, apt sources use `noble` — pinned in Tasks 3 and 6.
4. A failing `curl | sh` tool install in the middle of `env`: later env steps and `agents` still run, exit 1 — pinned in Task 9.
5. `--dry-run` on a bare machine: no file changes and no `sudo` call at all (not even `sudo -v`) — pinned in Task 9.

---

### Task 1: Split the installer and add `--only`

**Files:**
- Create: `lib/common.sh` (move `log`, `have`, `init_backup_dir`, `backup_path`, `link_to`, `copy_to_backup` and the globals they use)
- Create: `lib/agents.sh` (move `check_prerequisites`, `link_all`, `scan_stale`, `merge_settings`, `register_mcp`, `add_import`, `enable_dev` verbatim; add `agents_main`)
- Create: `lib/env.sh` (stub `env_main` that returns 0)
- Modify: `install.sh` (sources the libs via `$REPO_ROOT/lib/`, flag parsing, `main`)
- Modify: `tests/lib.sh` (`run_install`)
- Test: `tests/test_cli.sh`

**Interfaces:**
- Produces: globals `ONLY` (`""|agents|env`), `CHECK` (0/1), `DRY_RUN`, `FAILED`; `agents_main()` = today's sequence `check_prerequisites; link_all; scan_stale; merge_settings; register_mcp`; `env_main()`; `main` runs `env_main` (unless `ONLY=agents`) then `agents_main` (unless `ONLY=env`).
- Produces (tests): `run_install` prepends `--only agents` unless the args contain `--only` or `--enable-dev`, or `INSTALL_ALL=1` is set.

- [ ] **Step 1: Write failing tests in `tests/test_cli.sh`**
  - `test_only_invalid_value`: `run_install --only foo` → `RC=2`, `OUT` contains `Usage`.
  - `test_enable_dev_rejects_only_and_check`: `run_install --enable-dev "$TEST_HOME/p" --only env` → `RC=2`; same with `--check`.
  - `test_only_env_skips_agents`: `INSTALL_ALL=1 run_install --only env --dry-run` with stub `env_main` → `RC=0`, `~/.claude/CLAUDE.md` does not exist, `OUT` has no `CLAUDE.md` line.
  - `test_help_lists_new_flags`: `run_install --help` → `OUT` contains `--only`, `--check`.
- [ ] **Step 2: Run `bash tests/run.sh`** — expected: the 4 new tests FAIL, the 109 existing PASS.
- [ ] **Step 3: Move code and implement flags.** Pure move for agent functions (no logic edits). `--only` accepts `agents|env`; `--check` sets `CHECK=1` and `DRY_RUN=1`; `--enable-dev` combined with `--only` or `--check` → usage, exit 2. Update `usage` text and the header comment (drop "never installs prerequisites" — env now does).
- [ ] **Step 4: Run `bash tests/run.sh`** — expected: all PASS (113), exit 0.
- [ ] **Step 5: Commit** `refactor(install): split into lib/ and add --only`

### Task 2: Status reporting and `--check` for agents

**Files:**
- Modify: `lib/common.sh`, `install.sh`
- Test: `tests/test_check.sh`

**Interfaces:**
- Produces: `report_status <ok|missing|drift|skipped> <item> [detail]` → prints `<status>: <item>[ (<detail>)]`, increments `CHECK_OK`, `CHECK_MISSING`, `CHECK_DRIFT`, `CHECK_SKIPPED`.
- Produces: `print_check_summary` → `check: <n> ok, <n> missing, <n> drift, <n> skipped` then `aligned` or `not aligned`; `main` with `CHECK=1` exits 0 if missing+drift = 0, else 1.
- Agents in check mode: agent steps run unchanged with `DRY_RUN=1`; `log` maps each line it prints to a status (`unchanged:` → ok; `created:`, `missing:` → missing; `changed:`, `backed-up:`, `drift` → drift; `skipped:` → skipped). The builder reads every log prefix used in `lib/agents.sh` and maps each one; lines with no status prefix are not counted.
- In check mode `check_prerequisites` must not set `FAILED=1` (a missing `jq`/`claude` is a `missing` item, and the remaining agent steps that need it report `skipped`).

- [ ] **Step 1: Write failing tests**
  - `test_check_fresh_home_not_aligned`: fresh `setup_home`, `run_install --only agents --check` → `RC=1`, `OUT` contains `missing:` and `not aligned`; `~/.claude/CLAUDE.md` still absent.
  - `test_check_after_install_aligned`: `run_install` then `run_install --only agents --check` → `RC=0`, `OUT` contains `aligned` and `0 missing, 0 drift`.
  - `test_check_without_jq_finishes`: PATH without `jq` (shim dir that hides it) → `RC=1`, `OUT` contains `missing: jq` and the summary line.
- [ ] **Step 2: Run tests** — expected: 3 new FAIL.
- [ ] **Step 3: Implement** `report_status`, `print_check_summary`, the `log` mapping, check-mode handling in `check_prerequisites` and in steps that depend on `jq`.
- [ ] **Step 4: Run `bash tests/run.sh`** — all PASS.
- [ ] **Step 5: Commit** `feat(install): --check alignment report for agents`

### Task 3: Platform gate, env step engine, test shims

**Files:**
- Modify: `lib/env.sh`
- Create: `tests/lib_env.sh` (sourced by env tests)
- Test: `tests/test_env_gate.sh`

**Interfaces:**
- Produces: `env_platform_gate` → reads `${OS_RELEASE_FILE:-/etc/os-release}`; sets `ENV_ARCH` (`x86_64|aarch64`) and `ENV_CODENAME`; on refusal logs `unsupported platform: <reason>` and `main` exits 2 before `agents`. With `--only agents` it is never called.
- Produces: `env_step <id>` → calls `<id>_status` (prints `ok|missing|drift`); `CHECK=1` → `report_status`; `ok` → `log "unchanged: <id>"`; `DRY_RUN=1` → `log "would apply: <id>"`; else `<id>_apply` → `log "changed: <id>"` or `log "failed: <id>"` + `FAILED=1`, never aborting `env_main`.
- Produces: `env_sudo <cmd...>` → first call runs `sudo -v` (failure: `log "failed: sudo"`, `FAILED=1`, return 1), then `sudo <cmd...>`. Never called in `DRY_RUN`/`CHECK`.
- Produces (tests): `setup_env_shims` writes shims into `$TEST_HOME/bin` for `sudo`, `apt-get`, `apt-cache`, `dpkg-query`, `add-apt-repository`, `curl`, `git`, `chsh`, `getent`, `uname`, `usermod`, `gpg`, `tee`-via-sudo; each appends `<name> <args>` to `$TEST_HOME/calls.log`. `sudo` records and does NOT execute. Knobs: `SHIM_UNAME` (default `x86_64`), `SHIM_INSTALLED` (space list for `dpkg-query`), `SHIM_FAIL` (shim names that exit 1). `write_os_release <ID> <ID_LIKE> <VERSION_CODENAME> [UBUNTU_CODENAME]` writes `$TEST_HOME/os-release` and exports `OS_RELEASE_FILE`.

- [ ] **Step 1: Write failing tests**
  - `test_gate_ubuntu_x86_64_passes`, `test_gate_mint_uses_ubuntu_codename` (Mint values from Review Focus 3 → `ENV_CODENAME=noble`, asserted via a `--check --only env` log line `platform: linuxmint noble x86_64`), `test_gate_aarch64_passes` (`SHIM_UNAME=aarch64`).
  - `test_gate_refuses_fedora`: `ID=fedora`, `ID_LIKE=""` → `RC=2`, `OUT` contains `unsupported platform`, and with `INSTALL_ALL=1` no agent file was created.
  - `test_gate_refuses_armv7`: `SHIM_UNAME=armv7l` → `RC=2`.
- [ ] **Step 2: Run tests** — FAIL.
- [ ] **Step 3: Implement** gate (logs `platform: <ID> <codename> <arch>`), `env_step`, `env_sudo`, shims.
- [ ] **Step 4: Run `bash tests/run.sh`** — all PASS.
- [ ] **Step 5: Commit** `feat(env): platform gate and step engine`

### Task 4: apt packages

**Files:**
- Create: `packages/apt.txt` (exact list: `git jq zip unzip python3 fzf zsh ncdu duf ripgrep fd-find bat ranger zoxide eza glances iotop lsof rsync curl`, one per line, `#` comments allowed)
- Modify: `lib/env.sh`
- Test: `tests/test_env_apt.sh`

**Interfaces:**
- Produces: items `apt_universe` (status `ok` when `apt-cache policy` output contains `/universe`, or the distro is not Ubuntu-like; apply: `env_sudo add-apt-repository -y universe`), `apt_packages` (status: `missing` if any listed package is not installed per `dpkg-query -W -f='${Status}'`; apply: `env_sudo apt-get update` then one `env_sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y <missing...>`), `local_bin_links` (`~/.local/bin/bat → $(command -v batcat)`, `~/.local/bin/fd → $(command -v fdfind)`, only if the target exists and the name is not already a command; via `link_to`).
- Produces: `env_main` order so far: gate, `apt_universe`, `apt_packages`, `local_bin_links`.

- [ ] **Step 1: Write failing tests**
  - `test_apt_installs_only_missing`: `SHIM_INSTALLED` = all but `ranger zoxide` → `calls.log` has exactly one `apt-get install` line ending with `ranger zoxide`.
  - `test_apt_all_present_no_install`: all installed → no `apt-get install` in `calls.log`, `OUT` has `unchanged: apt_packages`.
  - `test_apt_list_ignores_comments`: a `#` line in a copy of the list (via `APT_LIST_FILE` override) is not passed to apt.
  - `test_bat_fd_links`: shims `batcat`, `fdfind` on PATH → `~/.local/bin/bat` and `fd` are symlinks to them; second run logs `unchanged: local_bin_links`.
  - `test_apt_check_reports_missing`: `--check --only env` with two missing → `missing: apt_packages (ranger zoxide)`, `RC=1`, no `sudo` line in `calls.log`.
- [ ] **Step 2–4:** run (FAIL) → implement → run `bash tests/run.sh` (PASS).
- [ ] **Step 5: Commit** `feat(env): apt packages`

### Task 5: Third-party apt repos: gh and Docker

**Files:**
- Modify: `lib/env.sh`
- Test: `tests/test_env_repos.sh`

**Interfaces:**
- Produces: item `gh_cli` (status `ok` when `/etc/apt/sources.list.d/github-cli.list` exists — path overridable by `APT_SOURCES_DIR` for tests — and `gh` is installed; apply: keyring `https://cli.github.com/packages/githubcli-archive-keyring.gpg` → `/etc/apt/keyrings/githubcli-archive-keyring.gpg`, source line `deb [arch=<dpkg arch> signed-by=...] https://cli.github.com/packages stable main`, `apt-get update`, `apt-get install -y gh`).
- Produces: item `docker` (status `ok` when `command -v docker` succeeds — any source; apply: Docker's official keyring + source `https://download.docker.com/linux/ubuntu <ENV_CODENAME> stable` — for `ID=debian` use `/linux/debian` — then install `docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`, then `env_sudo usermod -aG docker "$USER"` and log `note: log out and in again for the docker group`).
- dpkg arch mapping: `x86_64 → amd64`, `aarch64 → arm64`.

- [ ] **Step 1: Write failing tests**
  - `test_gh_repo_added_when_missing` (asserts the sudo-recorded source line contains `cli.github.com/packages stable main` and `arch=amd64`).
  - `test_docker_skipped_when_present` (a `docker` shim on PATH → no `download.docker.com` in `calls.log`, `unchanged: docker`).
  - `test_docker_mint_uses_noble` (Mint os-release, no docker → source line contains `linux/ubuntu noble stable`, `usermod -aG docker` recorded).
  - `test_docker_arm64_arch` (`SHIM_UNAME=aarch64` → `arch=arm64`).
- [ ] **Step 2–4:** FAIL → implement → PASS (`bash tests/run.sh`).
- [ ] **Step 5: Commit** `feat(env): gh and docker repositories`

### Task 6: Tools with script installers (incl. uv, bun), nvm/Node, neovim

**Files:**
- Create: `tools/claude.sh`, `tools/herdr.sh`, `tools/herdr-core.sh`, `tools/opencode.sh`, `tools/nvm.sh`, `tools/neovim.sh`, `tools/uv.sh`, `tools/bun.sh`
- Create: `tools/install-nvim.sh` (copy of `/home/sramazzina/work/sramazzina/mydotfiles/nvim/install-nvim.sh`, comments/messages/usage translated to English, logic unchanged)
- Modify: `lib/env.sh` (sources `tools/*.sh`, ordered list `ENV_TOOLS`)
- Test: `tests/test_env_tools.sh`

**Interfaces:**
- Each `tools/<name>.sh` defines `tool_<name>_status` and `tool_<name>_apply` (name with `-` → `_`); `env_step tool_<name>` drives them.
- Status/apply table (commands exactly as in the spec's tools table):
  - claude: `ok` if `~/.local/bin/claude` exists; apply `curl -fsSL https://claude.ai/install.sh | bash` (no sudo).
  - herdr: `~/.local/bin/herdr`; `curl -fsSL https://herdr.dev/install.sh | sh`.
  - herdr_core: `~/.local/bin/herdr-core`; `curl -fsSL https://releases.herdr.dev/core/install.sh | sh`.
  - opencode: `~/.opencode/bin/opencode`; `curl -fsSL https://opencode.ai/v2/install | bash -s -- --no-modify-path`.
  - uv: `~/.local/bin/uv`; `curl -LsSf https://astral.sh/uv/install.sh | env UV_NO_MODIFY_PATH=1 sh`.
  - bun: `~/.bun/bin/bun`; `curl -fsSL https://bun.sh/install | bash`. The builder reads the current bun install script and prevents its shell rc edits (`~/.zshrc` may be the repo link; the repo `.zshrc` already holds guarded bun lines), and records how in the tool file header.
  - nvm: `ok` if `~/.nvm/nvm.sh` exists AND `nvm ls --no-colors lts/*` shows an installed LTS (run in a `bash -c` that sources nvm.sh); apply: official nvm install script with `PROFILE=/dev/null`, then `nvm install --lts`. If the apt `nodejs` package is installed, status is `drift` with detail `apt nodejs also installed` (report only; the apt package is not removed).
  - neovim: status `ok` if `nvim` resolves, else `missing` (no network in status); apply runs `env_sudo`-free `"$REPO_ROOT/tools/install-nvim.sh" --remove-apt` (the script calls sudo itself) on EVERY real run (not on `--check`/`--dry-run`), even when status is `ok`. (Superseded on 2026-12-04: neovim pinned to `0.12.7`, see spec tools table; applied only when the installed version differs.)
- `ENV_TOOLS=(claude herdr herdr-core opencode uv bun nvm neovim lazygit lazydocker procs)` (last three come in Task 7).
- Tests stub tool installers through the `curl` shim: knob `SHIM_CURL_BODY` (script text printed for any URL); a run that makes the installer create the expected file proves the pipe works.

- [ ] **Step 1: Write failing tests**
  - `test_tools_skip_when_present` (create the four detect files + `.nvm/nvm.sh` + nvim shim → no `curl` for those URLs; `unchanged:` lines).
  - `test_tool_install_never_sudo` (all missing → `calls.log` has no `sudo` line containing `claude.ai`, `herdr.dev`, `opencode.ai`, `nvm-sh`, `astral.sh`, `bun.sh`).
  - `test_bun_does_not_touch_zshrc` (`~/.zshrc` is a symlink to a temp file; bun missing; the stubbed installer behaves like the real one on rc files → the target file is unchanged after the run).
  - `test_opencode_no_modify_path` (curl call line for opencode followed by `--no-modify-path` in the recorded bash args).
  - `test_neovim_runs_every_real_run_not_check` (`install-nvim.sh` replaced via `NVIM_SCRIPT` override with a recorder: called once on a real run with `--remove-apt`; not called with `--check` or `--dry-run`).
  - `test_nvm_drift_when_apt_nodejs` (`SHIM_INSTALLED` includes `nodejs`, nvm present → `--check` shows `drift: tool_nvm (apt nodejs also installed)`).
  - `test_install_nvim_english` (`grep -c` for common Italian words `Installa|versione|manca|Scarico` in `tools/install-nvim.sh` → 0) and `bash -n tools/install-nvim.sh` passes.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(env): script-installed tools, nvm and neovim`

### Task 7: GitHub-release tools: lazygit, lazydocker, procs

**Files:**
- Create: `tools/lazygit.sh`, `tools/lazydocker.sh`, `tools/procs.sh`, `lib/github_release.sh`
- Test: `tests/test_env_release_tools.sh`

**Interfaces:**
- Produces: `gh_latest_asset_url <owner/repo> <regex>` → prints the `browser_download_url` of the first asset of `https://api.github.com/repos/<owner/repo>/releases/latest` matching regex (uses `GITHUB_TOKEN` header if set; jq parse), non-zero if none. `install_release_binary <url> <binary-name> <dest-dir>` → downloads to a temp dir, verifies a `.sha256`/`checksums.txt` sibling when the release has one, extracts (`.tar.gz` or `.zip`), installs `<binary-name>` into `<dest-dir>` (`~/.local/bin`), mode 755.
- Repos and arch regex (the builder verifies the asset names, arm64 included, against the real latest releases before writing the regexes, and records them in the tool file header): `jesseduffield/lazygit`, `jesseduffield/lazydocker`, `dalance/procs`. Status `ok` if `command -v <bin>` succeeds.
- If no asset matches the arch: `failed: tool_<name> (no <arch> asset)`, `FAILED=1`, run continues.

- [ ] **Step 1: Write failing tests** — fixture release JSON served by the `curl` shim (`SHIM_CURL_MAP` file: URL regex → fixture path):
  - `test_release_picks_arch_asset` (x86_64 and aarch64 fixtures → the right URL is downloaded).
  - `test_release_no_arch_asset_fails_loud_continues` (no aarch64 asset → `failed: tool_procs`, the next tool still runs, `RC=1`).
  - `test_release_tool_skip_when_present`.
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(env): GitHub-release tools`

### Task 8: zsh, oh-my-zsh, `.zshrc`

**Files:**
- Create: `shell/zsh/.zshrc` (from `mydotfiles/.zshrc` with the spec's cleanup list: drop the p10k instant-prompt block; add nvm init and `~/.opencode/bin` PATH; keep `load_exports`; keep guarded bun/sdkman lines with `/home/sramazzina/` → `$HOME`; fix the `$PATHvim.opt.shitwidth` line), `shell/zsh/themes/robbyrussell.zsh-theme` (from `mydotfiles/oh-my-zsh/themes/robbyrussell/robbyrussell.zsh-theme`)
- Modify: `lib/env.sh`
- Test: `tests/test_env_shell.sh`

**Interfaces:**
- Produces items, in this order after tools: `oh_my_zsh` (status: `~/.oh-my-zsh/oh-my-zsh.sh` exists; apply: official install script with `RUNZSH=no CHSH=no KEEP_ZSHRC=yes`), `zsh_plugins` (`zsh-autosuggestions`, `zsh-syntax-highlighting` under `${ZSH_CUSTOM:-~/.oh-my-zsh/custom}/plugins/`; apply: `git clone --depth 1` from `https://github.com/zsh-users/<name>`), `zsh_theme` (link via `link_to`), `zshrc` (link `~/.zshrc` → `$REPO_ROOT/shell/zsh/.zshrc` via `link_to`, which backs up the old one; then `report_dropped_exports <old-file>`), `login_shell` (status: `getent passwd "$USER"` field 7 ends in `/zsh`; apply: `env_sudo chsh -s "$(command -v zsh)" "$USER"`).
- Produces: `report_dropped_exports <file>` → static parse of `^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)=`; names not assigned anywhere in the new `.zshrc` are printed as `note: move to ~/.config/exports/: NAME1 NAME2`. Follows a symlink to its target. Runs in real, `--dry-run` and `--check` modes (in `--check` the `zshrc` item is `drift` when `~/.zshrc` is not the repo link).

- [ ] **Step 1: Write failing tests**
  - `test_zshrc_secret_names_only` (old `~/.zshrc` with `export GITHUB_TOKEN="ghp_x1"` and `export OPENROUTER_API_KEY=sk-x2` → `OUT` contains `GITHUB_TOKEN` and `OPENROUTER_API_KEY`, contains neither `ghp_x1` nor `sk-x2`, in all three modes; backup file exists under `~/.agent-dotfiles-backups/`).
  - `test_zshrc_link_idempotent` (second run: `unchanged: zshrc`, no new backup dir).
  - `test_zshrc_old_symlink_backed_up_as_link`.
  - `test_plugins_cloned_once`, `test_login_shell_chsh_recorded` (getent shim returns `/bin/bash` → `sudo chsh -s` recorded; returns `/usr/bin/zsh` → nothing).
  - `test_repo_zshrc_has_no_home_literal` (`grep -c '/home/sramazzina' shell/zsh/.zshrc` → 0; `zsh -n` if zsh is available, else skip with a log line).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(env): zsh and oh-my-zsh setup`

### Task 9: Default-run orchestration contract

**Files:**
- Modify: `install.sh`, `lib/env.sh`
- Test: `tests/test_orchestration.sh`

**Interfaces:**
- Consumes everything above. `env_main` order: gate → apt_universe → apt_packages → local_bin_links → gh_cli → docker → tools (`ENV_TOOLS`) → oh_my_zsh → zsh_plugins → zsh_theme → zshrc → login_shell.

- [ ] **Step 1: Write failing tests** (all with `INSTALL_ALL=1`, shims, Ubuntu os-release)
  - `test_default_runs_env_then_agents` (first env log line precedes first agent log line; `~/.claude/CLAUDE.md` link created).
  - `test_env_failure_continues_to_agents` (`SHIM_FAIL=curl` → `failed:` lines, agent links still created, `RC=1`).
  - `test_dry_run_bare_machine_no_changes` (snapshot `find "$HOME"` before/after equal except nothing; `calls.log` has no `sudo` line at all).
  - `test_check_full_bare_machine` (`--check` → `RC=1`, summary line present, `calls.log` has no `sudo`, `apt-get install`, or curl-to-installer lines).
  - `test_second_run_quiet` (run twice with shims that make installs "succeed" by creating detect files; second `OUT` has no `changed:`/`created:` lines except `tool_neovim`).
- [ ] **Step 2–4:** FAIL → implement → PASS.
- [ ] **Step 5: Commit** `feat(install): env then agents orchestration`

### Task 10: README

**Files:**
- Modify: `README.md`

- [ ] **Step 1: Rewrite README** per the spec's Documentation section: title `# dotfiles`, purpose (whole Linux work environment), fresh-machine bootstrap (spec block, using `https://github.com/sramazzina/dotfiles.git`), components and flags (`--only`, `--check`, `--dry-run`, `--enable-dev`, `--lang`), exit codes, supported platforms (Debian/Ubuntu/Mint/DGX OS; x86_64/aarch64), package list and how to add one (`packages/apt.txt`), tools list and how to add one (`tools/<name>.sh` with `_status`/`_apply`), shell setup and `~/.config/exports/`, aligning an existing machine (`--check` → move secrets → run → `--check`), plus the existing agent sections kept. Every repo-name mention says `dotfiles`; the anchor `~/.agent-dotfiles` stays and the README says why (imports in projects).
- [ ] **Step 2: Verify** `grep -n 'agent-dotfiles' README.md` → only anchor/backup-path mentions remain; `bash tests/run.sh` → all PASS.
- [ ] **Step 3: Commit** `docs(readme): document the dotfiles environment installer`

### Task 11: Align this server (`sera01`) — with the user

Main agent, interactive. Not a subagent task.

- [ ] **Step 1:** Run `~/.agent-dotfiles` update from the dev clone (`git -C ~/.agent-dotfiles pull --ff-only <dev clone> main`), then `~/.agent-dotfiles/install.sh --check`; show the user the `missing`/`drift` list (no values).
- [ ] **Step 2:** User moves the secrets from the current `~/.zshrc` into `~/.config/exports/` (and rotates the two exposed credentials). Wait for confirmation.
- [ ] **Step 3:** Run `~/.agent-dotfiles/install.sh`; expected exit 0 (or explained failures).
- [ ] **Step 4:** Run `--check`; expected `aligned`, exit 0. User opens a new login shell: zsh, prompt theme, aliases, `GITHUB_TOKEN` present from exports.
- [ ] **Step 5:** Record results in the handoff. Mint PC and DGX Spark runs are listed as open live checks for the user.

### Task 12: Rename to `dotfiles`, archive mydotfiles — last, with the user

Main agent, interactive, end of a session. Each outward step needs the user's explicit go.

- [ ] **Step 1:** Update repo-name strings in `docs/` (not historical specs/plans/handoffs) and comments to `dotfiles`; keep anchor/backup names. Commit `chore: rename repo references to dotfiles`; push (explicit user request).
- [ ] **Step 2:** `gh repo rename dotfiles --repo sramazzina/agent-dotfiles` (user go).
- [ ] **Step 3:** `git remote set-url origin git@github.com:sramazzina/dotfiles.git` in the dev clone and in `~/.agent-dotfiles`; `git fetch` works in both.
- [ ] **Step 4:** Write the handoff (new paths, open live checks: Mint, Spark), commit, push.
- [ ] **Step 5:** `gh repo archive sramazzina/mydotfiles --yes` (user go).
- [ ] **Step 6 (last action of the session):** move the dev clone dir to `/home/sramazzina/work/sramazzina/dotfiles` and the Claude project folder `~/.claude/projects/-home-sramazzina-work-sramazzina-agent-dotfiles` → `...-dotfiles`; update the Serena project path if `.serena/project.yml` stores it. Tell the user to start the next session from the new directory.

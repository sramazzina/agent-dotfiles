# Merge mydotfiles into this repo: one Linux work-environment installer — design

Date: 2026-12-03. Status: approved (2026-12-03). Size: project (full design).

## Intent

The user works agentically on every Linux machine: a Linux Mint PC, office servers (e.g. `sera01`, Ubuntu 24.04), and an NVIDIA DGX Spark (arm64, DGX OS 7 = Ubuntu 24.04). Today two repos cover the environment:

- this repo (`agent-dotfiles`): agent configuration (`~/.claude`, settings merge, hooks, MCP, skills, dev profile), with an idempotent, tested `install.sh`;
- `mydotfiles` (`/home/sramazzina/work/sramazzina/mydotfiles`, public): 7 files, no installer — `.zshrc`, an oh-my-zsh theme, an old global `.claude/CLAUDE.md`, a project-specific `hop-dev/`, and (new, untracked) `nvim/install-nvim.sh`.

The user wants one repo and one command that configures a machine completely: system packages, shell, developer tools, and the agent configuration. On a machine where only the agent part is wanted, the agent part must run alone.

## Decisions taken by the user

1. This repo is the base. All agent configuration comes from this repo; everything agent-related in mydotfiles (`.claude/CLAUDE.md`, `hop-dev/`) is discarded. From mydotfiles keep `.zshrc`, the oh-my-zsh theme, and `nvim/install-nvim.sh`.
2. Same environment on PC and servers (zsh + Claude Code + tools).
3. `install.sh` installs software by default, not only configuration.
4. The agent part can run alone (`--only agents`).
5. Linux only. Windows stays in issue #35 (out of scope). Supported family: Debian/Ubuntu and derivatives (Mint, DGX OS) with `apt`, on x86_64 and aarch64.
6. Install both `herdr` and herdr core (`hc`).
7. Software list (below), including `gh` and `curl`; `dstat` dropped (not in Ubuntu 24.04); Node via nvm (LTS) instead of apt `nodejs`/`npm`; neovim via the user's script (changed on 2026-12-04: pinned to a reference version, initially `0.12.7`, instead of latest); Docker installed only if missing. Added later the same day: `uv` and `bun` (script-installed tools, not apt) and `unzip` (the bun installer needs it).
8. Rename: GitHub repo `sramazzina/agent-dotfiles` → `sramazzina/dotfiles`; dev clone directory `.../agent-dotfiles` → `.../dotfiles`. The anchor path `~/.agent-dotfiles` does NOT change (it is referenced by `@~/.agent-dotfiles/...` imports in every enabled project's `CLAUDE.local.md` and by the hook path in settings).
9. Archive the `mydotfiles` GitHub repo after the merge (read-only, not deleted).

## Goals

- One command on a fresh supported machine gives the full environment.
- Re-running is safe and quiet (idempotent), like today's installer.
- `--only agents` behaves exactly like today's `install.sh` (no regression for agent-only machines).
- arm64 (DGX Spark) works like x86_64.
- Adding a package or tool is a one-line or one-file change.

## Non-goals

- Windows, macOS, non-apt distributions (the `env` component refuses them with a clear message; `agents` keeps today's behavior).
- Keeping tools updated after install. neovim is pinned to a reference version in the repo; bumping it is a one-line repo change. Claude Code auto-updates; herdr/hc/opencode have their own update commands.
- Managing secrets or the content of `~/.config/exports/`.
- git config, ssh config, systemd units, desktop settings.
- Changing the anchor path `~/.agent-dotfiles`.

## Anti-goals (failure even if it works)

- The installer prints, copies, or commits secret values.
- An existing `~/.zshrc` (or any replaced file) is lost without a backup.
- A run on an agent-only machine changes shell or packages.
- Tests that install real packages or hit the network.

## Constraints

- Artifacts in English (code, comments, messages). `install-nvim.sh` is translated to English when imported; its logic is kept.
- bash, matching the existing installer and test style (`tests/run.sh`, `tests/lib.sh`).
- The installer runs as the normal user and uses `sudo` for system changes. Third-party installers that refuse sudo (Claude Code) run as the user.
- Existing backup mechanism: anything replaced goes to `~/.agent-dotfiles-backups/<timestamp>/`, path preserved.
- `universe` must be enabled (eza, neovim, fzf, zoxide… live there).

## Approaches considered

| Approach | Trade-off | Outcome |
|---|---|---|
| A. Configure and check only; print install commands for missing software | Simple, no sudo; manual work on every new machine | Rejected: the user wants full setup |
| **B. Full setup by default, components selectable** | sudo, distro differences, more code to test | **Chosen** |
| C. Rewrite with chezmoi / Ansible | Discards a working, tested installer; overkill for a handful of hand-managed machines | Rejected |

Naming: A keep `agent-dotfiles` (misleading); **B rename repo + directory, keep anchor** (chosen); C also rename the anchor (requires migrating every project's imports on every machine — deferred, may be done later as its own step).

## Design

### Components and CLI

Two components:

- `env` — packages, third-party apt repos, tools, shell.
- `agents` — everything today's `install.sh` does.

```
install.sh                         # env, then agents
install.sh --only agents           # today's behavior
install.sh --only env
install.sh --dry-run               # combinable with the above
install.sh --check                 # read-only alignment report, combinable with --only
install.sh --enable-dev <dir> [--lang <lang>]...   # unchanged
```

### Alignment check (`--check`)

Existing machines (this server included) were set up by hand and may not match the repo. `--check` verifies a machine against the desired state without changing anything:

- one line per item with a status: `ok`, `missing`, `drift` (present but different: e.g. `~/.zshrc` is a regular file, not the repo link; login shell is not zsh; Node only from apt; `universe` disabled; settings keys differ from the fragment), `skipped` (component not selected / not applicable);
- covers both components: apt packages, third-party repos, tools, oh-my-zsh + plugins + theme, `.zshrc` link, login shell, and today's agent items (links, settings merge result, MCP servers);
- final summary with counts; exit code 0 when aligned, 1 when anything is `missing` or `drift`, 2 on a platform-gate refusal;
- never prints secret values (for `.zshrc` drift it may list variable names only).

Aligning a machine = running `install.sh` (same components). Because every step is idempotent, a run on an aligned machine changes nothing, and `--check` right after a run reports aligned. `--check` reuses the detect logic of each step (one source of truth per item); `--dry-run` keeps its current meaning (show the actions a run would take).

`env` runs before `agents` because `agents` needs `claude`, `jq`, `gh`.

Failure contract (default run): a failing `env` step is reported loudly, the remaining `env` steps still run (same `FAILED=1` pattern as today's installer), then `agents` runs; `agents` fails on its own existing prerequisite checks if `jq` or `claude` are still missing. Exit code 1 if any step failed. The platform gate is the exception: refusal stops the run before `agents` (exit 2).

sudo: when `env` has work that needs root, the installer calls `sudo -v` once up front. If sudo is unavailable or refused, `env` fails loud (no silent skip). Never run third-party user installers (Claude Code, herdr, hc, opencode, nvm, uv, bun) under sudo.

### Platform gate (env only)

From `/etc/os-release`: `ID` or `ID_LIKE` contains `debian` or `ubuntu`, and `apt-get` exists. Architecture from `uname -m`: `x86_64` or `aarch64`. Otherwise `env` stops with a clear message and a non-zero exit; with the default run, `agents` does not start (the user asked for a full setup that cannot be completed). `--only agents` skips the gate.

### Packages (declarative)

`packages/apt.txt`, one package per line, comments allowed:

```
git jq zip unzip python3 fzf zsh ncdu duf ripgrep fd-find bat ranger zoxide eza
glances iotop lsof rsync curl
```

Installed with one `apt-get install -y` of the missing ones (`DEBIAN_FRONTEND=noninteractive`). After install, links in `~/.local/bin`: `bat → batcat`, `fd → fdfind` (only if the target exists and the link name is free).

### Third-party apt repositories

- **GitHub CLI** (`gh`): official GitHub apt repo (Ubuntu's `gh` is old). Keyring in `/etc/apt/keyrings`, source in `/etc/apt/sources.list.d/`.
- **Docker**: only if `docker` is not installed. Official Docker apt repo; packages `docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`; add the user to group `docker` (message: re-login needed). An existing Docker install is never touched.

### Tools with their own installer

One file per tool in `tools/<name>.sh`, each defining a detect check and an install step. Install only if missing; neovim also when its version differs from the pinned one.

| Tool | Detect | Install |
|---|---|---|
| Claude Code | `~/.local/bin/claude` | `curl -fsSL https://claude.ai/install.sh \| bash` (as user, never sudo) |
| herdr | `~/.local/bin/herdr` | `curl -fsSL https://herdr.dev/install.sh \| sh` |
| herdr core (`hc`) | `~/.local/bin/herdr-core` | `curl -fsSL https://releases.herdr.dev/core/install.sh \| sh` (creates `hc`) |
| opencode | `~/.opencode/bin/opencode` | `curl -fsSL https://opencode.ai/v2/install \| bash -s -- --no-modify-path` |
| nvm + Node LTS | `~/.nvm/nvm.sh` | official nvm install script with `PROFILE=/dev/null` (no rc edits), then `nvm install --lts` |
| neovim | `nvim --version` equals the pinned version (initially `0.12.7`): `ok`; other version: `drift`; absent: `missing` (no network) | `tools/install-nvim.sh -v <pinned> --remove-apt` (imported from mydotfiles, translated; no `--deps`, apt list covers it). Runs only when status is not `ok`. The script's `GITHUB_TOKEN` use (if any) must not put the token on a command line |
| uv | `~/.local/bin/uv` | `curl -LsSf https://astral.sh/uv/install.sh \| env UV_NO_MODIFY_PATH=1 sh` (as user, no rc edits) |
| bun | `~/.bun/bin/bun` | `curl -fsSL https://bun.sh/install \| bash` (as user; must not edit `~/.zshrc`, which already holds the guarded bun lines) |
| lazygit | `command -v lazygit` | GitHub release asset for the arch (not in Ubuntu 24.04 apt) |
| lazydocker | `command -v lazydocker` | GitHub release asset for the arch |
| procs | `command -v procs` | GitHub release asset for the arch (not in apt) |

Third-party scripts are used unpinned (latest), relying on their own checksum verification where they have one. GitHub release assets: latest; verify the checksum when the release publishes one, otherwise fail loud only on download/extract errors.

Debian derivatives: third-party apt sources use `UBUNTU_CODENAME` from `/etc/os-release` when present (Mint, DGX OS), else `VERSION_CODENAME`. "Docker installed" means `command -v docker` succeeds (any source: docker-ce, docker.io, vendor runtime).

All verified to support Linux arm64: Claude Code, herdr, herdr core, opencode, powerlevel10k's gitstatusd (not needed, see shell). lazygit, lazydocker, procs arm64 assets: to verify during implementation.

### Shell

- Files: `shell/zsh/.zshrc` and `shell/zsh/themes/robbyrussell.zsh-theme` (from mydotfiles).
- oh-my-zsh: unattended install (`RUNZSH=no CHSH=no KEEP_ZSHRC=yes`) if `~/.oh-my-zsh` is missing. Plugins `zsh-autosuggestions` and `zsh-syntax-highlighting` cloned into `$ZSH_CUSTOM/plugins/` if missing.
- Theme: symlink `$ZSH_CUSTOM/themes/robbyrussell.zsh-theme` → repo file (custom themes override built-ins).
- `~/.zshrc`: symlink to the repo file, existing file backed up. After replacing, the installer prints the **names** (never values) of variables exported by the old file that the new one does not set, and tells the user to move them into `~/.config/exports/`.
- Login shell: if not zsh, `sudo chsh -s "$(command -v zsh)" "$USER"`.
- `.zshrc` cleanup on import:
  - drop the Powerlevel10k instant-prompt block (theme is robbyrussell);
  - add nvm init (`NVM_DIR`, `nvm.sh`, `bash_completion`) and `~/.opencode/bin` on PATH;
  - keep `load_exports` (secrets and per-machine values live in `~/.config/exports/*`);
  - keep the guarded bun and sdkman lines;
  - fix the broken commented line `...$PATHvim.opt.shitwidth`;
  - replace the hardcoded `/home/sramazzina/` paths (bun) with `$HOME`.
- Missing-export report: static parse of the old file (lines matching `^\s*export\s+NAME=`), never sourcing it. If the old `~/.zshrc` is a symlink, it is backed up as a symlink and its target is parsed the same way.

### Repo layout after the merge

```
install.sh              entry point (components, flags)
lib/ or install.d/      env and agents steps (builder's call)
packages/apt.txt
tools/<name>.sh, tools/install-nvim.sh
shell/zsh/.zshrc, shell/zsh/themes/robbyrussell.zsh-theme
(agents files unchanged: AGENTS.md, agents/, profiles/, languages/, hooks/, skills/, mcp/)
tests/
```

### Rename and migration steps

Done last, after the merged installer is verified on this machine, as the final task of the plan, executed by the main agent with the user's confirmation for each outward step (GitHub rename, archive). Moving the dev directory and the Claude project folder breaks the running session, so it is the last action of a session, followed by a handoff. Strings `agent-dotfiles` in README, docs and comments are updated to `dotfiles` where they name the repo; the anchor `~/.agent-dotfiles` and the backup dir `~/.agent-dotfiles-backups` keep their names.

1. Rename GitHub repo to `sramazzina/dotfiles` (GitHub redirects the old URL).
2. Update `origin` in the dev clone and in `~/.agent-dotfiles` on this machine; rename the dev directory to `.../dotfiles`.
3. Move this repo's Claude Code project folder (`~/.claude/projects/-home-sramazzina-work-sramazzina-agent-dotfiles` → `...-dotfiles`) so memory and history follow, and update the Serena project config if it stores the path.
4. Other machines: `git pull` keeps working through the redirect; the README tells to update `origin`.
5. After the merged installer is verified on this machine: copy nothing else from mydotfiles, archive `sramazzina/mydotfiles` on GitHub (user confirms the archive step at the time).

### Bootstrap on a fresh machine (README)

```
sudo apt-get install -y git
git clone https://github.com/sramazzina/dotfiles.git ~/.agent-dotfiles
~/.agent-dotfiles/install.sh
```

### Documentation

At the end, README.md documents everything: purpose (whole Linux work environment), fresh-machine bootstrap, components and flags (`--only`, `--check`, `--dry-run`, `--enable-dev`), supported platforms, package and tool lists and how to add one, shell setup and `~/.config/exports/`, alignment of an existing machine, and the existing agent sections. The README title and every mention that names the repo say `dotfiles`, not `agent-dotfiles` (anchor path excepted).

### Tests

Extend the bash suite. Existing agent tests keep their meaning: the test helper runs `install.sh --only agents` by default, so they never reach `env`. `env` steps are tested with a temporary `HOME` and PATH shims for `apt-get`, `sudo`, `curl`, `dpkg-query`, `uname`, `chsh`, recording calls instead of running them. Cover: platform gate (refuse non-apt / unknown arch), `--only agents` touches no env file, apt install only of missing packages, tool detect/skip, `.zshrc` link + backup + missing-export-names report (no values), idempotent second run, `--dry-run` changes nothing. Existing 109 tests stay green.

### Verification on real machines

1. This server (`sera01`, x86_64, Ubuntu 24.04): NOT aligned today (hand-made `.zshrc`, Node from both apt and nvm, missing tools). Order: `--check` (expect drift) → user moves secrets to `~/.config/exports/` → `install.sh` → `--check` reports aligned → new zsh login works.
2. The user's Mint PC.
3. The DGX Spark (arm64).
4. A fresh machine or VM if available (full bootstrap path).

## Left to the builder

- Internal file split of the installer (`lib/` vs `install.d/`) and helper names.
- Exact GitHub release asset names and URL resolution for lazygit, lazydocker, procs (with arm64 verified).
- Message wording and log format (match existing `changed:` / `unchanged:` / `backed-up:` style).

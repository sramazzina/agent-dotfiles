# dotfiles

One command configures a whole Linux work environment: system packages, third-party apt repositories, developer tools, the zsh shell, and the versioned configuration for coding agents (behavioral rules, skills, MCP servers). Cloned on every Linux machine and applied by `install.sh`.

`install.sh` has two components:

- `env`: apt packages, GitHub CLI and Docker repositories, tools, oh-my-zsh and `~/.zshrc`.
- `agents`: the agent configuration (Claude Code today). The content is organised agent-neutrally so opencode, pi or goose can be added later (see `agents/*/NOTES.md`).

Windows is out of scope (issue #35).

- Design (environment merge): [`docs/superpowers/specs/2026-12-03-dotfiles-merge-design.md`](docs/superpowers/specs/2026-12-03-dotfiles-merge-design.md)
- Design (agents): [`docs/superpowers/specs/2026-11-23-agent-dotfiles-design.md`](docs/superpowers/specs/2026-11-23-agent-dotfiles-design.md)
- Bootstrap handoff: [`HANDOFF-2026-11-23-bootstrap.md`](HANDOFF-2026-11-23-bootstrap.md)
- Verification results: [`docs/verification.md`](docs/verification.md)

## Bootstrap a fresh machine

```bash
sudo apt-get install -y git
git clone https://github.com/sramazzina/dotfiles.git ~/.dotfiles
~/.dotfiles/install.sh
```

The clone goes to `~/.dotfiles` on purpose. This path is the anchor: every project that enables the dev profile imports rules with `@~/.dotfiles/...` in its `CLAUDE.local.md`, and the hook path in `~/.claude/settings.json` points there. A clone in another location also works: the installer creates the anchor as a symlink to it. If `~/.dotfiles` already exists and is not this clone (for example another dotfiles repo), the installer moves it to `~/.dotfiles-backups/<timestamp>/` and prints `backed-up:`. Move it away first if you want to keep it in place.

During the run itself, `env` puts `~/.local/bin`, `~/.opencode/bin` and `~/.bun/bin` (and the bin directory of the nvm default Node) on `PATH`, so the tools it just installed are found by the later steps and by `agents`. For interactive use you still need a new login shell: the login shell is now zsh, and the repo `.zshrc` puts these directories on `PATH`. If the installer added you to the `docker` group, log out and in again.

Other machines that cloned the old `agent-dotfiles` URL keep working through the GitHub redirect. Update `origin` anyway:

```bash
git -C ~/.dotfiles remote set-url origin https://github.com/sramazzina/dotfiles.git
```

## Supported platforms

The `env` component targets Ubuntu 24.04-based systems: Ubuntu 24.04, Linux Mint 22, DGX OS 7. It needs `apt-get`, an `ID` or `ID_LIKE` of `debian` or `ubuntu` in `/etc/os-release`, and `x86_64` or `aarch64`. Older releases may lack packages (for example `eza` exists only in Ubuntu 24.04 or newer and Debian 13 or newer). The `universe` repository must be enabled; the installer enables it on Ubuntu-family systems with `add-apt-repository` (package `software-properties-common`, present on the desktop and server images of the target systems). On Debian proper the `apt_universe` item does not apply and is reported as `skipped`.

On any other platform `env` stops with `unsupported platform: ...` and exit code 2. In a default run `agents` then does not start. `--only agents` skips the gate and keeps working on any system.

## Components and flags

```
install.sh                           # env, then agents
install.sh --only agents             # agent configuration only (agent-only machines)
install.sh --only env
install.sh --dry-run                 # show what would change; combinable with --only
install.sh --check                   # read-only alignment report; combinable with --only
install.sh --enable-dev <dir> [--lang <lang>]...   # dev profile in one project
install.sh --help
```

- `--only agents|env` runs one component. `env` runs before `agents` because `agents` needs `claude`, `jq` and `gh`.
- `--dry-run` prints each action prefixed `DRY-RUN ` and changes nothing. An `env` step that a real run would apply prints `DRY-RUN would apply: <step>`.
- `--check` changes nothing and prints one line per item (see below).
- `--enable-dev` cannot be combined with `--only` or `--check`. `--lang` needs `--enable-dev`.
- Root work runs `sudo -v` lazily, just before the first step that needs root (a run with nothing to do as root never asks for a password). If sudo is unavailable, `env` fails loudly. The third-party user installers (Claude Code, herdr, hc, opencode, nvm, uv, bun, serena-agent) never run under sudo. `tools/install-nvim.sh` calls `sudo` by itself, so the neovim step may ask for the password separately.
- A failing `env` step is reported, the other `env` steps still run, then `agents` runs. Exit code 1 if anything failed.
- `GITHUB_TOKEN`, if set in the environment, is used for GitHub API calls (rate limit).

### Alignment check

`install.sh --check` compares the machine with the desired state, for both components: apt packages and repositories, tools, oh-my-zsh, `.zshrc` link, login shell, and the agent items (links, settings merge, MCP servers). It never prints secret values. Each item has one status:

| Status | Meaning |
|---|---|
| `ok` | matches the repo |
| `missing` | not installed or not linked (also: the package list is unreadable, there is no passwd entry for the user, or the key variable of an MCP server is unset) |
| `drift` | present but different (for example `~/.zshrc` is a regular file, the login shell exists but is not zsh, `universe` is disabled, settings keys differ from the fragment) |
| `skipped` | not applicable (for example `apt_universe` on Debian) or not attempted |

The last lines are `check: N ok, N missing, N drift, N skipped` and `aligned` or `not aligned`. Exit codes: `0` aligned, `1` not aligned, `2` platform refusal.

Apt `nodejs` next to nvm is reported as `drift` and never removed by the installer. Remove it by hand (`sudo apt-get remove nodejs npm`) to get `aligned`. For neovim, `--check` compares the installed version with the pinned one (`ok`, `drift` or `missing`; no network). In `--check` the settings merge counts each differing key once, and no backup is made.

### Align an existing machine

1. `./install.sh --check`: see what is missing or drifted.
2. Move secrets and per-machine exports out of the old `~/.zshrc` into `~/.config/exports/` (see Shell).
3. `./install.sh`.
4. `./install.sh --check`: expect `aligned`. Open a new login shell.

Re-running is safe and quiet: a run on an aligned machine prints only `unchanged:` lines and changes nothing (neovim is pinned, so it is `unchanged` while the installed version matches). A report-only drift (apt `nodejs` next to nvm) prints `unchanged: tool_nvm (drift: apt nodejs also installed)` and is not fixed.

### Migrate an existing machine to `~/.dotfiles`

Run these steps back to back:

0. `git -C ~/.agent-dotfiles pull`
1. `~/.agent-dotfiles/install.sh`: transitional state. It creates the `~/.dotfiles` link to the clone, both paths work, and the legacy anchor is reported as drift.
2. `~/.dotfiles/install.sh --enable-dev <project> --lang <lang>...` in each dev project. It rewrites `@~/.agent-dotfiles/` imports in `CLAUDE.local.md` to `@~/.dotfiles/` while both paths work, so project rules never stop loading.
3. `rm ~/.dotfiles`, then `mv ~/.agent-dotfiles ~/.dotfiles`. The `~/.dotfiles` created in step 1 is a link to the clone, and `mv` fails while it exists. Check with `[ -L ~/.dotfiles ]` first.
4. `~/.dotfiles/install.sh`: relinks `~/.claude/CLAUDE.md`, `~/.claude/profiles/dev.md`, the skills and `~/.zshrc` to the new real path. The legacy drift line disappears and `--check` shows `aligned`.

There are two short gaps. After step 0 the pulled files import `@~/.dotfiles/...`, which does not exist until step 1. After step 3 the links point to the old path until step 4. In both gaps the global rules and the guard hook do not load. Run the steps back to back. Start a new Claude session only after step 4, and open a new login shell because `~/.zshrc` was relinked. The installer never moves, deletes or relinks `~/.agent-dotfiles` itself.

## Packages

`packages/apt.txt` lists one package per line (comments allowed):

`git jq zip unzip python3 fzf zsh ncdu duf ripgrep fd-find bat ranger zoxide eza glances iotop lsof rsync curl`

Only the missing ones are installed, in one `apt-get install -y` (non-interactive). `unzip` is there because the bun installer needs it. After the install the installer links `~/.local/bin/bat` to `batcat` and `~/.local/bin/fd` to `fdfind` when the target exists and the link name is free. An existing `~/.local/bin/bat` or `fd` that is a regular file, or a link to something else, is never replaced.

To add a package: add a line to `packages/apt.txt` and run `install.sh`.

### Third-party apt repositories

- GitHub CLI (`gh`): official GitHub apt repo (Ubuntu's `gh` is old). Keyring in `/etc/apt/keyrings`, source in `/etc/apt/sources.list.d/`.
- Docker: installed only if `docker` is missing from `PATH`. Official Docker repo; packages `docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin`. The user is added to the `docker` group (log out and in again). An existing Docker is never touched.

On Mint and DGX OS the sources use `UBUNTU_CODENAME` from `/etc/os-release`.

## Tools

One file per tool in `tools/`. They are installed only when missing, except neovim, which is also reinstalled when its version differs from the pin. The third-party user installers run as the user and never under sudo; none edit shell rc files (the repo `.zshrc` has the needed lines). `tools/install-nvim.sh` is the exception: it uses `sudo` itself to install into the system.

| Tool | Detected by | Installed with |
|---|---|---|
| Claude Code | `~/.local/bin/claude` | official installer script |
| herdr | `~/.local/bin/herdr` | official installer script |
| herdr core (`hc`) | `~/.local/bin/herdr-core` | official installer script |
| opencode | `~/.opencode/bin/opencode` | official installer script (`--no-modify-path`) |
| uv | `~/.local/bin/uv` | official installer script (`UV_NO_MODIFY_PATH=1`) |
| serena | `~/.local/bin/serena` and `serena-hooks` | `uv tool install --python 3.13 --prerelease allow serena-agent` (right after uv; the `agents` component needs both commands) |
| bun | `~/.bun/bin/bun` | official installer script |
| nvm + Node LTS | `~/.nvm/nvm.sh` | official nvm script (latest release resolved at install time, `PROFILE=/dev/null`), then `nvm install --lts` |
| neovim | `nvim --version` equals the pinned version (`NVIM_VERSION` in `tools/neovim.sh`, now `0.12.7`) | `tools/install-nvim.sh -v <pinned> --remove-apt` (removes the apt package). Another version is reported as `drift` and fixed. To bump neovim, edit `NVIM_VERSION` in `tools/neovim.sh` |
| lazygit, lazydocker, procs | `~/.local/bin/<name>` or on `PATH` | GitHub release asset for the architecture, into `~/.local/bin`; checksum verified when the release publishes one |

Third-party scripts are used unpinned (latest) and rely on their own checksum checks.

To add a tool: create `tools/<name>.sh` that defines `tool_<name>_status` (prints `ok`, `missing`, `drift` or `skipped`, optionally followed by a detail) and `tool_<name>_apply` (`-` in the name becomes `_`), then add `<name>` to `ENV_TOOLS` in `lib/env.sh`. Optional marker function: `tool_<name>_report_only` (a `drift` is reported, never applied). GitHub release tools can use `gh_release_tool_apply` from `lib/github_release.sh`. `--check` and `--dry-run` reuse `_status`, so each item has one source of truth.

## Shell

- `shell/zsh/.zshrc` and `shell/zsh/themes/robbyrussell.zsh-theme` are the sources.
- oh-my-zsh is installed unattended if `~/.oh-my-zsh` is missing, with the plugins `zsh-autosuggestions` and `zsh-syntax-highlighting`. The theme is symlinked into `$ZSH_CUSTOM/themes/`.
- `~/.zshrc` becomes a symlink to the repo file. The old file is backed up under `~/.dotfiles-backups/<timestamp>/`. The installer then prints the names (never the values) of variables the old file exported and the new one does not set: `note: move to ~/.config/exports/: ...`. It parses the old file statically and never sources it.
- If the login shell is not zsh, the installer runs `sudo chsh -s "$(command -v zsh)" "$USER"` (`--check` reports `drift` for an existing user with another shell).
- The repo `.zshrc` puts `~/.local/bin` and `~/.opencode/bin` on `PATH`, initialises nvm, keeps the guarded bun and sdkman lines, and loads `~/.config/exports/` through `load_exports`.

Secrets and per-machine values (API keys, hosts) belong in `~/.config/exports/`, never in this repo. The installer does not manage the content of that directory.

## Rule layers

Rule numbers are global across all layer files, never renumbered; Rule 6 is retired.

| | Neutral | Claude-only |
|---|---|---|
| **Universal** (always on): `AGENTS.md`, `agents/claude/CLAUDE.md` | Rules 1, 3, 4, 5, 7, 10, 12; language and tone; documentation format; commit hygiene | Model routing; workflow skills (brainstorming, writing-plans) |
| **Development** (per-project opt-in): `profiles/dev.md`, `agents/claude/dev.md` | Rules 2, 8, 9, 11, 13, 14, 16; sprints, issues, tests; git and PR rules | Rule 15; subagent-driven plan execution; tools section (context7, Serena); Bash chaining rule |
| **Language**: `languages/<lang>.md` | Rule content, imported per project via `--enable-dev <dir> --lang <lang>` | None |

## Repo layout

```
AGENTS.md              neutral universal rules
profiles/dev.md        neutral development rules
languages/bash.md      language rules (imported per project)
languages/java.md      language rules (imported per project)
hooks/                 guard-irreversible.sh (PreToolUse hook for Bash)
skills/                skills (serena-query-project)
mcp/servers.json       neutral MCP manifest (secrets referenced by env-var name only)
agents/claude/         Claude entry files + settings.fragment.json
agents/{opencode,pi,goose}/NOTES.md   notes for future adapters
install.sh             entry point (components, flags)
lib/                   common.sh, env.sh, agents.sh, github_release.sh
packages/apt.txt       apt package list
tools/                 one file per tool (+ install-nvim.sh)
shell/zsh/             .zshrc and oh-my-zsh theme
tests/                 installer tests
docs/                  specs, plans, verification, handoffs
```

## Agents component

`./install.sh --only agents` runs only this part, on any system (no platform gate, nothing installed). Prerequisites: `jq` and `claude` (without them the settings and MCP steps are skipped and the run exits 1). Also checked and reported when missing: `git`, `gh`, `serena`, `serena-hooks`, `uvx`, `node`, `npx`. `claude` and `gh` should be logged in. A default run installs these through the `env` component first (`serena-agent` included, through uv). `--only agents` installs nothing and does not change `PATH`: the commands must already be on it.

```bash
export CONTEXT7_API_KEY=...        # needed only for the first context7 registration on a machine
./install.sh --only agents --dry-run    # review
./install.sh --only agents
```

What it does:

- Creates the anchor `~/.dotfiles` (symlink to the clone; if the clone is already there it is left as-is). All imports use this anchor.
- Symlinks `~/.claude/CLAUDE.md`, `~/.claude/profiles/dev.md`, and each skill into `~/.claude/skills/`. `~/.claude/skills/synced` is never touched.
- Merges `agents/claude/settings.fragment.json` into `~/.claude/settings.json` (a real, local file; a symlinked one is written through to its target). Enforced keys always win (`hooks` is replaced as a whole); seeded keys (`model: opus`, `effortLevel: medium`) are written only when absent. `permissions.deny|ask|allow` and `autoMode.soft_deny|allow|hard_deny|environment` are merged as a union with local entries. Any other local key is preserved.

  Enforced settings: `permissions.defaultMode: auto`, `env.CLAUDE_CODE_SUBAGENT_MODEL: sonnet`, the Serena and guard hooks, `statusLine` (ccstatusline), `idleCompaction: false`, `attribution` (empty commit and PR text, no session URL: the global Commit hygiene rule forbids attribution lines; object form works on older Claude Code), `enabledPlugins` (superpowers, playwright), `skillOverrides`, and the `autoMode` block (see the guard section). `language: italian` is also enforced; any local `voice` key is left untouched.
- Registers the MCP servers in `mcp/servers.json` at user scope via `claude mcp add`. An existing server with a different definition is reported as drift and never overwritten.
- Backs up anything it replaces (agent files and `~/.zshrc`) to `~/.dotfiles-backups/<YYYYmmdd-HHMMSS>[-N]/` (path preserved relative to `$HOME`). The directory is created only when something is backed up.

### Summary lines and exit codes

Every action prints one line; in `--dry-run` each line is prefixed `DRY-RUN ` and nothing is changed.

| Prefix | Meaning |
|---|---|
| `linked:` / `unchanged:` | symlink created / already correct; `unchanged:` also covers settings and ignore entries |
| `created:` / `appended:` | `--enable-dev`: `CLAUDE.local.md` created / import (or git exclude entry) appended |
| `backed-up:` | existing file moved (or, for settings.json, copied) to the backup dir |
| `changed: settings.<key>` / `seeded: settings.<key>` | enforced key changed / seeded key added; `changed: <item>` also marks an applied `env` step; `--enable-dev` prints `changed: <file> (legacy imports)` after rewriting old imports |
| `mcp-added:` / `mcp-ok:` / `drift:` | server registered / matches manifest / differs (left alone); `drift: legacy anchor ~/.agent-dotfiles (migrate to ~/.dotfiles)` reports the old anchor |
| `missing:` | prerequisite not found |
| `stale:` | link into this clone whose source is gone (reported, never deleted) |
| `skipped: <what>` | step not attempted (e.g. `skipped: mcp context7 (env CONTEXT7_API_KEY unset)`); `--enable-dev` may print `skipped: ignore (not a git repo)` and `skipped: dev-profile-check (run install.sh first)` |
| `failed: <what>` | hard failure (e.g. `failed: link <target>`, `failed: mcp (invalid manifest)`) |

Exit codes: `0` ok; `1` a `failed:` line, a missing `jq`/`claude`, a skipped MCP/settings step, or (with `--check`) a machine that is not aligned; `2` usage error (including `--enable-dev` with a missing or empty directory argument) or an `env` platform refusal.

### MCP and secrets

`CONTEXT7_API_KEY` must be exported for the first registration on a machine; the manifest references it by name only. Caveat: the value is passed to `claude mcp add -H` on the command line, so it is briefly visible in the process list (a CLI limitation); the installer never prints it. Servers already registered are only compared, never rewritten, so later runs do not need the variable.

## Enable the dev profile in a project

The universal rules apply everywhere automatically. The development layer is opt-in per project:

```bash
~/.dotfiles/install.sh --enable-dev /path/to/project [--lang <lang>]...    # --dry-run supported
```

This adds the line `@~/.claude/profiles/dev.md` to `<project>/CLAUDE.local.md` (created if absent, no-op if present) and, in a git repo, adds `CLAUDE.local.md` to the repo-local `.git/info/exclude` (not `.gitignore`, so no tracked file changes; skipped if already ignored). Each `--lang <lang>` (repeatable) then appends `@~/.dotfiles/languages/<lang>.md` after the dev import, once per language. An unknown language name prints `unknown language: <name>` and `available: ...`, exits 2 and writes nothing. `--lang` without `--enable-dev` is a usage error. Any `@~/.agent-dotfiles/` import already in `CLAUDE.local.md` is first rewritten to `@~/.dotfiles/` (duplicates dropped, logged as `changed: ... (legacy imports)`). It never commits. The first Claude session in the project shows a one-time external-import approval dialog: accept it (declining disables the import permanently for that project).

### New project on an installed server

Universal rules apply with no action. Run `~/.dotfiles/install.sh --enable-dev . [--lang <lang>]...` once in the project. If Claude detects a software project without the dev profile loaded, it says so at session start and offers to run that command, with `--lang` for each language that has a file in `languages/` (never for non-development work).

## Model routing

`agents/claude/CLAUDE.md` sets the routing, and `CLAUDE_CODE_SUBAGENT_MODEL=sonnet` is the fallback for skill-launched subagents:

- The main agent runs on Opus and acts only as architect, analyst, judge and orchestrator. It writes no production or test code inline.
- Sonnet subagents (`model: "sonnet"`) do development, code review and analysis, documentation research, codebase exploration, and reading and summarizing documents. For reviews, Sonnet reviews the code and Opus only judges the findings.
- Exception: the final whole-branch review (for example the subagent-driven-development final review) runs on an Opus reviewer subagent by default, unless you say otherwise. Per-task and scoped re-reviews stay on Sonnet.
- Escalation: when an operation seems to need a more capable model than the routing assigns, the agent asks you first (operation, model, reason). Without a yes it follows the routing. A standing approval counts as a yes.

## Voice dictation

The installer enforces only `language: italian`. It does not touch the `voice` setting.

`/voice` records audio on the machine that runs Claude Code. It works only for local sessions: enable it there with `/voice`, then hold Space to talk.

For sessions on remote servers, `/voice` cannot reach your microphone. Dictate on your local PC instead, with a system-wide speech-to-text tool that types into the active window (for example Handy or Speech Note on Linux).

## Irreversible-operations guard

Some commands cannot be undone once they run. The installer sets rules and a hook so that Claude Code never runs them without you. This applies in the main session and in subagents, whatever a project allows.

Refused (`deny`):
- `gh repo delete`
- force push to `main` or `master`

Prompt every time (`ask`):
- `gh pr merge`
- `gh release create | edit | delete | upload`
- `mvn deploy`, `./mvnw deploy`, `docker push`
- `gh workflow run`, `gh secret set | delete | remove`, `gh variable set | delete`
- `gh api` calls that change data (`-X` other than `GET`, or any `-f`, `-F`, `--field`, `--raw-field`, `--input`)

Push policy (spec `docs/superpowers/specs/2026-11-24-push-policy-design.md`):
- A push to a feature branch is free. A docs-only push to `main` is free (only `README.md`, `CLAUDE.md`, `CHANGELOG.md` or `docs/HANDOFF*.md` change, on a remote other than `upstream`).
- Any other push to `main`, `master` or the remote `upstream` needs your explicit request in auto mode. In other modes it prompts.
- A force push to `main` or `master`, and deleting them, are denied.
- In auto mode the hook gives no decision for protected pushes. The auto-mode classifier decides, using the `soft_deny` entry in the fragment's `autoMode` block.
- The fragment's `autoMode.allow` entry lets the classifier approve routine `gh` collaboration (create or edit PRs from a non-default branch, comment on PRs and issues, create or edit issues). `permissions.allow` alone does not override the classifier. Merging, closing or deleting, approving PRs, and protected pushes stay under the existing rules (`permissions.ask` for `gh pr merge`, the `soft_deny` push rule, the hook).
- The fragment sets `classifyAllShell: true`. Project `allow` lists no longer skip the classifier in auto mode.

The full policy is in section 4 of `docs/superpowers/specs/2026-11-24-irreversible-ops-guard-design.md`.

The rules live in `agents/claude/settings.fragment.json` and show in `/permissions`. The hook `hooks/guard-irreversible.sh` is the backstop. It also catches variants the rules miss, such as `git -C . push origin main`, `/usr/bin/git push origin main`, `bash -c '...'`, env-var prefixes and compound commands. The hook only adds friction. It never allows a command.

To run a refused command yourself, type it in the session with the `!` prefix, for example `! gh repo delete owner/name`.

Caveats:
- This guards against an agent's mistakes. It is not a security boundary and does not stop deliberate evasion.
- `install.sh` merges `permissions.deny`, `ask` and `allow` as a union with your own entries. If a later version of the policy drops a rule, the old entry stays in `~/.claude/settings.json`. Remove it by hand. `autoMode.soft_deny` (and `allow`, `hard_deny`, `environment` if the fragment defines them) merge the same way.
- Manual upgrade step 1: remove the old `Bash(git push *)` entry from `permissions.ask` in `~/.claude/settings.json` (spec section 5.2).
- Manual upgrade step 2: review the stale `autoMode` block left by an earlier manual setup and remove it with your approval (spec section 5.4).

## Language rules

`languages/<lang>.md` hold the language rules (no frontmatter, neutral wording). A project imports them at session start: `--enable-dev <dir> --lang <lang>` appends `@~/.dotfiles/languages/<lang>.md` to its `CLAUDE.local.md`, after the dev import.

Why an import and not path-scoped rules: a path-scoped rule loads only when Claude reads, writes or edits a matching file, and the dev profile routes code access through Serena. The guidance would be absent at the start of the session. This closes issue #2.

To add a language, add one file `languages/<lang>.md` with no frontmatter and neutral wording. The name must match `^[A-Za-z0-9_-]+$`. No installer change is needed.

Upgrade from the old layout: `install.sh` no longer links `rules/`, and never deletes links. A leftover `~/.claude/rules/java.md` is reported as `stale:`. Remove it by hand, then re-run `--enable-dev <dir> --lang java` for each Java project.

## Project convention for shared repos

`AGENTS.md` is the main project file; `CLAUDE.md` contains just `@AGENTS.md`. The personal dev profile goes in the git-excluded `CLAUDE.local.md` (via `--enable-dev`), never in shared files.

## Editing rules

Edit the files in this repo and commit. Symlinks mean changes are live without re-running `install.sh`. Re-run it after a pull that changes paths (like the `~/.dotfiles` rename), after adding new skill files (new links) or changing `settings.fragment.json` or `mcp/servers.json`. For these agent-only edits run `./install.sh --only agents`: a default run also runs `env`. New language files need no re-run: projects import them by path.

## Never versioned

`~/.claude.json` (MCP registrations live there; secrets included), `~/.claude/settings.json` (local file with local keys such as `autoMode`), `CLAUDE.local.md` files, API keys, and `~/.dotfiles-backups/`.

## Migration of existing projects

Cleaning up per-project instruction files that duplicate these rules is not part of the install: see issue #1.

## Tests

```bash
bash tests/run.sh
```

Runs the installer against a temporary `HOME` with a stub `claude`; no real configuration is touched.

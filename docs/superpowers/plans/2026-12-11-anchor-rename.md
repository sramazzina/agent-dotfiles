# Anchor rename `~/.agent-dotfiles` → `~/.dotfiles` Implementation Plan

> **For agentic workers:** REQUIRED SUB-SKILL: Use superpowers:subagent-driven-development (recommended) or superpowers:executing-plans to implement this plan task-by-task. Steps use checkbox (`- [ ]`) syntax for tracking.

**Goal:** Make `~/.dotfiles` the only installer anchor, report a leftover `~/.agent-dotfiles` as drift, and let `--enable-dev` rewrite legacy project imports.

**Architecture:** Pure rename of the anchor and backup paths in `lib/`, layers, settings fragment, tests and README; one new report-only check in the agents component; one rewrite step in `enable_dev` before the imports are added.

**Tech Stack:** Bash, jq, plain-bash test suite (`bash tests/run.sh`), shellcheck.

**Spec:** `docs/superpowers/specs/2026-12-11-anchor-rename-design.md`

## Global Constraints

- New anchor: `~/.dotfiles` (`$HOME/.dotfiles` in code). New backup root: `$HOME/.dotfiles-backups/<ts>`. Test knob `AGENT_DOTFILES_TS` → `DOTFILES_TS`.
- Legacy path `~/.agent-dotfiles` is never created, moved, deleted, relinked or backed up by the installer.
- Legacy report line, exact text: `drift: legacy anchor $HOME/.agent-dotfiles (migrate to ~/.dotfiles)`.
- Legacy import rewrite: prefix `@~/.agent-dotfiles/` → `@~/.dotfiles/`; log line `changed: <file> (legacy imports)`.
- Historical files are NOT edited: `docs/superpowers/specs/*` and `docs/superpowers/plans/*` dated before 2026-12-11, `docs/HANDOFF-*` (handoffs are updated on `main` after merge), root `HANDOFF-2026-11-23-bootstrap.md`, `docs/verification.md` (historical fixture name), README line 13 (link to a historical spec filename).
- Every changed Bash file passes `shellcheck` with no new warnings (21 pre-existing on `main`).

## Review Focus

1. New machine, clone is a real directory at `~/.dotfiles`: `unchanged: $HOME/.dotfiles`, never backed up, `--check` has no line mentioning `agent-dotfiles`.
2. Unmigrated machine, clone is a real directory at `~/.agent-dotfiles`, installer run from there: `~/.dotfiles` becomes a symlink to the clone, the legacy drift line is printed, `~/.agent-dotfiles` is still a real directory with its content.
3. `~/.agent-dotfiles` is a dangling symlink (left after an `mv` of the target): still reported as drift (test with `-e || -L`), not removed.
4. `CLAUDE.local.md` holding both the legacy and the new form of the same import: after `--enable-dev`, exactly one copy of that line; unrelated lines kept in order.
5. `--enable-dev --dry-run` on a file with legacy imports: logs `DRY-RUN changed: …`, file content byte-identical afterwards.

---

### Task 1: Rename anchor and backup root; report legacy anchor

**Files:**
- Modify: `lib/common.sh:4-6` (knob, backup root), `lib/common.sh:111` (comment)
- Modify: `lib/agents.sh:24` (`link_all` anchor), `lib/agents.sh:250` (language import prefix), `agents_main`
- Modify: `agents/claude/CLAUDE.md:1,16`, `agents/claude/dev.md:1`, `agents/claude/settings.fragment.json:64`, `agents/goose/NOTES.md:12`, `install.sh:2` (header comment: "dotfiles installer")
- Modify: `README.md` lines 21, 22, 25, 32, 127, 176, 182, 211, 218, 274, 292 (replace the anchor and backup paths; line 25 says the clone and the anchor are `~/.dotfiles`; remove the sentence that the anchor and backup dir keep the old names)
- Test: `tests/test_install_links.sh`, `tests/test_check.sh`, `tests/test_env_apt.sh`, `tests/test_env_shell.sh`, `tests/test_env_tools.sh`, `tests/test_install_settings.sh`, `tests/test_orchestration.sh`, `tests/test_rules.sh`, `tests/test_enable_dev.sh` (only `LANG_JAVA` at line 112 in this task)

**Interfaces:**
- Produces: `check_legacy_anchor()` in `lib/agents.sh`, no arguments, called by `agents_main` right after `link_all`. Logs the exact legacy line from Global Constraints via `log` when `[ -e "$HOME/.agent-dotfiles" ] || [ -L "$HOME/.agent-dotfiles" ]`; silent otherwise. `drift:` is already counted by `count_log_line`.

- [ ] **Step 1: Update existing tests to the new names**

Mechanical: every `$HOME/.agent-dotfiles` → `$HOME/.dotfiles`, `.agent-dotfiles-backups` → `.dotfiles-backups`, `AGENT_DOTFILES_TS` → `DOTFILES_TS`, `~/.agent-dotfiles/` → `~/.dotfiles/` in the files listed above (`test_rules.sh:35` sed pattern included).

- [ ] **Step 2: Add the new tests in `tests/test_install_links.sh`**

```bash
test_clone_at_dotfiles_has_no_legacy_trace() {   # Review Focus 1
  # real clone copy at ~/.dotfiles, as the existing real-dir test does (lines 113-123)
  # run "$HOME/.dotfiles/install.sh" --only agents, then --check --only agents
  assert_contains "$OUT" "unchanged: $HOME/.dotfiles" "anchor"
  [ ! -e "$HOME/.dotfiles-backups" ] || fail "repo was backed up"
  case "$CHECK_OUT" in *agent-dotfiles*) fail "check mentions legacy name" ;; esac
}
test_legacy_real_dir_reported_not_touched() {    # Review Focus 2
  # real clone copy at ~/.agent-dotfiles, run "$HOME/.agent-dotfiles/install.sh" --only agents
  assert_symlink_to "$HOME/.dotfiles" "$HOME/.agent-dotfiles"
  assert_contains "$OUT" "drift: legacy anchor $HOME/.agent-dotfiles (migrate to ~/.dotfiles)" "legacy"
  [ -d "$HOME/.agent-dotfiles" ] && [ ! -L "$HOME/.agent-dotfiles" ] || fail "legacy dir touched"
  [ -f "$HOME/.agent-dotfiles/install.sh" ] || fail "legacy content lost"
}
test_legacy_dangling_link_reported() {           # Review Focus 3
  ln -s "$TEST_HOME/gone" "$HOME/.agent-dotfiles"
  run_install --only agents
  assert_contains "$OUT" "drift: legacy anchor $HOME/.agent-dotfiles (migrate to ~/.dotfiles)" "legacy"
  [ -L "$HOME/.agent-dotfiles" ] || fail "dangling link removed"
}
test_check_counts_legacy_anchor_as_drift() {
  mkdir "$HOME/.agent-dotfiles"; run_install --only agents
  run_install --check --only agents
  assert_eq 1 "$RC" "not aligned"
  assert_contains "$OUT" "drift: legacy anchor" "reported in check"
}
```

`assert_symlink_to "$HOME/.dotfiles" "$HOME/.agent-dotfiles"` must match what `link_to` writes (`REPO_ROOT` is `pwd -P` of the clone); adjust the expected value to the resolved clone path if they differ.

- [ ] **Step 3: Run the suite, expect failures**

Run: `bash tests/run.sh`
Expected: FAIL on the renamed assertions and the four new tests.

- [ ] **Step 4: Implement the renames and `check_legacy_anchor` in `lib/agents.sh`**

- [ ] **Step 5: Run the suite and shellcheck**

Run: `bash tests/run.sh` → all PASS (217 + 4).
Run: `shellcheck install.sh lib/*.sh tests/*.sh` → no warnings beyond the 21 on `main`.
Run: `git grep -n 'agent-dotfiles' -- lib install.sh agents tests README.md` → only README line 13 and the legacy-path references introduced by this task (the legacy line, `check_legacy_anchor`, the new tests).

- [ ] **Step 6: Commit**

```bash
git add lib install.sh agents README.md tests
git commit -m "feat(install): rename anchor to ~/.dotfiles, report legacy ~/.agent-dotfiles"
```

---

### Task 2: `--enable-dev` rewrites legacy imports; README migration

**Files:**
- Modify: `lib/agents.sh` (`enable_dev`, new helper)
- Modify: `README.md` (new subsection "Migrate an existing machine to `~/.dotfiles`" after "Align an existing machine"; one sentence in "Enable the dev profile in a project" about the rewrite)
- Test: `tests/test_enable_dev.sh`

**Interfaces:**
- Consumes: `log`, `DRY_RUN`, `FAILED` (existing).
- Produces: `rewrite_legacy_imports <file>` in `lib/agents.sh`. No-op (no log) when the file is absent or has no line starting with `@~/.agent-dotfiles/`. Otherwise replaces that prefix with `@~/.dotfiles/` on lines that start with it, drops any line that becomes identical to an earlier line, keeps every other line and its order, writes through a temp file + `mv` (only when `DRY_RUN=0`), logs `changed: <file> (legacy imports)`; on write failure logs `failed: <file> (rewrite)` and sets `FAILED=1`. `enable_dev` calls it on `$dir/CLAUDE.local.md` before the first `add_import`.

- [ ] **Step 1: Write the failing tests in `tests/test_enable_dev.sh`**

```bash
test_enable_dev_rewrites_legacy_imports() {
  printf '%s\n' '@~/.claude/profiles/dev.md' '@~/.agent-dotfiles/languages/java.md' 'note' > "$P/CLAUDE.local.md"
  run_install --enable-dev "$P" --lang java
  assert_eq $'@~/.claude/profiles/dev.md\n@~/.dotfiles/languages/java.md\nnote' "$(cat "$P/CLAUDE.local.md")" "rewritten in place"
  assert_contains "$OUT" "changed: $P/CLAUDE.local.md (legacy imports)" "logged"
}
test_enable_dev_legacy_and_new_no_duplicate() {  # Review Focus 4
  printf '%s\n' '@~/.agent-dotfiles/languages/java.md' 'keep' '@~/.dotfiles/languages/java.md' > "$P/CLAUDE.local.md"
  run_install --enable-dev "$P"
  assert_eq 1 "$(grep -cxF '@~/.dotfiles/languages/java.md' "$P/CLAUDE.local.md")" "one copy"
  grep -qxF 'keep' "$P/CLAUDE.local.md" || fail "unrelated line lost"
}
test_enable_dev_dry_run_keeps_legacy_file() {    # Review Focus 5
  printf '%s\n' '@~/.agent-dotfiles/languages/java.md' > "$P/CLAUDE.local.md"
  before="$(cat "$P/CLAUDE.local.md")"
  run_install --enable-dev "$P" --dry-run
  assert_eq "$before" "$(cat "$P/CLAUDE.local.md")" "unchanged on disk"
  assert_contains "$OUT" "DRY-RUN changed: $P/CLAUDE.local.md (legacy imports)" "logged"
}
test_enable_dev_rerun_after_rewrite_is_quiet() {
  printf '%s\n' '@~/.agent-dotfiles/languages/java.md' > "$P/CLAUDE.local.md"
  run_install --enable-dev "$P" --lang java; run_install --enable-dev "$P" --lang java
  case "$OUT" in *"changed: "*) fail "second run rewrote again" ;; esac
}
```

Use the project-dir setup the existing tests in this file use (`$P` above stands for it).

- [ ] **Step 2: Run, expect the four new tests to fail**

Run: `bash tests/run.sh` → FAIL on the four new tests only.

- [ ] **Step 3: Implement `rewrite_legacy_imports` and call it from `enable_dev`**

- [ ] **Step 4: Write the README changes**

Migration subsection, three numbered steps run back to back: `mv ~/.agent-dotfiles ~/.dotfiles`; `~/.dotfiles/install.sh` (updates `~/.claude/CLAUDE.md`, the hook, the `~/.zshrc` link; legacy drift disappears); `~/.dotfiles/install.sh --enable-dev <project> --lang …` in each dev project. State that between step 1 and step 3 the imports of projects not yet rewritten do not load, and that running the new `install.sh` before the `mv` is a safe transitional state (both paths work, legacy drift reported).

- [ ] **Step 5: Run the suite and shellcheck**

Run: `bash tests/run.sh` → all PASS (221 + 4).
Run: `shellcheck lib/agents.sh tests/test_enable_dev.sh` → no new warnings.

- [ ] **Step 6: Commit**

```bash
git add lib/agents.sh tests/test_enable_dev.sh README.md
git commit -m "feat(enable-dev): rewrite legacy ~/.agent-dotfiles imports"
```

---

## After merge (controller, on `main`, not part of the PR)

- Update `docs/HANDOFF-2026-11-25-other-servers.md` (step 1 includes the README migration) and `docs/HANDOFF-2026-11-25-migration.md`.
- Migrate sera01 with the README procedure; re-run `--enable-dev` in each dev project listed in the handoff.

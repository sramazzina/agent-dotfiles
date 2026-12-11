source "$(dirname "${BASH_SOURCE[0]}")/lib_env.sh"

# Update check of the git components: the dotfiles checkout (with the re-exec after a pull), oh-my-zsh and
# the zsh plugins. Real git on throwaway repos under $TEST_HOME: a bare "origin" and clones; no network.

# git_ready: upd_ready with the real git (not the shim) and a dotfiles clone in $CLONE that
# install.sh runs from. $ORIGIN is its bare origin, $PUSHER a second clone used to add upstream commits.
git_ready() {
  upd_ready
  rm -f "$TEST_HOME/bin/git"
  export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
  export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
  local seed="$TEST_HOME/seed"
  mkdir -p "$seed"
  (cd "$REPO_ROOT" && git ls-files -z | tar --null --ignore-failed-read -T - -cf - 2>/dev/null) | tar -xf - -C "$seed"
  git -C "$seed" init -q -b main
  git -C "$seed" add -A
  git -C "$seed" commit -q -m seed
  ORIGIN="$TEST_HOME/origin.git"; CLONE="$TEST_HOME/clone"; PUSHER="$TEST_HOME/pusher"
  git clone -q --bare "$seed" "$ORIGIN"
  git clone -q "$ORIGIN" "$CLONE"
  git clone -q "$ORIGIN" "$PUSHER"
  export UPD_INSTALL="$CLONE/install.sh"
}

# push_commits <clone> <n> [<file>]: n commits on the upstream of <clone>'s origin, made from <clone>.
push_commits() {
  local dir="$1" n="$2" file="${3:-upstream.txt}" i
  for i in $(seq "$n"); do
    echo "$i" >> "$dir/$file"
    git -C "$dir" add -A
    git -C "$dir" commit -q -m "upstream $i"
  done
  git -C "$dir" push -q origin HEAD
}

# git_pair <dest>: a bare origin plus a clone in <dest> (with an oh-my-zsh.sh file); the pusher clone is <dest>.pusher.
git_pair() {
  local dest="$1" seed="$1.seed"
  mkdir -p "$seed"; echo x > "$seed/oh-my-zsh.sh"
  git -C "$seed" init -q -b main; git -C "$seed" add -A; git -C "$seed" commit -q -m seed
  git clone -q --bare "$seed" "$dest.git"
  git clone -q "$dest.git" "$dest"
  git clone -q "$dest.git" "$dest.pusher"
}

test_dotfiles_behind_listed_first() {
  git_ready
  push_commits "$PUSHER" 3
  run_upd --check-updates
  assert_eq 0 "$RC" "rc: $OUT"
  assert_eq "item dotfiles 3 commits" "$(head -n 1 "$CACHE/updates")" "first updates line"
  assert_contains "$OUT" "outdated: dotfiles (3 commits)" "summary"
}

test_dotfiles_skip_local_changes() {
  git_ready
  push_commits "$PUSHER" 1
  echo dirty >> "$CLONE/README.md"
  local head; head="$(git -C "$CLONE" rev-parse HEAD)"
  run_upd --check-updates
  assert_contains "$OUT" "skipped: dotfiles (local changes)" "check-updates"
  assert_not_contains "$(cat "$CACHE/updates")" "dotfiles" "a skip is not cached"
  run_upd --upgrade
  assert_contains "$OUT" "skipped: dotfiles (local changes)" "upgrade"
  assert_eq "$head" "$(git -C "$CLONE" rev-parse HEAD)" "HEAD unchanged"
}

test_dotfiles_skip_not_main() {
  git_ready
  git -C "$CLONE" checkout -q -b wip
  push_commits "$PUSHER" 1
  local head; head="$(git -C "$CLONE" rev-parse HEAD)"
  run_upd --upgrade
  assert_contains "$OUT" "skipped: dotfiles (not on main)" "upgrade"
  assert_eq "$head" "$(git -C "$CLONE" rev-parse HEAD)" "HEAD unchanged"
  assert_eq wip "$(git -C "$CLONE" rev-parse --abbrev-ref HEAD)" "branch unchanged"
}

test_dotfiles_skip_diverged() {
  git_ready
  push_commits "$PUSHER" 1
  echo local >> "$CLONE/local.txt"
  git -C "$CLONE" add -A; git -C "$CLONE" commit -q -m local
  local head; head="$(git -C "$CLONE" rev-parse HEAD)"
  run_upd --check-updates
  assert_contains "$OUT" "skipped: dotfiles (diverged from origin/main)" "check-updates"
  run_upd --upgrade
  assert_contains "$OUT" "skipped: dotfiles (diverged from origin/main)" "upgrade"
  assert_eq "$head" "$(git -C "$CLONE" rev-parse HEAD)" "local commit is still HEAD"
  assert_eq 0 "$(git -C "$CLONE" rev-list --merges --count HEAD)" "no merge commit"
}

# The upstream commit adds REEXEC-MARK to install.sh: it prints only when the new install.sh runs.
mark_install() {
  sed -i 's/^main "\$@"$/echo REEXEC-MARK\nmain "$@"/' "$PUSHER/install.sh"
  git -C "$PUSHER" add -A; git -C "$PUSHER" commit -q -m "mark install.sh"; git -C "$PUSHER" push -q origin HEAD
}

test_upgrade_reexecs_once_after_pull() {
  git_ready
  mark_install
  run_upd --upgrade
  # rc is not checked: the normal install after the re-exec tries the missing tools, which have no fixtures
  assert_eq 1 "$(printf '%s\n' "$OUT" | grep -c '^REEXEC-MARK$')" "new install.sh ran exactly once"
  assert_eq "$(git -C "$CLONE" rev-parse '@{u}')" "$(git -C "$CLONE" rev-parse HEAD)" "pulled"
}

test_upgrade_reexec_runs_normal_install_first() {
  git_ready
  mark_install
  shim_bin lazygit "version=0.44.1"
  upd_lazygit v0.45.0
  run_upd --upgrade
  # rc is not checked: lazydocker and procs have no release fixture here
  local first_unchanged first_upgraded
  first_unchanged="$(printf '%s\n' "$OUT" | grep -n '^unchanged:' | head -n 1 | cut -d: -f1)"
  first_upgraded="$(printf '%s\n' "$OUT" | grep -n '^upgraded:' | head -n 1 | cut -d: -f1)"
  [ -n "$first_unchanged" ] || fail "no 'unchanged:' line (normal install did not run): $OUT"
  [ -n "$first_upgraded" ] || fail "no 'upgraded:' line: $OUT"
  [ "$first_unchanged" -lt "$first_upgraded" ] || fail "normal install must come before the upgrades: $OUT"
}

test_omz_and_plugin_behind_upgraded() {
  git_ready
  rm -rf "$HOME/.oh-my-zsh"
  git_pair "$HOME/.oh-my-zsh"
  local plugins="$HOME/.oh-my-zsh/custom/plugins"
  mkdir -p "$plugins"
  git_pair "$plugins/zsh-autosuggestions"
  git_pair "$plugins/zsh-syntax-highlighting"
  push_commits "$HOME/.oh-my-zsh.pusher" 1
  push_commits "$plugins/zsh-autosuggestions.pusher" 2
  run_upd --check-updates
  assert_contains "$(cat "$CACHE/updates")" "item oh_my_zsh 1 commits" "omz listed"
  assert_contains "$(cat "$CACHE/updates")" "item zsh_plugins zsh-autosuggestions 2 commits" "plugin listed"
  assert_not_contains "$(cat "$CACHE/updates")" "zsh-syntax-highlighting" "current plugin not listed"
  run_upd --upgrade
  assert_eq 0 "$RC" "rc: $OUT"
  local d
  for d in "$HOME/.oh-my-zsh" "$plugins/zsh-autosuggestions"; do
    assert_eq "$(git -C "$d" rev-parse '@{u}')" "$(git -C "$d" rev-parse HEAD)" "HEAD of $d"
  done
}

test_git_behind_fetch_has_low_speed_limit() {
  upd_ready
  : > "$TEST_HOME/calls.log"
  # the git shim logs its argv and prints nothing: the count is empty, i.e. 0
  (source "$REPO_ROOT/lib/common.sh"; source "$REPO_ROOT/lib/env.sh"; PATH="$TEST_HOME/bin:$PATH" git_behind /nonexistent >/dev/null)
  local fetch; fetch="$(grep -- ' fetch ' "$TEST_HOME/calls.log")"
  assert_contains "$fetch" "http.lowSpeedLimit=1000" "low speed limit"
  assert_contains "$fetch" "http.lowSpeedTime=30" "low speed time"
}

test_omz_diverged_skipped_not_listed_not_pulled() {
  git_ready
  rm -rf "$HOME/.oh-my-zsh"
  git_pair "$HOME/.oh-my-zsh"
  push_commits "$HOME/.oh-my-zsh.pusher" 1
  echo local >> "$HOME/.oh-my-zsh/local.txt"
  git -C "$HOME/.oh-my-zsh" add -A; git -C "$HOME/.oh-my-zsh" commit -q -m local
  local head; head="$(git -C "$HOME/.oh-my-zsh" rev-parse HEAD)"
  run_upd --check-updates
  assert_contains "$OUT" "skipped: oh_my_zsh (diverged)" "check-updates"
  assert_not_contains "$(cat "$CACHE/updates")" "oh_my_zsh" "a skip is not cached"
  run_upd --upgrade
  assert_contains "$OUT" "skipped: oh_my_zsh (diverged)" "upgrade"
  assert_eq "$head" "$(git -C "$HOME/.oh-my-zsh" rev-parse HEAD)" "local commit is still HEAD"
}

test_plugin_diverged_skipped_not_pulled() {
  git_ready
  rm -rf "$HOME/.oh-my-zsh"
  git_pair "$HOME/.oh-my-zsh"
  local plugins="$HOME/.oh-my-zsh/custom/plugins" p="$HOME/.oh-my-zsh/custom/plugins/zsh-autosuggestions"
  mkdir -p "$plugins"
  git_pair "$p"
  git_pair "$plugins/zsh-syntax-highlighting"
  push_commits "$p.pusher" 1
  echo local >> "$p/local.txt"
  git -C "$p" add -A; git -C "$p" commit -q -m local
  local head; head="$(git -C "$p" rev-parse HEAD)"
  run_upd --check-updates
  assert_contains "$OUT" "skipped: zsh_plugins (diverged (zsh-autosuggestions))" "check-updates"
  assert_not_contains "$(cat "$CACHE/updates")" "zsh_plugins" "a skip is not cached"
  run_upd --upgrade
  assert_eq "$head" "$(git -C "$p" rev-parse HEAD)" "local commit is still HEAD"
}

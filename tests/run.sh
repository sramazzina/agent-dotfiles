#!/usr/bin/env bash
# Runs every test_* function of every tests/test_*.sh, each in a subshell.
set -u
cd "$(dirname "$0")/.."
source tests/lib.sh
failed=0
# Guard: no test may modify the repo's shell files (env tests link ~/.zshrc to them).
guard() { sha256sum shell/zsh/.zshrc shell/zsh/themes/robbyrussell.zsh-theme 2>/dev/null; }
guard_ref="$(guard)"
log="$(mktemp)"
for f in tests/test_*.sh; do
  [ -e "$f" ] || continue
  tests="$(bash -c "source '$f'; declare -F" 2>/dev/null | awk '{print $3}' | grep '^test_' || true)"
  if [ -z "$tests" ]; then echo "FAIL $f (no test_* functions; failed to source?)"; failed=1; continue; fi
  for t in $tests; do
    # not in an if-condition: errexit must stay active inside the subshell
    ( unset TEST_HOME; set -euo pipefail; source tests/lib.sh; source "$f"; trap teardown_home EXIT; "$t" ) >"$log" 2>&1
    rc=$?
    if [ "$(guard)" != "$guard_ref" ]; then
      echo "FAIL $t (modified the repo shell files; restore them with git checkout)"; failed=1; guard_ref="$(guard)"
    fi
    if [ "$rc" -eq 0 ]; then
      echo "PASS $t"
    else
      echo "FAIL $t"; sed 's/^/    /' "$log"; failed=1
    fi
  done
done
rm -f "$log"
exit $failed

# Tool: nvm + Node LTS. Sourced by lib/env.sh. Never runs under sudo.
# Installer: official nvm install script (https://github.com/nvm-sh/nvm) of the latest release tag,
# resolved at apply time (gh_latest_tag).
# PROFILE=/dev/null makes the script skip every shell rc edit (documented in the nvm README); the
# repo .zshrc already carries the nvm init.

# ok: nvm.sh exists and an LTS line shows a full installed version ("lts/iron -> v20.18.0"; not-installed
# lines end in "(-> N/A)"). No network. drift: nvm is ok but the apt nodejs package is installed too
# (report only: tool_nvm_report_only tells env_step not to "fix" it; the apt package is not removed).
tool_nvm_status() {
  [ -r "$HOME/.nvm/nvm.sh" ] || { echo missing; return 0; }
  if ! NVM_DIR="$HOME/.nvm" bash -c '. "$NVM_DIR/nvm.sh" >/dev/null 2>&1; nvm ls --no-colors "lts/*"' 2>/dev/null \
    | grep -E -- '-> v[0-9]+\.[0-9]+\.[0-9]+' | grep -qv 'N/A'; then
    echo missing
    return 0
  fi
  if dpkg-query -W -f='${Status}' nodejs 2>/dev/null | grep -q 'install ok installed'; then
    echo "drift apt nodejs also installed"
  else
    echo ok
  fi
}

tool_nvm_report_only() { :; }

tool_nvm_apply() {
  local tag
  tag="$(gh_latest_tag nvm-sh/nvm)" || return 1
  ( set -o pipefail; curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$tag/install.sh" | PROFILE=/dev/null bash ) || return 1
  NVM_DIR="$HOME/.nvm" bash -c '. "$NVM_DIR/nvm.sh" && nvm install --lts'
}

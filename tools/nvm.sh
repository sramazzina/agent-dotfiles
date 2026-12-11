# Tool: nvm + Node LTS. Sourced by lib/env.sh. Never runs under sudo.
# Installer: official nvm install script (https://github.com/nvm-sh/nvm) of the latest release tag,
# resolved at apply time (gh_latest_tag).
# PROFILE=/dev/null makes the script skip every shell rc edit (documented in the nvm README); the
# repo .zshrc already carries the nvm init.

# ok: nvm.sh exists and `nvm version "lts/*"` prints a full installed version ("v20.18.0"; when no LTS
# is installed nvm prints "N/A" and exits 3). No network. drift: nvm is ok but the apt nodejs package is
# installed too (report only: tool_nvm_report_only tells env_step not to "fix" it; the apt package is
# not removed).
tool_nvm_status() {
  [ -r "$HOME/.nvm/nvm.sh" ] || { echo missing; return 0; }
  if ! NVM_DIR="$HOME/.nvm" bash -c '. "$NVM_DIR/nvm.sh" >/dev/null 2>&1; nvm version "lts/*"' 2>/dev/null \
    | grep -qE '^v[0-9]+\.[0-9]+\.[0-9]+$'; then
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
  # The installer installs to $NVM_DIR, else $XDG_CONFIG_HOME/nvm, else ~/.nvm: pin it to ~/.nvm (what status checks).
  # It also refuses a non-default NVM_DIR that does not exist, so create ~/.nvm first.
  mkdir -p "$HOME/.nvm" || return 1
  ( set -o pipefail; curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/$tag/install.sh" | NVM_DIR="$HOME/.nvm" PROFILE=/dev/null bash ) || return 1
  NVM_DIR="$HOME/.nvm" bash -c '. "$NVM_DIR/nvm.sh" && nvm install --lts'
}

# Dotfiles update check for interactive zsh shells. Sourced from .zshrc (see the line before the SDKMAN block).
#
# Once per interval (default 1 day) it starts `install.sh --check-updates` in the background and prints
# nothing. When that check left updates in the cache, the next interactive shell lists them and asks
# `Update now? [Y/n]`; yes runs `install.sh --upgrade` in the foreground.
#
# Environment knobs:
#   DOTFILES_UPDATE=off      do nothing
#   DOTFILES_UPDATE_DAYS     check interval in days (default 1)
#   DOTFILES_UPDATE_TIMEOUT  seconds to wait for the answer (default 30)
#   DOTFILES_INSTALL         installer path (default: install.sh two directories above this file)
#   DOTFILES_UPDATE_TTY=1    TESTS ONLY: behave as if the shell were interactive with a terminal

# Resolved at source time: inside a function %x would name the function, not this file.
typeset -g _dotfiles_update_default_install="${${(%):-%x}:A:h:h:h}/install.sh"

dotfiles_update_check() {
  emulate -L zsh
  [[ "${DOTFILES_UPDATE:-}" == off ]] && return 0
  if [[ "${DOTFILES_UPDATE_TTY:-}" != 1 ]]; then
    [[ -o interactive && -t 0 && -t 1 ]] || return 0
  fi

  zmodload zsh/system zsh/datetime 2>/dev/null || return 0
  local install="${DOTFILES_INSTALL:-$_dotfiles_update_default_install}"
  local cache="${XDG_CACHE_HOME:-$HOME/.cache}/dotfiles"
  local updates="$cache/updates" last_file="$cache/last-check"
  local -a lines items notes
  local line id detail reply last lockfd _discard

  if [[ -s "$updates" ]]; then
    # One prompt at a time across shells. The lock is held only while this function runs (the always block
    # closes the fd), so a long-lived shell never keeps other shells from prompting.
    : >> "$cache/prompt.lock" 2>/dev/null
    zsystem flock -t 0 -f lockfd "$cache/prompt.lock" 2>/dev/null || return 0
    {
      # another shell may have answered n and removed the file between the first test and the lock
      [[ -s "$updates" ]] || return 0
      lines=("${(@f)$(<"$updates")}")
      items=("${(@M)lines:#item *}")
      notes=("${(@M)lines:#note *}")

      if (( ${#items} == 0 )); then
        (( ${#notes} )) && print -r -- "${(F)${(@)notes/#note /  note: }}"
        rm -f "$updates"
        return 0
      fi

      print -r -- "[dotfiles] updates available:"
      for line in "${items[@]}"; do
        id="${${line#item }%% *}"
        detail="${${line#item }#* }"
        printf '  %-12s %s\n' "${id#tool_}" "$detail"
      done
      for line in "${notes[@]}"; do print -r -- "  note: ${line#note }"; done
      # drop input typed ahead before the prompt: a stray Enter would count as the default yes
      while read -t 0 -k 1 -s -u 0 _discard; do :; done 2>/dev/null
      print -n -- "Update now? [Y/n] "
      if read -r -t "${DOTFILES_UPDATE_TIMEOUT:-30}" reply; then
        case "$reply" in
          ""|y|Y) "$install" --upgrade ;;
          n|N) rm -f "$updates" ;;
        esac
      else
        print   # timed out: keep the cache, ask again in the next shell
      fi
      return 0
    } always {
      zsystem flock -u "$lockfd"
    }
  fi

  last=""
  [[ -r "$last_file" ]] && last="$(<"$last_file")"
  if [[ "$last" != <-> ]] || (( EPOCHSECONDS - last > ${DOTFILES_UPDATE_DAYS:-1} * 86400 )); then
    # Never ask anything and never hang: stdin from /dev/null and no git prompt; ssh in batch mode with
    # timeouts (ssh reads passphrases from /dev/tty, so also drop the terminal with setsid when it exists).
    # A prompt would stop the disowned job while it holds check.lock. A user GIT_SSH_COMMAND is extended.
    local -a detach=()
    (( $+commands[setsid] )) && detach=(setsid)
    GIT_TERMINAL_PROMPT=0 \
    GIT_SSH_COMMAND="${GIT_SSH_COMMAND:-ssh} -o BatchMode=yes -o ConnectTimeout=15 -o ServerAliveInterval=15 -o ServerAliveCountMax=2" \
      "${detach[@]}" "$install" --check-updates </dev/null >/dev/null 2>&1 &!
  fi
  return 0
}

dotfiles_update_check

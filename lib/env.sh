# Env component: Linux environment setup. Sourced, not executed.

ENV_ARCH=""
ENV_CODENAME=""
ENV_SUDO_READY=0

# Gate: Debian/Ubuntu family with apt-get, on x86_64 or aarch64. Sets ENV_ARCH and ENV_CODENAME.
# Returns 2 (after logging "unsupported platform: <reason>") when the platform is not supported.
env_platform_gate() {
  local file="${OS_RELEASE_FILE:-/etc/os-release}" id="" id_like="" vcode="" ucode=""
  if [ -r "$file" ]; then
    id="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID:-}")"
    id_like="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID_LIKE:-}")"
    vcode="$(. "$file" >/dev/null 2>&1; printf '%s' "${VERSION_CODENAME:-}")"
    ucode="$(. "$file" >/dev/null 2>&1; printf '%s' "${UBUNTU_CODENAME:-}")"
  fi
  case " $id $id_like " in
    *debian*|*ubuntu*) ;;
    *) log "unsupported platform: not Debian/Ubuntu family (ID=${id:-unknown})"; return 2 ;;
  esac
  if ! have apt-get; then
    log "unsupported platform: apt-get not found"
    return 2
  fi
  ENV_ARCH="$(uname -m)"
  case "$ENV_ARCH" in
    x86_64|aarch64) ;;
    *) log "unsupported platform: architecture $ENV_ARCH (need x86_64 or aarch64)"; return 2 ;;
  esac
  ENV_CODENAME="${ucode:-$vcode}"
  log "platform: $id $ENV_CODENAME $ENV_ARCH"
}

# Run a command as root. First call runs `sudo -v`; failure is loud. Never call in DRY_RUN/CHECK.
env_sudo() {
  if [ "$DRY_RUN" = 1 ] || [ "$CHECK" = 1 ]; then
    echo "env_sudo: refused in dry-run/check mode" >&2
    return 1
  fi
  if [ "$ENV_SUDO_READY" = 0 ]; then
    if ! sudo -v; then
      log "failed: sudo"
      FAILED=1
      return 1
    fi
    ENV_SUDO_READY=1
  fi
  sudo "$@"
}

# Run one step. A step <id> defines:
#   <id>_status  prints "ok|missing|drift|skipped" optionally followed by a detail (first word = status,
#                the rest = detail). It is called inside $(...), so it must ONLY print: never call log
#                or report_status there (their counters would be lost in the subshell).
#   <id>_apply   makes the machine match (not called in DRY_RUN/CHECK).
# Check mode prints through report_status only. A failing apply sets FAILED=1 and never aborts env_main.
env_step() {
  local id="$1" out status detail=""
  out="$("${id}_status")"
  status="${out%% *}"
  [ "$out" = "$status" ] || detail="${out#* }"
  if [ "$CHECK" = 1 ]; then
    report_status "$status" "$id" "$detail" || { FAILED=1; }
    return 0
  fi
  case "$status" in
    ok) log "unchanged: $id"; return 0 ;;
    skipped) log "skipped: $id"; return 0 ;;
    missing|drift) ;;
    *) log "failed: $id (bad status: $status)"; FAILED=1; return 0 ;;
  esac
  if [ "$DRY_RUN" = 1 ]; then
    log "would apply: $id"
    return 0
  fi
  if "${id}_apply"; then
    log "changed: $id"
  else
    log "failed: $id"
    FAILED=1
  fi
  return 0
}

env_main() {
  env_platform_gate || return 2
  return 0
}

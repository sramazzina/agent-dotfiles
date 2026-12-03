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

# --- apt universe component (Ubuntu family only) ---

apt_universe_status() {
  local file="${OS_RELEASE_FILE:-/etc/os-release}" id="" id_like=""
  if [ -r "$file" ]; then
    id="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID:-}")"
    id_like="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID_LIKE:-}")"
  fi
  case " $id $id_like " in
    *ubuntu*) ;;
    *) echo ok; return 0 ;;
  esac
  if apt-cache policy 2>/dev/null | grep -q '/universe'; then echo ok; else echo missing; fi
}

apt_universe_apply() {
  env_sudo add-apt-repository -y universe
}

# --- apt packages ---

# Package names of the list (comments and blank lines dropped), one per line.
apt_list() {
  grep -v '^[[:space:]]*\(#\|$\)' "${APT_LIST_FILE:-$REPO_ROOT/packages/apt.txt}" | tr -d '[:blank:]'
}

# Prints the listed packages that are not installed, one per line.
apt_missing() {
  local pkg
  while IFS= read -r pkg; do
    dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed' || printf '%s\n' "$pkg"
  done < <(apt_list)
}

apt_packages_status() {
  local missing
  missing="$(apt_missing | tr '\n' ' ')"
  missing="${missing% }"
  if [ -z "$missing" ]; then echo ok; else echo "missing $missing"; fi
}

apt_packages_apply() {
  local missing
  missing="$(apt_missing)" || return 1
  env_sudo apt-get update || return 1
  # shellcheck disable=SC2086  # word splitting of the package names is intended
  env_sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y $missing
}

# --- ~/.local/bin links: bat -> batcat, fd -> fdfind (Debian renames them) ---

LOCAL_BIN_LINKS="bat:batcat fd:fdfind"

# Prints "<link> <target>" for each link that applies: the target exists and the name is not
# already provided by another command. Our own ~/.local/bin link does not count as "another command".
local_bin_wanted() {
  local pair name src target link found
  for pair in $LOCAL_BIN_LINKS; do
    name="${pair%%:*}"; src="${pair#*:}"
    target="$(command -v "$src")" || continue
    link="$HOME/.local/bin/$name"
    found="$(command -v "$name" 2>/dev/null || true)"
    if [ -n "$found" ] && [ "$found" != "$link" ]; then continue; fi
    printf '%s %s\n' "$link" "$target"
  done
}

local_bin_links_status() {
  local link target missing=""
  while read -r link target; do
    [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ] || missing="$missing ${link##*/}"
  done < <(local_bin_wanted)
  if [ -z "$missing" ]; then echo ok; else echo "missing${missing}"; fi
}

local_bin_links_apply() {
  local link target
  while read -r link target; do
    link_to "$link" "$target" || return 1
  done < <(local_bin_wanted)
  return 0
}

env_main() {
  env_platform_gate || return 2
  env_step apt_universe
  env_step apt_packages
  env_step local_bin_links
  return 0
}

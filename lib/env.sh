# Env component: Linux environment setup. Sourced, not executed.

source "$REPO_ROOT/lib/github_release.sh"

ENV_ARCH=""
ENV_CODENAME=""
ENV_SUDO_READY=0

# Gate: Debian/Ubuntu family with apt-get, on x86_64 or aarch64. Sets ENV_ARCH and ENV_CODENAME.
# Returns 2 (after logging "unsupported platform: <reason>") when the platform is not supported.
env_platform_gate() {
  local file="${OS_RELEASE_FILE:-/etc/os-release}" id="" id_like="" vcode="" ucode=""
  # shellcheck disable=SC1090 # $file is the runtime os-release path (OS_RELEASE_FILE), not known statically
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

# Check mode: an installed step that defines <id>_outdated gets a detail line when a newer version exists.
# Not counted and no effect on the exit code. A failing or "skip ..." _outdated prints nothing.
env_step_outdated() {
  local id="$1" out
  [ "$2" = ok ] && declare -F "${id}_outdated" >/dev/null || return 0
  out="$("${id}_outdated")" || return 0
  out="${out%%$'\n'*}"
  case "$out" in ""|skip|"skip "*) return 0 ;; esac
  printf 'outdated: %s (%s)\n' "$id" "$out"
}

# Run one step. A step <id> defines:
#   <id>_status  prints "ok|missing|drift|skipped" ("skipped" = not applicable on this machine: logged as
#                "skipped: <id>" in a real run or dry-run, counted as skipped in check mode) optionally followed by a detail (first word = status,
#                the rest = detail). It is called inside $(...), so it must ONLY print: never call log
#                or report_status there (their counters would be lost in the subshell).
#   <id>_apply   makes the machine match (not called in DRY_RUN/CHECK).
#   <id>_report_only  optional marker: a "drift" status is reported, never applied (nvm + apt nodejs).
# Check mode prints through report_status only. A failing apply sets FAILED=1 and never aborts env_main.
env_step() {
  local id="$1" out status detail=""
  out="$("${id}_status")"
  status="${out%% *}"
  [ "$out" = "$status" ] || detail="${out#* }"
  if [ "$CHECK" = 1 ]; then
    report_status "$status" "$id" "$detail" || { FAILED=1; }
    env_step_outdated "$id" "$status"
    return 0
  fi
  case "$status" in
    ok) log "unchanged: $id"; return 0 ;;
    drift)
      if declare -F "${id}_report_only" >/dev/null; then
        log "unchanged: $id (drift: $detail)"; return 0
      fi ;;
    skipped) log "skipped: $id"; return 0 ;;
    missing) ;;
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

# --- script-installed tools: tools/<name>.sh, each defining tool_<name>_status/_apply ('-' becomes '_') ---

ENV_TOOLS=(claude herdr herdr-core opencode uv serena bun nvm tree-sitter neovim lazygit lazydocker procs glow)

env_load_tools() {
  local name
  for name in "${ENV_TOOLS[@]}"; do
    # shellcheck disable=SC1090
    source "$REPO_ROOT/tools/$name.sh"
  done
}

# link_to with a per-step result: returns 1 when THIS link failed, whatever FAILED held before.
# link_to reports failure only through the global FAILED flag; the flag is restored OR-ed with the result.
env_link_to() {
  local saved="$FAILED" rc=0
  FAILED=0
  link_to "$1" "$2"
  [ "$FAILED" = 0 ] || rc=1
  FAILED=$((saved | rc))
  return "$rc"
}

# --- apt universe component (Ubuntu family only) ---
# ok: universe is enabled. drift: it is disabled (apply enables it with add-apt-repository, from the
# software-properties-common package). skipped: not an Ubuntu-family distro (e.g. Debian), nothing to do.

apt_universe_status() {
  local file="${OS_RELEASE_FILE:-/etc/os-release}" id="" id_like=""
  # shellcheck disable=SC1090 # $file is the runtime os-release path (OS_RELEASE_FILE), not known statically
  if [ -r "$file" ]; then
    id="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID:-}")"
    id_like="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID_LIKE:-}")"
  fi
  case " $id $id_like " in
    *ubuntu*) ;;
    *) echo "skipped not applicable (not Ubuntu-family)"; return 0 ;;
  esac
  # Capture first: `apt-cache policy | grep -q` makes apt-cache die of SIGPIPE when grep exits on the
  # first match, and pipefail then turns that into "universe disabled" (#54).
  local policy
  policy="$(apt-cache policy 2>/dev/null || true)"
  if grep -q '/universe' <<<"$policy"; then echo ok; else echo "drift universe disabled"; fi
}

apt_universe_apply() {
  env_sudo add-apt-repository -y universe
}

# --- apt packages ---

# Package names of the list (comments and blank lines dropped), one per line.
apt_list() {
  grep -v '^[[:space:]]*\(#\|$\)' "$(apt_list_file)" | tr -d '[:blank:]'
}

# Prints the listed packages that are not installed, one per line.
apt_missing() {
  local pkg
  while IFS= read -r pkg; do
    dpkg-query -W -f='${Status}' "$pkg" 2>/dev/null | grep -q 'install ok installed' || printf '%s\n' "$pkg"
  done < <(apt_list)
}

apt_list_file() { printf '%s' "${APT_LIST_FILE:-$REPO_ROOT/packages/apt.txt}"; }

apt_packages_status() {
  local missing
  # a list that cannot be read must not look like "nothing to install"
  [ -r "$(apt_list_file)" ] || { echo "missing package list unreadable: $(apt_list_file)"; return 0; }
  missing="$(apt_missing | tr '\n' ' ')"
  missing="${missing% }"
  if [ -z "$missing" ]; then echo ok; else echo "missing $missing"; fi
}

apt_packages_apply() {
  local missing
  [ -r "$(apt_list_file)" ] || { log "failed: apt_packages (package list unreadable)"; return 1; }
  missing="$(apt_missing)" || return 1
  env_sudo apt-get update || return 1
  # shellcheck disable=SC2086  # word splitting of the package names is intended
  env_sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y $missing
}

# --- ~/.local/bin links: bat -> batcat, fd -> fdfind (Debian renames them) ---

LOCAL_BIN_LINKS="bat:batcat fd:fdfind"

# Prints "<link> <target>" for each link that applies: the target exists and the link name is free
# (nothing at ~/.local/bin/<name>, no other command of that name). An existing ~/.local/bin/<name> is
# listed only when it already is a symlink to the wanted target; a regular file or a link elsewhere is
# not ours and is never replaced.
local_bin_wanted() {
  local pair name src target link found
  for pair in $LOCAL_BIN_LINKS; do
    name="${pair%%:*}"; src="${pair#*:}"
    target="$(command -v "$src")" || continue
    link="$HOME/.local/bin/$name"
    if [ -e "$link" ] || [ -L "$link" ]; then
      # the name is taken: only a link to the wanted target is ours; anything else is left alone
      if [ -L "$link" ] && [ "$(readlink "$link")" = "$target" ]; then printf '%s %s\n' "$link" "$target"; fi
      continue
    fi
    found="$(command -v "$name" 2>/dev/null || true)"
    if [ -n "$found" ]; then continue; fi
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
    env_link_to "$link" "$target" || return 1
  done < <(local_bin_wanted)
  return 0
}

# --- third-party apt repositories: GitHub CLI and Docker ---

# dpkg architecture name for ENV_ARCH.
env_dpkg_arch() {
  case "$ENV_ARCH" in aarch64) echo arm64 ;; *) echo amd64 ;; esac
}

# Writes one line (plus newline) to a root-owned file via env_sudo; the line is an argument so that
# it shows up in the recorded sudo command.
env_write_root_file() {
  env_sudo sh -c 'printf "%s\n" "$1" > "$2"' _ "$1" "$2"
}

# Downloads <url> to the root-owned keyring <file> and makes it world-readable.
env_fetch_keyring() {
  local url="$1" file="$2"
  env_sudo install -d -m 755 "$(dirname "$file")" || return 1
  env_sudo curl -fsSL "$url" -o "$file" || return 1
  env_sudo chmod go+r "$file"
}

# "ok" needs both the source file and the gh package; "gh installed" is dpkg-query (testable via SHIM_INSTALLED).
gh_cli_status() {
  if [ -e "${APT_SOURCES_DIR:-/etc/apt/sources.list.d}/github-cli.list" ] \
    && dpkg-query -W -f='${Status}' gh 2>/dev/null | grep -q 'install ok installed'; then
    echo ok
  else
    echo missing
  fi
}

gh_cli_apply() {
  local keydir="${APT_KEYRINGS_DIR:-/etc/apt/keyrings}" srcdir="${APT_SOURCES_DIR:-/etc/apt/sources.list.d}" key
  key="$keydir/githubcli-archive-keyring.gpg"
  env_fetch_keyring https://cli.github.com/packages/githubcli-archive-keyring.gpg "$key" || return 1
  env_write_root_file "deb [arch=$(env_dpkg_arch) signed-by=$key] https://cli.github.com/packages stable main" \
    "$srcdir/github-cli.list" || return 1
  env_sudo apt-get update || return 1
  env_sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y gh
}

# "Docker installed" = any docker on PATH (docker-ce, docker.io, vendor runtime). Never touched then.
docker_status() {
  if command -v docker >/dev/null 2>&1; then echo ok; else echo missing; fi
}

# Docker's apt path: Debian proper uses /linux/debian; Ubuntu and derivatives use /linux/ubuntu.
docker_distro() {
  local file="${OS_RELEASE_FILE:-/etc/os-release}" id="" id_like=""
  # shellcheck disable=SC1090 # $file is the runtime os-release path (OS_RELEASE_FILE), not known statically
  if [ -r "$file" ]; then
    id="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID:-}")"
    id_like="$(. "$file" >/dev/null 2>&1; printf '%s' "${ID_LIKE:-}")"
  fi
  case " $id $id_like " in
    *" ubuntu "*) echo ubuntu ;;
    *) echo debian ;;
  esac
}

docker_apply() {
  local keydir="${APT_KEYRINGS_DIR:-/etc/apt/keyrings}" srcdir="${APT_SOURCES_DIR:-/etc/apt/sources.list.d}" key distro
  key="$keydir/docker.asc"
  distro="$(docker_distro)"
  env_fetch_keyring "https://download.docker.com/linux/$distro/gpg" "$key" || return 1
  env_write_root_file "deb [arch=$(env_dpkg_arch) signed-by=$key] https://download.docker.com/linux/$distro $ENV_CODENAME stable" \
    "$srcdir/docker.list" || return 1
  env_sudo apt-get update || return 1
  env_sudo env DEBIAN_FRONTEND=noninteractive apt-get install -y \
    docker-ce docker-ce-cli containerd.io docker-buildx-plugin docker-compose-plugin || return 1
  env_sudo usermod -aG docker "${USER:-$(id -un)}" || return 1
  log "note: log out and in again for the docker group"
}

# --- neovim starter config: kickstart.nvim init.lua, seeded once when no nvim config dir exists ---

NVIM_KICKSTART_URL="https://raw.githubusercontent.com/nvim-lua/kickstart.nvim/master/init.lua"

nvim_config_dir() { printf '%s' "${XDG_CONFIG_HOME:-$HOME/.config}/nvim"; }

# Any existing dir counts (even empty): an existing config is never touched.
nvim_config_status() {
  if [ -e "$(nvim_config_dir)" ]; then echo ok; else echo missing; fi
}

# Downloads into a temp file first: a failed download leaves no <dir> and no temp file.
nvim_config_apply() {
  local dir parent tmp
  dir="$(nvim_config_dir)"; parent="$(dirname "$dir")"
  mkdir -p "$parent" || return 1
  tmp="$(mktemp "$parent/.nvim-init.XXXXXX")" || return 1
  if curl -fsSL --max-time 30 "$NVIM_KICKSTART_URL" -o "$tmp" \
      && mkdir -p "$dir" && mv "$tmp" "$dir/init.lua"; then
    return 0
  fi
  rm -f "$tmp"
  rmdir "$dir" 2>/dev/null || true
  return 1
}

# --- shell: oh-my-zsh, plugins, theme, ~/.zshrc, login shell ---

ZSH_PLUGINS=(zsh-autosuggestions zsh-syntax-highlighting)

zsh_custom_dir() { printf '%s' "${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"; }

oh_my_zsh_status() {
  if [ -e "$HOME/.oh-my-zsh/oh-my-zsh.sh" ]; then echo ok; else echo missing; fi
}

# The unattended installer may write a template ~/.zshrc even with KEEP_ZSHRC=yes when none exists.
# Such a template is ours to remove: the zshrc item must see the user's original state (none).
oh_my_zsh_apply() {
  local had_zshrc=0
  if [ -e "$HOME/.zshrc" ] || [ -L "$HOME/.zshrc" ]; then had_zshrc=1; fi
  ( set -o pipefail
    curl -fsSL https://raw.githubusercontent.com/ohmyzsh/ohmyzsh/master/tools/install.sh \
      | RUNZSH=no CHSH=no KEEP_ZSHRC=yes sh ) || return 1
  if [ "$had_zshrc" = 0 ] && [ -f "$HOME/.zshrc" ] && [ ! -L "$HOME/.zshrc" ]; then
    rm -f "$HOME/.zshrc" || return 1
  fi
}

# Prints the plugins that are not cloned yet, one per line.
zsh_plugins_missing() {
  local name dir
  dir="$(zsh_custom_dir)/plugins"
  for name in "${ZSH_PLUGINS[@]}"; do
    [ -d "$dir/$name" ] || printf '%s\n' "$name"
  done
}

zsh_plugins_status() {
  local missing
  missing="$(zsh_plugins_missing | tr '\n' ' ')"
  missing="${missing% }"
  if [ -z "$missing" ]; then echo ok; else echo "missing $missing"; fi
}

zsh_plugins_apply() {
  local name dir
  dir="$(zsh_custom_dir)/plugins"
  mkdir -p "$dir" || return 1
  for name in $(zsh_plugins_missing); do
    git clone --depth 1 "https://github.com/zsh-users/$name" "$dir/$name" || return 1
  done
}

# --- git clones: update check helpers ---

# git_behind <dir>: fetches, then prints how many commits the upstream has that HEAD lacks.
# Returns 1 when the fetch or the count fails (no network, no upstream, not a git checkout).
git_behind() {
  local n
  # low-speed limit: a stalled https fetch aborts after 30 s instead of holding the check lock
  git -C "$1" -c http.lowSpeedLimit=1000 -c http.lowSpeedTime=30 fetch -q || return 1
  n="$(git -C "$1" rev-list --count 'HEAD..@{u}')" || return 1
  printf '%s\n' "${n:-0}"
}

# git_ahead <dir>: prints how many local commits the upstream lacks. Does not fetch: call git_behind first.
git_ahead() {
  local n
  n="$(git -C "$1" rev-list --count '@{u}..HEAD')" || return 1
  printf '%s\n' "${n:-0}"
}

# Prints "<N> commits" when the clone in <dir> is behind its upstream, "skip diverged" when it also has local
# commits (--ff-only would fail), nothing when it is current.
git_clone_outdated() {
  local n a
  n="$(git_behind "$1")" || return 1
  if [ "$n" -gt 0 ]; then
    a="$(git_ahead "$1")" || return 1
    if [ "$a" -gt 0 ]; then printf 'skip diverged\n'; return 0; fi
    printf '%s commits\n' "$n"
  fi
  return 0
}

oh_my_zsh_outdated() { git_clone_outdated "$HOME/.oh-my-zsh"; }

oh_my_zsh_upgrade() { git -C "$HOME/.oh-my-zsh" pull --ff-only -q; }

# Prints "<plugin> <N> commits" for every plugin clone that is behind, joined by ", ". Diverged clones are
# left out; when only diverged clones are behind it prints "skip diverged (<plugin>, ...)".
zsh_plugins_outdated() {
  local name dir out="" skipped="" d
  dir="$(zsh_custom_dir)/plugins"
  for name in "${ZSH_PLUGINS[@]}"; do
    d="$(git_clone_outdated "$dir/$name")" || return 1
    case "$d" in
      "") ;;
      skip*) skipped="${skipped:+$skipped, }$name" ;;
      *) out="${out:+$out, }$name $d" ;;
    esac
  done
  if [ -n "$out" ]; then printf '%s\n' "$out"
  elif [ -n "$skipped" ]; then printf 'skip diverged (%s)\n' "$skipped"; fi
  return 0
}

zsh_plugins_upgrade() {
  local name dir n
  dir="$(zsh_custom_dir)/plugins"
  for name in "${ZSH_PLUGINS[@]}"; do
    n="$(git_behind "$dir/$name")" || return 1
    if [ "$n" -gt 0 ] && [ "$(git_ahead "$dir/$name")" = 0 ]; then git -C "$dir/$name" pull --ff-only -q || return 1; fi
  done
}

zsh_theme_link() { printf '%s' "$(zsh_custom_dir)/themes/robbyrussell.zsh-theme"; }

zsh_theme_status() {
  local link
  link="$(zsh_theme_link)"
  if [ -L "$link" ] && [ "$(readlink "$link")" = "$REPO_ROOT/shell/zsh/themes/robbyrussell.zsh-theme" ]; then
    echo ok
  elif [ -e "$link" ] || [ -L "$link" ]; then
    echo drift
  else
    echo missing
  fi
}

zsh_theme_apply() {
  env_link_to "$(zsh_theme_link)" "$REPO_ROOT/shell/zsh/themes/robbyrussell.zsh-theme"
}

zshrc_status() {
  if [ -L "$HOME/.zshrc" ] && [ "$(readlink "$HOME/.zshrc")" = "$REPO_ROOT/shell/zsh/.zshrc" ]; then
    echo ok
  elif [ -e "$HOME/.zshrc" ] || [ -L "$HOME/.zshrc" ]; then
    echo drift
  else
    echo missing
  fi
}

zshrc_apply() {
  env_link_to "$HOME/.zshrc" "$REPO_ROOT/shell/zsh/.zshrc"
}

# Static parse of an old zshrc (never sourced): prints the names of variables it exports that the
# repo zshrc does not assign, as one note line. Names only, never values. Follows a symlink.
report_dropped_exports() {
  local old="$1" new="$REPO_ROOT/shell/zsh/.zshrc" resolved name names=""
  resolved="$(readlink -f "$old" 2>/dev/null)" || return 0
  [ -f "$resolved" ] && [ -r "$resolved" ] || return 0
  while IFS= read -r name; do
    grep -Eq "^[[:space:]]*(export[[:space:]]+)?$name=" "$new" || names="$names $name"
  done < <(sed -nE 's/^[[:space:]]*export[[:space:]]+([A-Za-z_][A-Za-z0-9_]*)=.*/\1/p' "$resolved" | awk '!seen[$0]++')
  [ -z "$names" ] || log "note: move to ~/.config/exports/:$names"
  return 0
}

login_shell_status() {
  local shell
  shell="$(getent passwd "${USER:-$(id -un)}" 2>/dev/null | cut -d: -f7)" || true
  # drift: the user exists but the login shell is not zsh. missing: no passwd entry at all.
  if [ -z "$shell" ]; then echo missing; return 0; fi
  case "$shell" in */zsh) echo ok ;; *) echo "drift login shell is $shell" ;; esac
}

login_shell_apply() {
  local zsh_path
  zsh_path="$(command -v zsh)" || { log "failed: login_shell (zsh not found)"; return 1; }
  env_sudo chsh -s "$zsh_path" "${USER:-$(id -un)}"
}

# Prepends <dir> to PATH unless it is already there.
path_prepend() {
  case ":$PATH:" in *":$1:"*) ;; *) PATH="$1:$PATH" ;; esac
}

# Puts the bin dir of the nvm default Node on PATH for this run (so that agents finds node and npx).
# Resolved offline: nvm.sh is sourced in a subshell and `nvm which default` prints the node binary.
# Never fails the run: no nvm, no default alias or an odd answer just leaves PATH alone.
env_path_nvm() {
  local node
  [ -r "$HOME/.nvm/nvm.sh" ] || return 0
  node="$(NVM_DIR="$HOME/.nvm" bash -c '. "$NVM_DIR/nvm.sh" >/dev/null 2>&1; nvm which default' 2>/dev/null | tail -n 1)" || true
  [ -n "$node" ] && [ -x "$node" ] || return 0
  path_prepend "$(dirname "$node")"
}

env_main() {
  # The installers drop binaries here; a fresh login shell may not have the dirs on PATH yet.
  # Not done by agents_main, so `--only agents` keeps its original behavior.
  path_prepend "$HOME/.bun/bin"
  path_prepend "$HOME/.opencode/bin"
  path_prepend "$HOME/.local/bin"
  env_platform_gate || return 2
  env_load_tools
  env_step apt_universe
  env_step apt_packages
  env_step local_bin_links
  env_step gh_cli
  env_step docker
  local name
  for name in "${ENV_TOOLS[@]}"; do
    env_step "tool_${name//-/_}"
    if [ "$name" = nvm ]; then env_path_nvm; fi
  done
  env_step nvim_config
  env_step oh_my_zsh
  env_step zsh_plugins
  env_step zsh_theme
  # before the zshrc item replaces it, in every mode (real, --dry-run, --check)
  if [ "$(zshrc_status)" != ok ]; then report_dropped_exports "$HOME/.zshrc"; fi
  env_step zshrc
  env_step login_shell
  return 0
}

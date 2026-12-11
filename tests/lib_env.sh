# Env-component test helpers. Sourced by env tests after tests/lib.sh and setup_home.
# Shims record "<name> <args>" in $TEST_HOME/calls.log and never touch the real system.
# Knobs (exported before run_install): SHIM_UNAME (default x86_64), SHIM_INSTALLED (space list,
# dpkg-query), SHIM_CURL_BODY/SHIM_CURL_MATCH (curl installer text, optional URL substring filter), SHIM_CURL_API_BODY (JSON for api.github.com URLs), SHIM_CURL_MAP (URL-regex<TAB>fixture-path file; unmapped URLs exit 22), SHIM_NO_UNIVERSE (1: apt-cache policy shows no universe), SHIM_APT_UPGRADABLE (count of "upgradable from" lines printed by `apt list --upgradable`, default 0), SHIM_APT_BIG (1: apt-cache policy prints 400 KB after the universe line), SHIM_FAIL (space list of shim names that exit 1), SHIM_LOGIN_SHELL (shell field of the getent shim, default /usr/bin/zsh).

setup_env_shims() {
  local name
  : > "$TEST_HOME/calls.log"
  # Hermetic apt locations (the real /etc/apt is never read or written)
  export APT_SOURCES_DIR="$TEST_HOME/apt/sources.list.d" APT_KEYRINGS_DIR="$TEST_HOME/apt/keyrings"
  mkdir -p "$APT_SOURCES_DIR" "$APT_KEYRINGS_DIR"
  for name in sudo apt apt-get apt-cache dpkg-query add-apt-repository curl git chsh getent uname usermod gpg; do
    cat > "$TEST_HOME/bin/$name" <<SHIM
#!/usr/bin/env bash
echo "$name \$*" >> "$TEST_HOME/calls.log"
case " \${SHIM_FAIL:-} " in *" $name "*) exit 1 ;; esac
case "$name" in
  curl)
    # A header file (-H @file) is read here, never recorded verbatim (it may hold a token): the log gets
    # "curl-auth-header: <header name> expected|present"; "expected" = it equals \$SHIM_EXPECT_AUTH.
    prev=""
    for a in "\$@"; do
      case "\$prev\$a" in -H@*)
        hdr="\$(cat "\${a#@}")"
        if [ "\$hdr" = "\${SHIM_EXPECT_AUTH:-}" ]; then st=expected; else st=present; fi
        echo "curl-auth-header: \${hdr%%:*} \$st" >> "$TEST_HOME/calls.log" ;;
      esac
      prev="\$a"
    done
    # SHIM_CURL_MAP: file of "URL-regex<TAB>fixture-path" lines. A matching URL is served from the
    # fixture (written to the -o file, else stdout); an unmapped URL fails like a 404 (exit 22).
    if [ -n "\${SHIM_CURL_MAP:-}" ]; then
      out=""; url=""; prev=""
      for a in "\$@"; do
        [ "\$prev" != "-o" ] || out="\$a"
        case "\$a" in http://*|https://*) url="\$a" ;; esac
        prev="\$a"
      done
      while IFS=\$'\t' read -r re file; do
        [ -n "\$re" ] || continue
        if printf '%s' "\$url" | grep -Eq "\$re"; then
          if [ -n "\$out" ]; then cp "\$file" "\$out"; else cat "\$file"; fi
          exit 0
        fi
      done < "\$SHIM_CURL_MAP"
      exit 22
    fi
    # SHIM_CURL_BODY: installer text printed for any URL (or only URLs containing SHIM_CURL_MATCH),
    # unless the call writes a file (-o)
    case " \$* " in *" -o "*) ;; *)
      case "\$*" in *api.github.com*) [ -z "\${SHIM_CURL_API_BODY:-}" ] || printf '%s\n' "\$SHIM_CURL_API_BODY" ;;
      *"\${SHIM_CURL_MATCH:-}"*) [ -z "\${SHIM_CURL_BODY:-}" ] || printf '%s\n' "\$SHIM_CURL_BODY" ;; esac ;; esac ;;
  getent)
    # login shell of the user: SHIM_LOGIN_SHELL (default zsh)
    echo "user:x:1000:1000::/home/user:\${SHIM_LOGIN_SHELL:-/usr/bin/zsh}" ;;
  uname)
    if [ "\${1:-}" = "-m" ]; then echo "\${SHIM_UNAME:-x86_64}"; else exec /usr/bin/uname "\$@"; fi ;;
  apt)
    # \`apt list --upgradable\`: a header, then SHIM_APT_UPGRADABLE package lines
    echo "Listing..."
    n=0; while [ "\$n" -lt "\${SHIM_APT_UPGRADABLE:-0}" ]; do n=\$((n + 1)); echo "pkg\$n/noble-updates 2.0 amd64 [upgradable from: 1.0]"; done ;;
  apt-cache)
    # \`apt-cache policy\` lists the universe component unless SHIM_NO_UNIVERSE=1
    [ "\${SHIM_NO_UNIVERSE:-}" = 1 ] || echo "        500 http://archive.ubuntu.com/ubuntu noble/universe amd64 Packages"
    # SHIM_APT_BIG=1: 400 KB more output after the universe line, far above the 64 KiB pipe buffer, so it dies of
    # SIGPIPE (141) like real apt-cache when the reader closes early; the shim's final exit 0 must not hide it
    if [ "\${SHIM_APT_BIG:-}" = 1 ]; then head -c 400000 /dev/zero | tr '\\0' x; exit "\${PIPESTATUS[1]}"; fi ;;
  dpkg-query)
    for last in "\$@"; do :; done
    case " \${SHIM_INSTALLED:-} " in *" \$last "*) echo "install ok installed" ;; *) exit 1 ;; esac ;;
esac
exit 0
SHIM
    chmod +x "$TEST_HOME/bin/$name"
  done
  # Default neovim installer: a recorder. The real tools/install-nvim.sh must never run in tests.
  printf '#!/bin/sh\necho "nvim-script $*" >> "%s/calls.log"\n' "$TEST_HOME" > "$TEST_HOME/nvim-script"
  chmod +x "$TEST_HOME/nvim-script"
  export NVIM_SCRIPT="$TEST_HOME/nvim-script"
}

# write_os_release <ID> <ID_LIKE> <VERSION_CODENAME> [UBUNTU_CODENAME]
write_os_release() {
  {
    echo "ID=$1"
    echo "ID_LIKE=\"$2\""
    echo "VERSION_CODENAME=$3"
    [ -z "${4:-}" ] || echo "UBUNTU_CODENAME=$4"
  } > "$TEST_HOME/os-release"
  export OS_RELEASE_FILE="$TEST_HOME/os-release"
}

# Like run_install, but PATH is a copy of /usr/bin (and /bin when it is a separate directory) without
# the commands in HIDDEN_CMDS, so the host's own commands cannot hide the items under test.
HIDDEN_CMDS="bat batcat fd fdfind docker gh nvim lazygit lazydocker procs glow"
run_install_clean_path() {
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"
  ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  if [ ! -L /bin ]; then ln -s /bin/* "$sb"/ 2>/dev/null || true; fi
  for n in $HIDDEN_CMDS; do rm -f "$sb/$n"; done
  set +e
  # shellcheck disable=SC2034 # OUT and RC are read by the tests that call this helper
  OUT="$(env PATH="$TEST_HOME/bin:$sb" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" --only env "$@" 2>&1)"
  # shellcheck disable=SC2034 # read by the calling tests
  RC=$?
  set -e
}

# All packages of the shipped list, space separated (for SHIM_INSTALLED). Does not include gh.
all_pkgs() { grep -v '^[[:space:]]*\(#\|$\)' "$REPO_ROOT/packages/apt.txt" | tr '\n' ' '; }

# Makes the third-party repo items (gh_cli, docker) report ok: gh source file, gh in SHIM_INSTALLED
# (use "$(all_pkgs) gh"), and a docker shim on PATH.
make_repos_ok() {
  make_tools_ok
  : > "$APT_SOURCES_DIR/github-cli.list"
  printf '#!/bin/sh\n' > "$TEST_HOME/bin/docker"; chmod +x "$TEST_HOME/bin/docker"
}

# Makes the shell items report ok: oh-my-zsh, both plugins, the theme link and the ~/.zshrc link.
make_shell_ok() {
  local custom="${ZSH_CUSTOM:-$HOME/.oh-my-zsh/custom}"
  mkdir -p "$HOME/.oh-my-zsh" "$custom/plugins/zsh-autosuggestions" "$custom/plugins/zsh-syntax-highlighting" "$custom/themes"
  : > "$HOME/.oh-my-zsh/oh-my-zsh.sh"
  ln -sfn "$REPO_ROOT/shell/zsh/themes/robbyrussell.zsh-theme" "$custom/themes/robbyrussell.zsh-theme"
  ln -sfn "$REPO_ROOT/shell/zsh/.zshrc" "$HOME/.zshrc"
}

# Makes every tool item report ok: detect files of the script-installed tools, an nvm stub with an
# installed LTS, and an nvim shim. Called by make_repos_ok.
make_tools_ok() {
  mkdir -p "$HOME/.local/bin" "$HOME/.opencode/bin" "$HOME/.bun/bin" "$HOME/.nvm"
  : > "$HOME/.local/bin/claude"; : > "$HOME/.local/bin/herdr"; : > "$HOME/.local/bin/herdr-core"
  : > "$HOME/.local/bin/uv"; : > "$HOME/.opencode/bin/opencode"; : > "$HOME/.bun/bin/bun"
  local b
  for b in serena serena-hooks; do printf '#!/bin/sh\n' > "$HOME/.local/bin/$b"; chmod +x "$HOME/.local/bin/$b"; done
  # real nvm 0.41: `nvm version "lts/*"` prints the resolved version (rc 0) or N/A (rc 3)
  cat > "$HOME/.nvm/nvm.sh" <<'NVM'
nvm() {
  case "$1 $2" in
    "version lts/*") echo v20.18.0 ;;
    "which default") echo "$HOME/.nvm/node/bin/node" ;;
    *) return 1 ;;
  esac
}
NVM
  # tree-sitter sits in the default Node's bin dir (no node binary: PATH stays free of a fake node)
  mkdir -p "$HOME/.nvm/node/bin"
  printf '#!/bin/sh\n' > "$HOME/.nvm/node/bin/tree-sitter"; chmod +x "$HOME/.nvm/node/bin/tree-sitter"
  make_shell_ok
  mkdir -p "$HOME/.config/nvim"   # an existing nvim config dir is ok; its absence is what nvim_config seeds
  local t
  for t in nvim lazygit lazydocker procs; do
    printf '#!/bin/sh\n' > "$TEST_HOME/bin/$t"; chmod +x "$TEST_HOME/bin/$t"
  done
  # the release glow lives in ~/.local/bin (a glow elsewhere on PATH is drift)
  printf '#!/bin/sh\n' > "$HOME/.local/bin/glow"; chmod +x "$HOME/.local/bin/glow"
  # nvim reports the pinned version, so tool_neovim is ok
  printf '#!/bin/sh\necho "NVIM v0.12.7"\n' > "$TEST_HOME/bin/nvim"
}

# Opt-in stateful shims (call after setup_env_shims): a successful run leaves the machine in the state
# a real run would, so a second run can be checked for quiet. The default shims stay stateless.
#   sudo       records, then really runs the command (all root work lands in hermetic paths or shims)
#   apt-get    "install" adds the packages to $TEST_HOME/state/installed (read by dpkg-query) and creates
#              stub commands for zsh, gh, docker-ce, bat (batcat) and fd-find (fdfind)
#   chsh       records the new login shell; getent prints it (SHIM_LOGIN_SHELL is only the initial value)
#   git        "clone" creates the target directory
#   curl       SHIM_CURL_MAP serves installer bodies that create the tools' detect files, GitHub release
#              JSON and archives for lazygit/lazydocker/procs, the nvm release tag and the apt keyrings
#   NVIM_SCRIPT creates an nvim stub
# Not stateful: add-apt-repository (the universe item is ok on the default apt-cache shim).
setup_stateful_shims() {
  local fx="$TEST_HOME/fx" st="$TEST_HOME/state" b="$TEST_HOME/bin" name tool a
  mkdir -p "$fx" "$st"
  : > "$st/installed"
  cat > "$b/sudo" <<'SHIM'
#!/usr/bin/env bash
echo "sudo $*" >> "$TEST_HOME/calls.log"
case " ${SHIM_FAIL:-} " in *" sudo "*) exit 1 ;; esac
[ "${1:-}" != "-v" ] || exit 0
exec "$@"
SHIM
  cat > "$b/apt-get" <<'SHIM'
#!/usr/bin/env bash
echo "apt-get $*" >> "$TEST_HOME/calls.log"
case " ${SHIM_FAIL:-} " in *" apt-get "*) exit 1 ;; esac
[ "${1:-}" = install ] || exit 0
shift
for p in "$@"; do
  case "$p" in -*) continue ;; esac
  echo "$p" >> "$TEST_HOME/state/installed"
  case "$p" in
    zsh) stub=zsh ;; gh) stub=gh ;; docker-ce) stub=docker ;; bat) stub=batcat ;; fd-find) stub=fdfind ;; *) continue ;;
  esac
  printf '#!/bin/sh\n' > "$TEST_HOME/bin/$stub"; chmod +x "$TEST_HOME/bin/$stub"
done
exit 0
SHIM
  cat > "$b/dpkg-query" <<'SHIM'
#!/usr/bin/env bash
echo "dpkg-query $*" >> "$TEST_HOME/calls.log"
for last in "$@"; do :; done
case " ${SHIM_INSTALLED:-} " in *" $last "*) echo "install ok installed"; exit 0 ;; esac
grep -qx -- "$last" "$TEST_HOME/state/installed" && { echo "install ok installed"; exit 0; }
exit 1
SHIM
  cat > "$b/chsh" <<'SHIM'
#!/usr/bin/env bash
echo "chsh $*" >> "$TEST_HOME/calls.log"
case " ${SHIM_FAIL:-} " in *" chsh "*) exit 1 ;; esac
[ "${1:-}" = -s ] && echo "$2" > "$TEST_HOME/state/login_shell"
exit 0
SHIM
  cat > "$b/getent" <<'SHIM'
#!/usr/bin/env bash
echo "getent $*" >> "$TEST_HOME/calls.log"
sh="${SHIM_LOGIN_SHELL:-/usr/bin/zsh}"
[ ! -f "$TEST_HOME/state/login_shell" ] || sh="$(cat "$TEST_HOME/state/login_shell")"
echo "user:x:1000:1000::/home/user:$sh"
SHIM
  cat > "$b/git" <<'SHIM'
#!/usr/bin/env bash
echo "git $*" >> "$TEST_HOME/calls.log"
case " ${SHIM_FAIL:-} " in *" git "*) exit 1 ;; esac
for last in "$@"; do :; done
[ "${1:-}" != clone ] || mkdir -p "$last"
exit 0
SHIM
  chmod +x "$b/sudo" "$b/apt-get" "$b/dpkg-query" "$b/chsh" "$b/getent" "$b/git"
  printf '#!/bin/sh\necho "nvim-script $*" >> "%s/calls.log"\nprintf "#!/bin/sh\\necho NVIM v0.12.7\\n" > "%s/bin/nvim"; chmod +x "%s/bin/nvim"\n' \
    "$TEST_HOME" "$TEST_HOME" "$TEST_HOME" > "$TEST_HOME/nvim-script"
  # installer bodies (run by sh/bash with the real HOME of the test)
  fx_installer() { printf '%s\n' "$2" > "$fx/$1"; }
  # claude: an executable stub (agents runs `claude auth status` and `claude mcp add`)
  fx_installer claude 'mkdir -p "$HOME/.local/bin"; printf "#!/bin/sh\nexit 0\n" > "$HOME/.local/bin/claude"; chmod +x "$HOME/.local/bin/claude"'
  fx_installer herdr 'mkdir -p "$HOME/.local/bin"; : > "$HOME/.local/bin/herdr"'
  fx_installer herdr-core 'mkdir -p "$HOME/.local/bin"; : > "$HOME/.local/bin/herdr-core"'
  # uv: a script that records its args; `uv tool install` creates serena and serena-hooks
  fx_installer uv 'mkdir -p "$HOME/.local/bin"
cat > "$HOME/.local/bin/uv" <<"UVSHIM"
#!/bin/sh
echo "uv $*" >> "$TEST_HOME/calls.log"
if [ "$1 $2" = "tool install" ]; then
  for b in serena serena-hooks; do printf "#!/bin/sh\n" > "$HOME/.local/bin/$b"; chmod +x "$HOME/.local/bin/$b"; done
fi
exit 0
UVSHIM
chmod +x "$HOME/.local/bin/uv"; : > "$HOME/.local/bin/uvx"; chmod +x "$HOME/.local/bin/uvx"'
  fx_installer opencode 'mkdir -p "$HOME/.opencode/bin"; : > "$HOME/.opencode/bin/opencode"'
  fx_installer bun 'mkdir -p "$HOME/.bun/bin"; : > "$HOME/.bun/bin/bun"'
  # nvm: nvm.sh answers `version lts/*` and `which default`; the default Node has an npm stub that
  # records its argv and creates tree-sitter on `install -g tree-sitter-cli`
  fx_installer nvm 'mkdir -p "$HOME/.nvm/node/bin"
cat > "$HOME/.nvm/nvm.sh" <<"NVMSH"
nvm() {
  case "$1 $2" in
    "version lts/*") echo v20.18.0 ;;
    "which default") echo "$HOME/.nvm/node/bin/node" ;;
  esac
}
NVMSH
cat > "$HOME/.nvm/node/bin/npm" <<"NPMSH"
#!/bin/sh
echo "npm $*" >> "$TEST_HOME/calls.log"
if [ "$1 $2 $3" = "install -g tree-sitter-cli" ]; then
  printf "#!/bin/sh\necho tree-sitter 9.9.9 (abc)\n" > "$HOME/.nvm/node/bin/tree-sitter"; chmod +x "$HOME/.nvm/node/bin/tree-sitter"
fi
NPMSH
chmod +x "$HOME/.nvm/node/bin/npm"
 for b in node npx; do printf "#!/bin/sh\n" > "$HOME/.nvm/node/bin/$b"; chmod +x "$HOME/.nvm/node/bin/$b"; done'
  fx_installer omz 'mkdir -p "$HOME/.oh-my-zsh"; : > "$HOME/.oh-my-zsh/oh-my-zsh.sh"; [ -e "$HOME/.zshrc" ] || echo "# oh-my-zsh template" > "$HOME/.zshrc"'
  echo "key" > "$fx/key"
  echo "-- kickstart fixture" > "$fx/kickstart"
  echo '{"tag_name":"v0.40.0","assets":[]}' > "$fx/nvm.json"
  # GitHub release fixtures: one archive per tool, the binary prints its name
  local assets
  for tool in lazygit lazydocker procs glow; do
    mkdir -p "$fx/$tool-d"; printf '#!/bin/sh\necho %s\n' "$tool" > "$fx/$tool-d/$tool"; chmod +x "$fx/$tool-d/$tool"
    case "$tool" in
      lazygit) a="lazygit_9.9.9_linux_x86_64.tar.gz" ;;
      lazydocker) a="lazydocker_9.9.9_Linux_x86_64.tar.gz" ;;
      procs) a="procs-v9.9.9-x86_64-linux.zip" ;;
      glow) a="glow_9.9.9_Linux_x86_64.tar.gz" ;;
    esac
    case "$a" in
      *.zip) (cd "$fx/$tool-d" && zip -q "$fx/$a" "$tool") ;;
      *) tar -czf "$fx/$a" -C "$fx/$tool-d" "$tool" ;;
    esac
    ( cd "$fx" && sha256sum "$a" > "$fx/$tool.sums" )
    assets="{\"name\":\"$a\",\"browser_download_url\":\"https://github.com/x/$tool/releases/download/v9.9.9/$a\"}"
    [ "$tool" = procs ] || assets="$assets,{\"name\":\"checksums.txt\",\"browser_download_url\":\"https://github.com/x/$tool/releases/download/v9.9.9/checksums.txt\"}"
    printf '{"tag_name":"v9.9.9","assets":[%s]}\n' "$assets" > "$fx/$tool.json"
  done
  local map="$fx/map"
  {
    printf '%s\t%s\n' 'claude\.ai/install\.sh' "$fx/claude"
    printf '%s\t%s\n' 'herdr\.dev/install\.sh' "$fx/herdr"
    printf '%s\t%s\n' 'releases\.herdr\.dev/core/install\.sh' "$fx/herdr-core"
    printf '%s\t%s\n' 'astral\.sh/uv/install\.sh' "$fx/uv"
    printf '%s\t%s\n' 'opencode\.ai/v2/install' "$fx/opencode"
    printf '%s\t%s\n' 'bun\.sh/install' "$fx/bun"
    printf '%s\t%s\n' 'api\.github\.com/repos/nvm-sh/nvm/releases/latest' "$fx/nvm.json"
    printf '%s\t%s\n' 'nvm-sh/nvm/.*/install\.sh' "$fx/nvm"
    printf '%s\t%s\n' 'ohmyzsh/ohmyzsh/master/tools/install\.sh' "$fx/omz"
    printf '%s\t%s\n' 'nvim-lua/kickstart\.nvim/master/init\.lua$' "$fx/kickstart"
    printf '%s\t%s\n' 'cli\.github\.com/packages/githubcli-archive-keyring\.gpg' "$fx/key"
    printf '%s\t%s\n' 'download\.docker\.com/linux/.*/gpg' "$fx/key"
    for tool in lazygit lazydocker procs glow; do
      printf '%s\t%s\n' "api\\.github\\.com/repos/.*/$tool/releases/latest" "$fx/$tool.json"
      printf '%s\t%s\n' "/$tool/releases/download/v9.9.9/checksums\\.txt" "$fx/$tool.sums"
    done
    printf '%s\t%s\n' 'lazygit_9\.9\.9_linux_x86_64\.tar\.gz' "$fx/lazygit_9.9.9_linux_x86_64.tar.gz"
    printf '%s\t%s\n' 'lazydocker_9\.9\.9_Linux_x86_64\.tar\.gz' "$fx/lazydocker_9.9.9_Linux_x86_64.tar.gz"
    printf '%s\t%s\n' 'procs-v9\.9\.9-x86_64-linux\.zip' "$fx/procs-v9.9.9-x86_64-linux.zip"
    printf '%s\t%s\n' 'glow_9\.9\.9_Linux_x86_64\.tar\.gz' "$fx/glow_9.9.9_Linux_x86_64.tar.gz"
  } > "$map"
  export SHIM_CURL_MAP="$map"
}

# --- update-check helpers (used by tests/test_updates*.sh) ---

upd_ready() {
  setup_home; setup_env_shims; write_os_release ubuntu debian noble
  unset XDG_CACHE_HOME SHIM_FAIL SHIM_APT_UPGRADABLE
  : > "$APT_SOURCES_DIR/github-cli.list"
  make_tools_ok
  rm -f "$TEST_HOME/bin/lazygit" "$TEST_HOME/bin/lazydocker" "$TEST_HOME/bin/procs" "$HOME/.local/bin/glow" "$HOME/.nvm/node/bin/tree-sitter"
  export TMPDIR="$TEST_HOME/tmp"; mkdir -p "$TMPDIR"
  FX="$TEST_HOME/fx"; mkdir -p "$FX"
  export SHIM_CURL_MAP="$FX/map"; : > "$SHIM_CURL_MAP"
  CACHE="$HOME/.cache/dotfiles"
}

# run_upd <install.sh args>: no --only (the update modes refuse it); PATH is the shims plus a copy of
# /usr/bin without the tools under test.
run_upd() {
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"
  ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  if [ ! -L /bin ]; then ln -s /bin/* "$sb"/ 2>/dev/null || true; fi
  for n in $HIDDEN_CMDS; do rm -f "$sb/$n"; done
  set +e
  # shellcheck disable=SC2034 # OUT and RC are read by the tests that call this helper
  OUT="$(env PATH="$TEST_HOME/bin:$sb" CONTEXT7_API_KEY=dummy "${UPD_INSTALL:-$REPO_ROOT/install.sh}" "$@" 2>&1)"
  # shellcheck disable=SC2034 # read by the calling tests
  RC=$?
  set -e
}
calls() { cat "$TEST_HOME/calls.log"; }

# shim_bin <name> <stdout text>: an installed tool that prints <text> for any arguments.
shim_bin() {
  printf '#!/bin/sh\necho "%s"\n' "$2" > "$TEST_HOME/bin/$1"; chmod +x "$TEST_HOME/bin/$1"
}

# upd_release <tool> <repo> <tag> <asset name>: release JSON with one asset (the binary prints "<tool>-new").
upd_release() {
  local tool="$1" repo="$2" tag="$3" name="$4" dir="$FX/$1-d"
  mkdir -p "$dir"
  printf '#!/bin/sh\necho %s-new\n' "$tool" > "$dir/$tool"; chmod +x "$dir/$tool"
  case "$name" in
    *.zip) (cd "$dir" && zip -q "$FX/$name" "$tool") ;;
    *) tar -czf "$FX/$name" -C "$dir" "$tool" ;;
  esac
  printf '{"tag_name":"%s","assets":[{"name":"%s","browser_download_url":"https://github.com/%s/releases/download/%s/%s"}]}\n' \
    "$tag" "$name" "$repo" "$tag" "$name" > "$FX/$tool.json"
  printf '%s\t%s\n' "download/$tag/${name//./\\.}\$" "$FX/$name" >> "$SHIM_CURL_MAP"
  printf '%s\t%s\n' "api\\.github\\.com/repos/$repo/releases/latest\$" "$FX/$tool.json" >> "$SHIM_CURL_MAP"
}
upd_lazygit() { upd_release lazygit jesseduffield/lazygit "$1" "lazygit_${1#v}_linux_x86_64.tar.gz"; }
upd_lazydocker() { upd_release lazydocker jesseduffield/lazydocker "$1" "lazydocker_${1#v}_Linux_x86_64.tar.gz"; }
upd_procs() { upd_release procs dalance/procs "$1" "procs-$1-x86_64-linux.zip"; }

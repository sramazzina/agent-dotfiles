# Env-component test helpers. Sourced by env tests after tests/lib.sh and setup_home.
# Shims record "<name> <args>" in $TEST_HOME/calls.log and never touch the real system.
# Knobs (exported before run_install): SHIM_UNAME (default x86_64), SHIM_INSTALLED (space list,
# dpkg-query), SHIM_CURL_BODY/SHIM_CURL_MATCH (curl installer text, optional URL substring filter), SHIM_CURL_API_BODY (JSON for api.github.com URLs), SHIM_CURL_MAP (URL-regex<TAB>fixture-path file; unmapped URLs exit 22), SHIM_NO_UNIVERSE (1: apt-cache policy shows no universe), SHIM_FAIL (space list of shim names that exit 1), SHIM_LOGIN_SHELL (shell field of the getent shim, default /usr/bin/zsh).

setup_env_shims() {
  local name
  : > "$TEST_HOME/calls.log"
  # Hermetic apt locations (the real /etc/apt is never read or written)
  export APT_SOURCES_DIR="$TEST_HOME/apt/sources.list.d" APT_KEYRINGS_DIR="$TEST_HOME/apt/keyrings"
  mkdir -p "$APT_SOURCES_DIR" "$APT_KEYRINGS_DIR"
  for name in sudo apt-get apt-cache dpkg-query add-apt-repository curl git chsh getent uname usermod gpg; do
    cat > "$TEST_HOME/bin/$name" <<SHIM
#!/usr/bin/env bash
echo "$name \$*" >> "$TEST_HOME/calls.log"
case " \${SHIM_FAIL:-} " in *" $name "*) exit 1 ;; esac
case "$name" in
  curl)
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
  apt-cache)
    # \`apt-cache policy\` lists the universe component unless SHIM_NO_UNIVERSE=1
    [ "\${SHIM_NO_UNIVERSE:-}" = 1 ] || echo "        500 http://archive.ubuntu.com/ubuntu noble/universe amd64 Packages" ;;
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
HIDDEN_CMDS="bat batcat fd fdfind docker gh nvim lazygit lazydocker procs"
run_install_clean_path() {
  local sb="$TEST_HOME/cleanbin" n
  mkdir -p "$sb"
  ln -s /usr/bin/* "$sb"/ 2>/dev/null || true
  if [ ! -L /bin ]; then ln -s /bin/* "$sb"/ 2>/dev/null || true; fi
  for n in $HIDDEN_CMDS; do rm -f "$sb/$n"; done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$sb" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" --only env "$@" 2>&1)"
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
  printf 'nvm() { echo "lts/iron -> v20.18.0"; }\n' > "$HOME/.nvm/nvm.sh"
  make_shell_ok
  local t
  for t in nvim lazygit lazydocker procs; do
    printf '#!/bin/sh\n' > "$TEST_HOME/bin/$t"; chmod +x "$TEST_HOME/bin/$t"
  done
}

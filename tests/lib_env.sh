# Env-component test helpers. Sourced by env tests after tests/lib.sh and setup_home.
# Shims record "<name> <args>" in $TEST_HOME/calls.log and never touch the real system.
# Knobs (exported before run_install): SHIM_UNAME (default x86_64), SHIM_INSTALLED (space list,
# dpkg-query), SHIM_NO_UNIVERSE (1: apt-cache policy shows no universe), SHIM_FAIL (space list of shim names that exit 1).

setup_env_shims() {
  local name
  : > "$TEST_HOME/calls.log"
  for name in sudo apt-get apt-cache dpkg-query add-apt-repository curl git chsh getent uname usermod gpg; do
    cat > "$TEST_HOME/bin/$name" <<SHIM
#!/usr/bin/env bash
echo "$name \$*" >> "$TEST_HOME/calls.log"
case " \${SHIM_FAIL:-} " in *" $name "*) exit 1 ;; esac
case "$name" in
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

# Like run_install, but PATH is a copy of /usr/bin without bat/batcat/fd/fdfind, so the host's
# own commands cannot hide the links under test.
run_install_clean_path() {
  local sb="$TEST_HOME/cleanbin" f n
  mkdir -p "$sb"
  for f in /usr/bin/*; do
    n="${f##*/}"
    case "$n" in bat|batcat|fd|fdfind) continue ;; esac
    [ -e "$sb/$n" ] || ln -s "$f" "$sb/$n"
  done
  set +e
  OUT="$(env PATH="$TEST_HOME/bin:$sb" CONTEXT7_API_KEY=dummy "$REPO_ROOT/install.sh" --only env "$@" 2>&1)"
  RC=$?
  set -e
}

# All packages of the shipped list, space separated (for SHIM_INSTALLED).
all_pkgs() { grep -v '^[[:space:]]*\(#\|$\)' "$REPO_ROOT/packages/apt.txt" | tr '\n' ' '; }

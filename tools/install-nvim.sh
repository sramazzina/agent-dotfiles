#!/usr/bin/env bash
# =============================================================================
# install-nvim.sh — Install / update / remove Neovim from the official binaries
#
# Supports: Linux Mint / Ubuntu / Debian / DGX OS (DGX Spark), x86_64 and arm64.
#
# Layout:
#   /opt/nvim-vX.Y.Z-linux-<arch>/     one directory per version
#   /opt/nvim -> nvim-vX.Y.Z-...       active version (symlink, easy rollback)
#   /usr/local/bin/nvim -> /opt/nvim/bin/nvim
#
# Quick usage:
#   ./install-nvim.sh                  # latest stable
#   ./install-nvim.sh -v 0.12.6        # exact version
#   ./install-nvim.sh --deps           # + git, ripgrep, fd, build-essential...
#   ./install-nvim.sh --uninstall
#
# Optional environment variables:
#   GITHUB_TOKEN   avoids the GitHub API rate limit (60 requests/hour)
#   http_proxy / https_proxy  honored by curl/wget
# =============================================================================
set -Eeuo pipefail

VERSION="latest"
PREFIX="/opt"
BINDIR="/usr/local/bin"
MANDIR="/usr/local/share/man/man1"
REMOVE_APT=0
INSTALL_DEPS=0
FORCE=0
KEEP=2
ACTION="install"
MIN_GLIBC="2.31"   # minimum for the official builds (neovim/neovim)

# --- output -------------------------------------------------------------------
if [ -t 1 ]; then C_B=$'\033[1;34m'; C_Y=$'\033[1;33m'; C_R=$'\033[1;31m'; C_G=$'\033[1;32m'; C_0=$'\033[0m'
else C_B=""; C_Y=""; C_R=""; C_G=""; C_0=""; fi
log()  { printf '%s==>%s %s\n' "$C_B" "$C_0" "$*"; }
ok()   { printf '%s[ok]%s %s\n' "$C_G" "$C_0" "$*"; }
warn() { printf '%s[!]%s %s\n' "$C_Y" "$C_0" "$*" >&2; }
die()  { printf '%s[x]%s %s\n' "$C_R" "$C_0" "$*" >&2; exit 1; }

usage() {
  cat <<EOF
Usage: $(basename "$0") [options]

  -v, --version VER   version to install (e.g. 0.12.6). Default: latest
  -p, --prefix DIR    installation directory. Default: /opt
  -b, --bindir DIR    where to create the 'nvim' link. Default: /usr/local/bin
      --deps          also install git, ripgrep, fd-find, curl, unzip,
                      build-essential (via apt)
      --remove-apt    remove the apt packages neovim/neovim-runtime
      --keep N        previous versions to keep. Default: 2
  -f, --force         reinstall even if the version is already present
      --uninstall     remove the installations made by this script
  -h, --help          show this help
EOF
}

# --- arguments ----------------------------------------------------------------
while [ $# -gt 0 ]; do
  case "$1" in
    -v|--version) VERSION="${2:?missing version}"; shift 2 ;;
    -p|--prefix)  PREFIX="${2:?missing directory}"; shift 2 ;;
    -b|--bindir)  BINDIR="${2:?missing directory}"; shift 2 ;;
    --deps)       INSTALL_DEPS=1; shift ;;
    --remove-apt) REMOVE_APT=1; shift ;;
    --keep)       KEEP="${2:?missing number}"; shift 2 ;;
    -f|--force)   FORCE=1; shift ;;
    --uninstall)  ACTION="uninstall"; shift ;;
    -h|--help)    usage; exit 0 ;;
    *) usage; die "Unknown option: $1" ;;
  esac
done
[[ "$KEEP" =~ ^[0-9]+$ ]] || die "--keep requires a number"
PREFIX="${PREFIX%/}"; BINDIR="${BINDIR%/}"

# --- privileges ----------------------------------------------------------------
if [ "$(id -u)" -eq 0 ]; then SUDO=""
elif command -v sudo >/dev/null 2>&1; then SUDO="sudo"
else die "Root privileges are required (run as root or install sudo)"; fi

# --- platform --------------------------------------------------------------
[ "$(uname -s)" = "Linux" ] || die "This script supports Linux only"
case "$(uname -m)" in
  x86_64|amd64)  ARCH="x86_64" ;;
  aarch64|arm64) ARCH="arm64" ;;
  *) die "Unsupported architecture: $(uname -m)" ;;
esac
ASSET="nvim-linux-${ARCH}.tar.gz"
DIRNAME="nvim-linux-${ARCH}"

# --- uninstall ----------------------------------------------------------------
if [ "$ACTION" = "uninstall" ]; then
  log "Removing Neovim from $PREFIX"
  if [ -L "$BINDIR/nvim" ] && [[ "$(readlink "$BINDIR/nvim")" == "$PREFIX/nvim"* ]]; then
    $SUDO rm -f "$BINDIR/nvim"
  fi
  if [ -L "$MANDIR/nvim.1" ] && [[ "$(readlink "$MANDIR/nvim.1")" == "$PREFIX/nvim"* ]]; then
    $SUDO rm -f "$MANDIR/nvim.1"
  fi
  [ -L "$PREFIX/nvim" ] && $SUDO rm -f "$PREFIX/nvim"
  shopt -s nullglob
  for d in "$PREFIX"/nvim-v*-linux-*; do $SUDO rm -rf "$d"; done
  ok "Neovim removed (the configuration in ~/.config/nvim was not touched)"
  exit 0
fi

# --- optional dependencies -----------------------------------------------------
if [ "$INSTALL_DEPS" -eq 1 ]; then
  command -v apt-get >/dev/null 2>&1 || die "--deps is supported only on systems with apt"
  log "Installing dependencies via apt"
  $SUDO apt-get update -qq
  $SUDO env DEBIAN_FRONTEND=noninteractive apt-get install -y -qq \
    ca-certificates curl tar gzip git ripgrep fd-find unzip build-essential
  # On Debian/Ubuntu the fd binary is called 'fdfind'
  if ! command -v fd >/dev/null 2>&1 && command -v fdfind >/dev/null 2>&1; then
    $SUDO ln -sf "$(command -v fdfind)" "$BINDIR/fd"
  fi
fi

# --- basic tools --------------------------------------------------------
for t in tar gzip sha256sum; do
  command -v "$t" >/dev/null 2>&1 || die "Missing command: $t"
done
if command -v curl >/dev/null 2>&1; then DL="curl"
elif command -v wget >/dev/null 2>&1; then DL="wget"
else die "curl or wget is required (or rerun with --deps)"; fi

fetch() {  # fetch URL [DEST]  — without DEST it writes to stdout
  local url="$1" out="${2:--}" use_auth=0 rc cfg
  if [[ "$url" == https://api.github.com/* ]] && [ -n "${GITHUB_TOKEN:-}" ]; then use_auth=1; fi
  # The token never goes on argv (visible in ps): curl reads the header from a pipe,
  # wget reads it from a private (0600) config file that is removed right after.
  if [ "$DL" = "curl" ]; then
    if [ "$use_auth" = 1 ]; then
      curl -fsSL --retry 3 --connect-timeout 15 -H @<(printf 'Authorization: Bearer %s' "$GITHUB_TOKEN") -o "$out" "$url"
    else
      curl -fsSL --retry 3 --connect-timeout 15 -o "$out" "$url"
    fi
  elif [ "$use_auth" = 1 ]; then
    cfg="$(umask 077; mktemp)" || return 1
    printf 'header = Authorization: Bearer %s\n' "$GITHUB_TOKEN" > "$cfg"
    WGETRC="$cfg" wget -q --tries=3 --timeout=15 -O "$out" "$url"; rc=$?
    rm -f "$cfg"
    return "$rc"
  else
    wget -q --tries=3 --timeout=15 -O "$out" "$url"
  fi
}

# --- glibc --------------------------------------------------------------------
GLIBC="$(getconf GNU_LIBC_VERSION 2>/dev/null | awk '{print $2}')" || true
[ -n "$GLIBC" ] || die "glibc not detected (musl/Alpine?): use the distribution package manager"
REPO="neovim/neovim"
if ! printf '%s\n%s\n' "$MIN_GLIBC" "$GLIBC" | sort -V -C; then
  warn "glibc $GLIBC < $MIN_GLIBC: using the UNSUPPORTED builds from neovim/neovim-releases"
  REPO="neovim/neovim-releases"
fi

# --- version and checksum resolution via the GitHub API --------------------------
if [ "$VERSION" = "latest" ]; then
  API="https://api.github.com/repos/${REPO}/releases/latest"
  TAG=""
else
  TAG="v${VERSION#v}"
  API="https://api.github.com/repos/${REPO}/releases/tags/${TAG}"
fi

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

DIGEST=""
if fetch "$API" "$TMP/release.json" 2>/dev/null; then
  if command -v python3 >/dev/null 2>&1; then
    read -r TAG_API DIGEST < <(python3 -I - "$TMP/release.json" "$ASSET" <<'PY'
import json, sys
r = json.load(open(sys.argv[1]))
d = next((a.get("digest") or "" for a in r.get("assets", []) if a.get("name") == sys.argv[2]), "")
print(r.get("tag_name", ""), d[7:] if d.startswith("sha256:") else "-")
PY
    ) || true
  else
    TAG_API="$(sed -n 's/.*"tag_name": *"\([^"]*\)".*/\1/p' "$TMP/release.json" | head -n1)"
    DIGEST="$(awk -v a="\"$ASSET\"" '
      index($0, "\"name\": " a) {f=1}
      f && /"digest":/ { if (match($0, /sha256:[0-9a-f]+/)) print substr($0, RSTART+7, RLENGTH-7); exit }
    ' "$TMP/release.json")"
  fi
  [ "${DIGEST:-}" = "-" ] && DIGEST=""
  [ -n "${TAG_API:-}" ] && TAG="$TAG_API"
else
  [ "$VERSION" != "latest" ] && warn "GitHub API not reachable (rate limit?): continuing without checksum"
  [ "$VERSION" = "latest" ]  && warn "GitHub API not reachable: downloading 'latest' without checksum"
fi

if [ -n "$TAG" ]; then
  URL="https://github.com/${REPO}/releases/download/${TAG}/${ASSET}"
else
  URL="https://github.com/${REPO}/releases/latest/download/${ASSET}"
fi

# --- already installed? ----------------------------------------------------------
CURRENT=""
if [ -x "$BINDIR/nvim" ]; then
  CURRENT="$("$BINDIR/nvim" --version 2>/dev/null | awk 'NR==1{print $2}')" || true
fi
if [ -n "$TAG" ] && [ "$CURRENT" = "$TAG" ] && [ "$FORCE" -eq 0 ]; then
  ok "Neovim $TAG is already installed in $BINDIR/nvim (use --force to reinstall)"
  exit 0
fi

# --- download, verification, extraction ------------------------------------------
log "Downloading ${TAG:-latest} for linux-${ARCH} from ${REPO}"
fetch "$URL" "$TMP/$ASSET" || die "Download failed: $URL"

if [ -n "$DIGEST" ]; then
  echo "${DIGEST}  $TMP/$ASSET" | sha256sum -c --status \
    || die "SHA256 checksum INVALID: download corrupted or tampered with"
  ok "SHA256 checksum verified"
else
  warn "Checksum not available: SHA256 verification skipped"
fi

mkdir "$TMP/x"
tar -xzf "$TMP/$ASSET" -C "$TMP/x" --no-same-owner
NVIM_NEW="$TMP/x/$DIRNAME/bin/nvim"
[ -x "$NVIM_NEW" ] || die "Unexpected archive: missing $DIRNAME/bin/nvim"

# Smoke test before touching the system (catches glibc problems)
REAL_TAG="$("$NVIM_NEW" --version 2>/dev/null | awk 'NR==1{print $2}')" \
  || die "The downloaded binary does not start on this system (glibc $GLIBC)"
[ -n "$REAL_TAG" ] || die "Cannot read the version of the downloaded binary"
if [ "$CURRENT" = "$REAL_TAG" ] && [ "$FORCE" -eq 0 ]; then
  ok "Neovim $REAL_TAG is already installed in $BINDIR/nvim (use --force to reinstall)"
  exit 0
fi

# --- installation ------------------------------------------------------------
DEST="$PREFIX/nvim-${REAL_TAG}-linux-${ARCH}"
if [ -e "$PREFIX/nvim" ] && [ ! -L "$PREFIX/nvim" ]; then
  die "$PREFIX/nvim exists and is not a symlink: move it before continuing"
fi

log "Installing into $DEST"
$SUDO mkdir -p "$PREFIX" "$BINDIR" "$MANDIR"
$SUDO rm -rf "$DEST"
$SUDO mv "$TMP/x/$DIRNAME" "$DEST"
$SUDO chown -R 0:0 "$DEST"
$SUDO chmod -R u=rwX,go=rX "$DEST"

$SUDO ln -sfn "$DEST" "$PREFIX/nvim"
$SUDO ln -sfn "$PREFIX/nvim/bin/nvim" "$BINDIR/nvim"
[ -f "$DEST/share/man/man1/nvim.1" ] && $SUDO ln -sfn "$PREFIX/nvim/share/man/man1/nvim.1" "$MANDIR/nvim.1"

# --- cleanup of old versions -------------------------------------------------
mapfile -t OLD < <(find "$PREFIX" -maxdepth 1 -type d -name "nvim-v*-linux-${ARCH}" ! -path "$DEST" | sort -V)
if [ "${#OLD[@]}" -gt "$KEEP" ]; then
  for d in "${OLD[@]:0:${#OLD[@]}-KEEP}"; do
    log "Removing previous version: $d"
    $SUDO rm -rf "$d"
  done
fi

# --- apt packages / previous manual installations ------------------------
if command -v dpkg-query >/dev/null 2>&1 && dpkg-query -W -f='${Status}' neovim 2>/dev/null | grep -q "install ok installed"; then
  if [ "$REMOVE_APT" -eq 1 ]; then
    log "Removing the apt package neovim"
    $SUDO env DEBIAN_FRONTEND=noninteractive apt-get remove -y -qq neovim neovim-runtime || true
  else
    warn "The apt package 'neovim' (/usr/bin/nvim) is also installed. Use --remove-apt to remove it."
  fi
fi
[ -d "$PREFIX/$DIRNAME" ] && warn "Found a manual installation in $PREFIX/$DIRNAME: you can remove it (and any PATH entries in ~/.bashrc)"

# --- summary ----------------------------------------------------------------
hash -r 2>/dev/null || true
ok "Installed: $("$BINDIR/nvim" --version | head -n1)  [$BINDIR/nvim -> $DEST]"
RESOLVED="$(command -v nvim || true)"
if [ -n "$RESOLVED" ] && [ "$RESOLVED" != "$BINDIR/nvim" ]; then
  warn "In PATH 'nvim' resolves to $RESOLVED, not to $BINDIR/nvim: check the PATH order"
fi
[ -n "$CURRENT" ] && [ "$CURRENT" != "$REAL_TAG" ] && log "Updated from $CURRENT to $REAL_TAG"
exit 0

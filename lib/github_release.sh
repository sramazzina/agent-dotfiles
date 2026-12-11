# GitHub release helpers. Sourced, not executed.

# Prints the JSON of the latest release of <owner/repo>. Uses GITHUB_TOKEN when set (rate limit).
# The token goes to curl as a header file (-H @<(...)), never on the command line, so it is not visible
# in `ps` on a shared machine. Returns non-zero when the API call fails.
gh_latest_release_json() {
  local url="https://api.github.com/repos/$1/releases/latest"
  if [ -n "${GITHUB_TOKEN:-}" ]; then
    curl -fsSL --max-time 30 -H @<(printf 'Authorization: Bearer %s' "$GITHUB_TOKEN") "$url"
  else
    curl -fsSL --max-time 30 "$url"
  fi
}

# Prints the tag of the latest release of <owner/repo>.
# Returns non-zero when the API call fails or the tag is empty or null.
gh_latest_tag() {
  local json tag
  json="$(gh_latest_release_json "$1")" || return 1
  tag="$(printf '%s' "$json" | jq -r '.tag_name // empty')" || return 1
  [ -n "$tag" ] || return 1
  printf '%s\n' "$tag"
}

# Prints the browser_download_url of the first asset of the latest release of <owner/repo> whose name
# matches the jq (Oniguruma) regex. Returns 1 when the API call or the JSON parse fails, 2 when no
# asset matches.
gh_latest_asset_url() {
  local json url
  json="$(gh_latest_release_json "$1")" || return 1
  url="$(printf '%s' "$json" | jq -r --arg re "$2" '[.assets[]? | select(.name | test($re))][0].browser_download_url // empty')" || return 1
  [ -n "$url" ] || return 2
  printf '%s\n' "$url"
}

# install_release_binary <url> <binary-name> <dest-dir> [<checksum-url>]
# Downloads <url> (.tar.gz or .zip) into a temp dir, verifies its sha256 against <checksum-url> when
# given (a checksums.txt style file with "<hash>  <asset-name>" lines, or a single-hash .sha256 file),
# extracts, and installs <binary-name> into <dest-dir> with mode 755. The temp dir is always removed.
# On failure the short reason is left in GH_RELEASE_ERROR (global) so that the caller can log it, and
# the return code is non-zero.
GH_RELEASE_ERROR=""
install_release_binary() {
  local url="$1" bin="$2" dest="$3" sums_url="${4:-}" tmp rc=0
  GH_RELEASE_ERROR=""
  tmp="$(mktemp -d)" || { GH_RELEASE_ERROR="no temp dir"; return 1; }
  _install_release_binary_in "$url" "$bin" "$dest" "$sums_url" "$tmp" || rc=$?
  rm -rf "$tmp"
  return "$rc"
}

_install_release_binary_in() {
  local url="$1" bin="$2" dest="$3" sums_url="$4" tmp="$5"
  local name="${url##*/}" want got found
  local file="$tmp/$name"
  curl -fsSL "$url" -o "$file" || { GH_RELEASE_ERROR="download failed"; return 1; }
  if [ -n "$sums_url" ]; then
    curl -fsSL "$sums_url" -o "$tmp/sums" || { GH_RELEASE_ERROR="checksum download failed"; return 1; }
    want="$(awk -v n="$name" '$2 == n || $2 == "*" n { print $1; exit }' "$tmp/sums")"
    [ -n "$want" ] || want="$(awk 'NF == 1 { print $1; exit }' "$tmp/sums")"
    [ -n "$want" ] || { GH_RELEASE_ERROR="no checksum for $name"; return 1; }
    got="$(sha256sum "$file" | awk '{ print $1 }')" || { GH_RELEASE_ERROR="sha256sum failed"; return 1; }
    [ "$got" = "$want" ] || { GH_RELEASE_ERROR="checksum mismatch"; return 1; }
  fi
  mkdir -p "$tmp/x"
  case "$name" in
    *.tar.gz|*.tgz) tar -xzf "$file" -C "$tmp/x" || { GH_RELEASE_ERROR="extract failed"; return 1; } ;;
    *.zip) unzip -q "$file" -d "$tmp/x" || { GH_RELEASE_ERROR="extract failed"; return 1; } ;;
    *) GH_RELEASE_ERROR="unknown archive type"; return 1 ;;
  esac
  found="$(find "$tmp/x" -type f -name "$bin" | head -n 1)"
  [ -n "$found" ] || { GH_RELEASE_ERROR="$bin not in archive"; return 1; }
  mkdir -p "$dest" || { GH_RELEASE_ERROR="cannot create $dest"; return 1; }
  install -m 755 "$found" "$dest/$bin" || { GH_RELEASE_ERROR="install failed"; return 1; }
}

# gh_release_tool_apply <tool> <repo> <x86_64-regex> <aarch64-regex> <checksum-regex-or-empty>
# Shared apply for the release tools: picks the asset for $ENV_ARCH, resolves the checksum asset when
# the release publishes one, installs into ~/.local/bin. Failures log "failed: tool_<tool> (reason)"
# (env_step adds the plain "failed: tool_<tool>" and sets FAILED=1) and return 1.
gh_release_tool_apply() {
  local tool="$1" repo="$2" re url sums="" rc=0
  case "$ENV_ARCH" in aarch64) re="$4" ;; *) re="$3" ;; esac
  url="$(gh_latest_asset_url "$repo" "$re")" || rc=$?
  if [ "$rc" = 2 ]; then log "failed: tool_${tool//-/_} (no $ENV_ARCH asset)"; return 1; fi
  if [ "$rc" != 0 ]; then log "failed: tool_${tool//-/_} (release lookup failed)"; return 1; fi
  if [ -n "${5:-}" ]; then
    rc=0; sums="$(gh_latest_asset_url "$repo" "$5")" || rc=$?
    # rc 2 = this release publishes no checksum file
    if [ "$rc" = 1 ]; then log "failed: tool_${tool//-/_} (release lookup failed)"; return 1; fi
  fi
  if ! install_release_binary "$url" "$tool" "$HOME/.local/bin" "$sums"; then
    log "failed: tool_${tool//-/_} ($GH_RELEASE_ERROR)"
    return 1
  fi
}

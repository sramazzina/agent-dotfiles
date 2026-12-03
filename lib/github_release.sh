# GitHub release helpers. Sourced, not executed.

# Prints the tag of the latest release of <owner/repo>. Uses GITHUB_TOKEN when set (rate limit).
# Returns non-zero when the API call fails or the tag is empty or null.
gh_latest_tag() {
  local repo="$1" json tag
  local auth=()
  [ -z "${GITHUB_TOKEN:-}" ] || auth=(-H "Authorization: Bearer $GITHUB_TOKEN")
  json="$(curl -fsSL ${auth[@]+"${auth[@]}"} "https://api.github.com/repos/$repo/releases/latest")" || return 1
  tag="$(printf '%s' "$json" | jq -r '.tag_name // empty')" || return 1
  [ -n "$tag" ] || return 1
  printf '%s\n' "$tag"
}

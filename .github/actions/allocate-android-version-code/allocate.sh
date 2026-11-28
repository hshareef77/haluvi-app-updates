#!/usr/bin/env bash
set -euo pipefail

: "${PACKAGE_NAME:?package-name is required}"
: "${MINIMUM_VERSION_CODE:?minimum-version-code is required}"
: "${GH_TOKEN:?github-token is required}"
repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
[[ "$PACKAGE_NAME" =~ ^[A-Za-z][A-Za-z0-9_.]+$ ]] || { echo "Invalid applicationId." >&2; exit 1; }
[[ "$MINIMUM_VERSION_CODE" =~ ^[0-9]+$ ]] || { echo "Invalid minimum versionCode." >&2; exit 1; }
minimum="$MINIMUM_VERSION_CODE"
version_branch="android-version-catalog"
version_ref="refs/heads/$version_branch"

ensure_branch() {
  local existing default_branch head_sha
  existing=$(gh api "repos/$repo/git/ref/heads/$version_branch" 2>/dev/null || true)
  if [[ -n "$existing" ]]; then return; fi
  default_branch=$(gh api "repos/$repo" --jq '.default_branch')
  head_sha=$(gh api "repos/$repo/git/ref/heads/$default_branch" --jq '.object.sha')
  gh api "repos/$repo/git/refs" -X POST -f ref="$version_ref" -f sha="$head_sha" >/dev/null || true
  gh api "repos/$repo/git/ref/heads/$version_branch" >/dev/null
}

floor_code=0
floor_url="https://raw.githubusercontent.com/hshareef77/haluvi-app-updates/main/distribution/version-floors/$PACKAGE_NAME.json"
floor_json=$(curl --fail --silent --show-error --location --max-time 15 "$floor_url" 2>/dev/null || true)
if [[ -n "$floor_json" ]]; then
  floor_code=$(jq -r --arg p "$PACKAGE_NAME" 'select(.packageName==$p) | .versionCode // 0' <<<"$floor_json")
fi
if (( floor_code + 1 > minimum )); then minimum=$((floor_code + 1)); fi

ensure_branch
path="repos/$repo/contents/version-catalog.json"
for attempt in 1 2 3 4 5; do
  existing=$(gh api "$path?ref=$version_branch" 2>/dev/null || true)
  sha=""
  catalog='{"schemaVersion":1,"applications":{}}'
  if [[ -n "$existing" ]]; then
    sha=$(jq -r '.sha' <<<"$existing")
    catalog=$(jq -r '.content' <<<"$existing" | tr -d '\n' | base64 --decode)
  fi
  previous=$(jq -r --arg p "$PACKAGE_NAME" '.applications[$p].versionCode // 0' <<<"$catalog")
  next=$((previous + 1))
  if (( next < minimum )); then next="$minimum"; fi
  if (( next > 2100000000 )); then echo "Android versionCode limit reached." >&2; exit 1; fi
  updated=$(jq --arg p "$PACKAGE_NAME" --argjson code "$next" \
    '.schemaVersion=1 | .applications=(.applications // {}) | .applications[$p].versionCode=$code' \
    <<<"$catalog")
  payload=$(jq -n --arg message "Reserve $PACKAGE_NAME Android version code $next" \
    --arg branch "$version_branch" --arg sha "$sha" \
    --arg content "$(printf '%s' "$updated" | base64 -w0)" \
    '{message:$message,branch:$branch,content:$content} + (if $sha=="" then {} else {sha:$sha} end)')
  if gh api "$path" -X PUT --input - <<<"$payload" >/dev/null; then
    echo "version_code=$next" >> "$GITHUB_OUTPUT"
    echo "ANDROID_VERSION_CODE=$next" >> "$GITHUB_ENV"
    echo "Reserved Android version code $next for $PACKAGE_NAME."
    exit 0
  fi
  echo "Version catalog conflict; rereading before retry $attempt." >&2
done
echo "Unable to reserve a unique Android version code after five attempts." >&2
exit 1

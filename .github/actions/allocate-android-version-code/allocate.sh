#!/usr/bin/env bash
set -euo pipefail

: "${PACKAGE_NAME:?package-name is required}"
: "${MINIMUM_VERSION_CODE:?minimum-version-code is required}"
: "${GH_TOKEN:?github-token is required}"
repo="${GITHUB_REPOSITORY:?GITHUB_REPOSITORY is required}"
api="https://api.github.com"
headers=(--header "Authorization: Bearer $GH_TOKEN" --header 'Accept: application/vnd.github+json' --header 'X-GitHub-Api-Version: 2022-11-28')
[[ "$PACKAGE_NAME" =~ ^[A-Za-z][A-Za-z0-9_.]+$ ]] || { echo "Invalid applicationId." >&2; exit 1; }
[[ "$MINIMUM_VERSION_CODE" =~ ^[0-9]+$ ]] || { echo "Invalid minimum versionCode." >&2; exit 1; }
minimum="$MINIMUM_VERSION_CODE"

api_request() {
  local method="$1" path="$2" output="$3" payload="${4:-}"
  if [[ -n "$payload" ]]; then
    curl --silent --show-error --location --max-time 25 "${headers[@]}" \
      --header 'Content-Type: application/json' --request "$method" \
      --data "$payload" --output "$output" --write-out '%{http_code}' "$api/$path"
  else
    curl --silent --show-error --location --max-time 25 "${headers[@]}" \
      --request "$method" --output "$output" --write-out '%{http_code}' "$api/$path"
  fi
}

floor_file="$RUNNER_TEMP/android-version-floor-response.json"
floor_path="repos/hshareef77/haluvi-app-updates/contents/distribution/version-floors/$PACKAGE_NAME.json?ref=main"
floor_http=$(api_request GET "$floor_path" "$floor_file")
floor_code=0
case "$floor_http" in
  200)
    floor_encoded=$(jq -er '.content | strings' "$floor_file" | tr -d '\n')
    floor_json=$(printf '%s' "$floor_encoded" | base64 --decode)
    floor_package=$(jq -er '.packageName | strings' <<<"$floor_json")
    [[ "$floor_package" == "$PACKAGE_NAME" ]] || { echo "Version-floor package identity mismatch." >&2; exit 1; }
    floor_code=$(jq -er '.versionCode | numbers' <<<"$floor_json")
    ;;
  404) ;;
  *) echo "Unable to read the public Android version floor (HTTP $floor_http)." >&2; cat "$floor_file" >&2; exit 1 ;;
esac
if (( floor_code + 1 > minimum )); then minimum=$((floor_code + 1)); fi

version_branch="android-version-catalog"
ref_path="repos/$repo/git/ref/heads/$version_branch"
ref_file="$RUNNER_TEMP/android-version-ref.json"
ref_http=$(api_request GET "$ref_path" "$ref_file")
if [[ "$ref_http" == "404" ]]; then
  repo_file="$RUNNER_TEMP/android-version-repo.json"
  repo_http=$(api_request GET "repos/$repo" "$repo_file")
  [[ "$repo_http" == "200" ]] || { echo "Unable to read repository settings (HTTP $repo_http)." >&2; cat "$repo_file" >&2; exit 1; }
  default_branch=$(jq -er '.default_branch | strings' "$repo_file")
  default_ref_file="$RUNNER_TEMP/android-version-default-ref.json"
  default_http=$(api_request GET "repos/$repo/git/ref/heads/$default_branch" "$default_ref_file")
  [[ "$default_http" == "200" ]] || { echo "Unable to find default branch $default_branch (HTTP $default_http)." >&2; cat "$default_ref_file" >&2; exit 1; }
  base_sha=$(jq -er '.object.sha | strings' "$default_ref_file")
  create_ref=$(jq -n --arg ref "refs/heads/$version_branch" --arg sha "$base_sha" '{ref:$ref,sha:$sha}')
  create_file="$RUNNER_TEMP/android-version-create-ref.json"
  create_http=$(api_request POST "repos/$repo/git/refs" "$create_file" "$create_ref")
  if [[ "$create_http" != "201" ]]; then
    # A parallel workflow may have created this branch after our initial check.
    ref_http=$(api_request GET "$ref_path" "$ref_file")
    [[ "$ref_http" == "200" ]] || { echo "Unable to create persistent version catalog branch (HTTP $create_http)." >&2; cat "$create_file" >&2; exit 1; }
  fi
elif [[ "$ref_http" != "200" ]]; then
  echo "Unable to inspect persistent version catalog branch (HTTP $ref_http)." >&2
  cat "$ref_file" >&2
  exit 1
fi

contents_path="repos/$repo/contents/version-catalog.json"
for attempt in 1 2 3 4 5; do
  catalog_file="$RUNNER_TEMP/android-version-catalog.json"
  catalog_http=$(api_request GET "$contents_path?ref=$version_branch" "$catalog_file")
  sha=""
  catalog='{"schemaVersion":1,"applications":{}}'
  if [[ "$catalog_http" == "200" ]]; then
    sha=$(jq -er '.sha | strings' "$catalog_file")
    encoded=$(jq -er '.content | strings' "$catalog_file" | tr -d '\n')
    catalog=$(printf '%s' "$encoded" | base64 --decode)
    jq -e '.applications | objects' <<<"$catalog" >/dev/null || { echo "Persistent version catalog is invalid." >&2; exit 1; }
  elif [[ "$catalog_http" != "404" ]]; then
    echo "Unable to read persistent version catalog (HTTP $catalog_http)." >&2
    cat "$catalog_file" >&2
    exit 1
  fi
  previous=$(jq -r --arg p "$PACKAGE_NAME" '.applications[$p].versionCode // 0' <<<"$catalog")
  [[ "$previous" =~ ^[0-9]+$ ]] || { echo "Persistent version code is invalid." >&2; exit 1; }
  next=$((previous + 1))
  if (( next < minimum )); then next="$minimum"; fi
  if (( next > 2100000000 )); then echo "Android versionCode limit reached." >&2; exit 1; fi
  updated=$(jq --arg p "$PACKAGE_NAME" --argjson code "$next" \
    '.schemaVersion=1 | .applications=(.applications // {}) | .applications[$p].versionCode=$code' <<<"$catalog")
  encoded=$(printf '%s' "$updated" | base64 -w0)
  payload=$(jq -n --arg message "Reserve $PACKAGE_NAME Android version code $next" \
    --arg branch "$version_branch" --arg sha "$sha" --arg content "$encoded" \
    '{message:$message,branch:$branch,content:$content} + (if $sha=="" then {} else {sha:$sha} end)')
  write_file="$RUNNER_TEMP/android-version-write.json"
  write_http=$(api_request PUT "$contents_path" "$write_file" "$payload")
  if [[ "$write_http" == "200" || "$write_http" == "201" ]]; then
    echo "version_code=$next" >> "$GITHUB_OUTPUT"
    echo "ANDROID_VERSION_CODE=$next" >> "$GITHUB_ENV"
    echo "Reserved Android version code $next for $PACKAGE_NAME."
    exit 0
  fi
  if [[ "$write_http" != "409" && "$write_http" != "422" ]]; then
    echo "Unable to reserve Android version code (HTTP $write_http)." >&2
    cat "$write_file" >&2
    exit 1
  fi
  echo "Version catalog conflict; rereading before retry $attempt." >&2
done
echo "Unable to reserve a unique Android version code after five attempts." >&2
exit 1

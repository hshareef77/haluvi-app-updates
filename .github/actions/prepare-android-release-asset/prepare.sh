#!/usr/bin/env bash
set -euo pipefail
: "${ARTIFACT_PATH:?artifact-path is required}"
: "${APPLICATION_NAME:?application-name is required}"
: "${PACKAGE_NAME:?package-name is required}"
: "${VERSION_CODE:?version-code is required}"
test -s "$ARTIFACT_PATH" || { echo "Android build output is missing or empty." >&2; exit 1; }
[[ "$VERSION_CODE" =~ ^[1-9][0-9]*$ ]] || { echo "Allocated versionCode is invalid." >&2; exit 1; }
slug=$(printf '%s' "$APPLICATION_NAME" | sed -E 's/[^A-Za-z0-9]+/-/g;s/^-|-$//g')
[[ -n "$slug" ]] || { echo "Application name cannot be used for an asset filename." >&2; exit 1; }
# Every release must keep the Developer Hub updater: a build without it can never be offered a later
# update, so people would silently stay on that version. The check reads the packaged manifest, so it
# also holds after code shrinking.
check_updater() {
  local manifest_text="$1"
  if [[ "${REQUIRE_UPDATER:-true}" == "false" ]]; then
    echo "Updater check skipped (require-updater: false)."
    return 0
  fi
  grep -Fq "${PACKAGE_NAME}.haluviupdates" <<<"$manifest_text" || {
    echo "::error::This build does not contain the Haluvi updater (no ${PACKAGE_NAME}.haluviupdates provider). Build from the branch that includes the Developer Hub updater; people who install this build would never be offered later updates." >&2
    exit 1
  }
  grep -Fq "android.permission.REQUEST_INSTALL_PACKAGES" <<<"$manifest_text" || {
    echo "::error::This build does not request REQUEST_INSTALL_PACKAGES, so the Haluvi updater could not install updates." >&2
    exit 1
  }
  echo "Haluvi updater present."
}
ext="${ARTIFACT_PATH##*.}"
ext=$(printf '%s' "$ext" | tr '[:upper:]' '[:lower:]')
if [[ "$ext" == "apk" ]]; then
  build_tools="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-}/build-tools}"
  aapt=$(find "$build_tools" -type f -name aapt 2>/dev/null | sort -V | tail -1)
  apksigner=$(find "$build_tools" -type f -name apksigner 2>/dev/null | sort -V | tail -1)
  [[ -x "$aapt" && -x "$apksigner" ]] || { echo "Android aapt and apksigner are required." >&2; exit 1; }
  metadata=$("$aapt" dump badging "$ARTIFACT_PATH")
  actual_package=$(sed -n "s/^package: name='\([^']*\)'.*/\1/p" <<<"$metadata" | head -1)
  actual_code=$(sed -n "s/^package:.*versionCode='\([^']*\)'.*/\1/p" <<<"$metadata" | head -1)
  actual_name=$(sed -n "s/^package:.*versionName='\([^']*\)'.*/\1/p" <<<"$metadata" | head -1)
  [[ "$actual_package" == "$PACKAGE_NAME" ]] || { echo "APK package mismatch: $actual_package" >&2; exit 1; }
  [[ "$actual_code" == "$VERSION_CODE" ]] || { echo "APK versionCode mismatch: expected $VERSION_CODE, got $actual_code" >&2; exit 1; }
  [[ -n "$actual_name" ]] || { echo "APK has no versionName." >&2; exit 1; }
  if [[ -n "${EXPECTED_VERSION_NAME:-}" && "$actual_name" != "$EXPECTED_VERSION_NAME" ]]; then
    echo "APK versionName mismatch: expected $EXPECTED_VERSION_NAME, got $actual_name" >&2; exit 1
  fi
  manifest_tree=$("$aapt" dump xmltree "$ARTIFACT_PATH" AndroidManifest.xml)
  check_updater "$manifest_tree"
  cert_output=$("$apksigner" verify --verbose --print-certs "$ARTIFACT_PATH")
  cert=$(sed -n 's/.*certificate SHA-256 digest: //p' <<<"$cert_output" | head -1 | tr -d ' :' | tr '[:upper:]' '[:lower:]')
  [[ -n "$cert" ]] || { echo "APK signature could not be verified." >&2; exit 1; }
  if [[ -n "${EXPECTED_CERT_SHA256:-}" ]]; then
    expected=$(printf '%s' "$EXPECTED_CERT_SHA256" | tr -d ' :' | tr '[:upper:]' '[:lower:]')
    [[ "$cert" == "$expected" ]] || { echo "APK signing certificate mismatch." >&2; exit 1; }
  fi
elif [[ "$ext" == "aab" ]]; then
  bundletool_jar="$RUNNER_TEMP/bundletool-all-1.18.3.jar"
  if [[ ! -s "$bundletool_jar" ]]; then
    curl --fail --silent --show-error --location --max-time 60 \
      https://github.com/google/bundletool/releases/download/1.18.3/bundletool-all-1.18.3.jar \
      --output "$bundletool_jar"
  fi
  manifest=$(java -jar "$bundletool_jar" dump manifest --bundle "$ARTIFACT_PATH" --module base)
  check_updater "$manifest"
  metadata=$(python3 -c 'import sys,xml.etree.ElementTree as E; r=E.fromstring(sys.stdin.read()); a="{http://schemas.android.com/apk/res/android}"; print(r.attrib.get("package","")); print(r.attrib.get(a+"versionCode","")); print(r.attrib.get(a+"versionName",""))' <<<"$manifest")
  actual_package=$(sed -n '1p' <<<"$metadata")
  actual_code=$(sed -n '2p' <<<"$metadata")
  actual_name=$(sed -n '3p' <<<"$metadata")
  [[ "$actual_package" == "$PACKAGE_NAME" && "$actual_code" == "$VERSION_CODE" && -n "$actual_name" ]] || { echo "AAB package/version metadata mismatch." >&2; exit 1; }
  [[ -z "${EXPECTED_VERSION_NAME:-}" || "$actual_name" == "$EXPECTED_VERSION_NAME" ]] || { echo "AAB versionName mismatch." >&2; exit 1; }
  jarsigner -verify -strict "$ARTIFACT_PATH" >/dev/null
  if [[ -n "${EXPECTED_CERT_SHA256:-}" ]]; then
    actual_cert=$(keytool -printcert -jarfile "$ARTIFACT_PATH" | awk -F': ' '/SHA256:/{gsub(":","",$2); print tolower($2); exit}')
    expected_cert=$(printf '%s' "$EXPECTED_CERT_SHA256" | tr -d ' :' | tr '[:upper:]' '[:lower:]')
    [[ "$actual_cert" == "$expected_cert" ]] || { echo "AAB signing certificate mismatch." >&2; exit 1; }
  fi
else
  echo "Expected an .apk or .aab artifact." >&2; exit 1
fi
variant=""
if [[ -n "${VARIANT:-}" ]]; then variant="-$VARIANT"; fi
filename="${slug}-v${actual_name}${variant}.${ext}"
mkdir -p "$RUNNER_TEMP/standard-android-release"
cp "$ARTIFACT_PATH" "$RUNNER_TEMP/standard-android-release/$filename"
sha=$(sha256sum "$RUNNER_TEMP/standard-android-release/$filename" | awk '{print $1}')
echo "asset_path=$RUNNER_TEMP/standard-android-release/$filename" >> "$GITHUB_OUTPUT"
echo "asset_name=$filename" >> "$GITHUB_OUTPUT"
echo "version_name=$actual_name" >> "$GITHUB_OUTPUT"
echo "sha256=$sha" >> "$GITHUB_OUTPUT"
echo "Verified $APPLICATION_NAME v$actual_name, versionCode $VERSION_CODE, SHA-256 $sha"

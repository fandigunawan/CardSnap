#!/usr/bin/env bash
set -euo pipefail

usage() {
    echo "Usage: $0 <keystore-path> <key-alias>" >&2
    echo "Set KEYSTORE_PASSWORD and KEY_PASSWORD in the environment before running." >&2
    exit 2
}

[[ $# -eq 2 ]] || usage

keystore=$(realpath "$1")
alias_name=$2
: "${KEYSTORE_PASSWORD:?Set KEYSTORE_PASSWORD in the environment}"
: "${KEY_PASSWORD:?Set KEY_PASSWORD in the environment}"

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
android_dir=$(cd -- "$script_dir/.." && pwd)
apk_input="$android_dir/app/build/outputs/apk/release/app-release-unsigned.apk"
aab_input="$android_dir/app/build/outputs/bundle/release/app-release.aab"
signed_dir="$android_dir/app/build/outputs/signed"

command -v apksigner >/dev/null 2>&1 || { echo "apksigner not found; install Android build-tools and add it to PATH." >&2; exit 1; }
command -v jarsigner >/dev/null 2>&1 || { echo "jarsigner not found; install a JDK and add it to PATH." >&2; exit 1; }
[[ -f "$keystore" ]] || { echo "Keystore not found: $keystore" >&2; exit 1; }
[[ -f "$apk_input" ]] || { echo "Unsigned APK not found: $apk_input (run ./gradlew assembleRelease first)." >&2; exit 1; }
[[ -f "$aab_input" ]] || { echo "AAB not found: $aab_input (run ./gradlew bundleRelease first)." >&2; exit 1; }

mkdir -p "$signed_dir"
apksigner sign \
    --ks "$keystore" \
    --ks-key-alias "$alias_name" \
    --ks-pass env:KEYSTORE_PASSWORD \
    --key-pass env:KEY_PASSWORD \
    --out "$signed_dir/app-release.apk" \
    "$apk_input"
jarsigner \
    -keystore "$keystore" \
    -storepass:env KEYSTORE_PASSWORD \
    -keypass:env KEY_PASSWORD \
    -signedjar "$signed_dir/app-release.aab" \
    "$aab_input" \
    "$alias_name"

apksigner verify "$signed_dir/app-release.apk"
jarsigner -verify "$signed_dir/app-release.aab"
echo "Signed APK and AAB written to: $signed_dir"

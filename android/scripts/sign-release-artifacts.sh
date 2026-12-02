#!/usr/bin/env bash
set -euo pipefail

usage() {
    cat >&2 <<USAGE
Usage: $0 [keystore-path] [key-alias]

If omitted, the script uses:
  Keystore: android/app/build/outputs/keystore/release.keystore
  Alias:    cardsnap-release

If the keystore does not exist, the script creates it. Set KEYSTORE_PASSWORD
and optionally KEY_PASSWORD in the environment, or enter them at the prompts.
USAGE
    exit 2
}

[[ $# -le 2 ]] || usage

script_dir=$(cd -- "$(dirname -- "${BASH_SOURCE[0]}")" && pwd)
android_dir=$(cd -- "$script_dir/.." && pwd)
keystore_arg=${1:-"$android_dir/app/build/outputs/keystore/release.keystore"}
alias_name=${2:-cardsnap-release}
apk_input="$android_dir/app/build/outputs/apk/release/app-release-unsigned.apk"
aab_input="$android_dir/app/build/outputs/bundle/release/app-release.aab"
signed_dir="$android_dir/app/build/outputs/signed"
aligned_apk="$signed_dir/app-release-aligned.apk"

# Resolve the path even when the keystore has not been created yet.
if [[ "$keystore_arg" = /* ]]; then
    keystore_dir=$(dirname -- "$keystore_arg")
    keystore_name=$(basename -- "$keystore_arg")
else
    keystore_dir=$(dirname -- "$PWD/$keystore_arg")
    keystore_name=$(basename -- "$keystore_arg")
fi
mkdir -p "$keystore_dir"
keystore="$(cd -- "$keystore_dir" && pwd)/$keystore_name"

read_password() {
    local variable_name=$1 prompt=$2 value
    read -r -s -p "$prompt" value
    printf '\n' >&2
    [[ -n "$value" ]] || { echo "Password must not be empty." >&2; exit 1; }
    printf -v "$variable_name" '%s' "$value"
}

if [[ -z "${KEYSTORE_PASSWORD:-}" ]]; then
    read_password KEYSTORE_PASSWORD "Enter keystore password: "
    export KEYSTORE_PASSWORD
fi
if [[ -z "${KEY_PASSWORD:-}" ]]; then
    KEY_PASSWORD=$KEYSTORE_PASSWORD
    export KEY_PASSWORD
fi

command -v apksigner >/dev/null 2>&1 || { echo "apksigner not found; install Android build-tools and add it to PATH." >&2; exit 1; }
command -v zipalign >/dev/null 2>&1 || { echo "zipalign not found; install Android build-tools and add it to PATH." >&2; exit 1; }
command -v jarsigner >/dev/null 2>&1 || { echo "jarsigner not found; install a JDK and add it to PATH." >&2; exit 1; }
command -v keytool >/dev/null 2>&1 || { echo "keytool not found; install a JDK and add it to PATH." >&2; exit 1; }
[[ -f "$apk_input" ]] || { echo "Unsigned APK not found: $apk_input (run ./gradlew assembleRelease first)." >&2; exit 1; }
[[ -f "$aab_input" ]] || { echo "AAB not found: $aab_input (run ./gradlew bundleRelease first)." >&2; exit 1; }

if [[ ! -e "$keystore" ]]; then
    echo "No keystore found; creating one at: $keystore" >&2
    umask 077
    keytool -genkeypair \
        -keystore "$keystore" \
        -storetype JKS \
        -storepass:env KEYSTORE_PASSWORD \
        -keypass:env KEY_PASSWORD \
        -alias "$alias_name" \
        -keyalg RSA \
        -keysize 2048 \
        -validity 10000 \
        -dname "CN=CardSnap"
    echo "Back up this keystore and keep its passwords safe. You must reuse this key to publish app updates." >&2
fi
[[ -f "$keystore" ]] || { echo "Keystore is not a regular file: $keystore" >&2; exit 1; }

mkdir -p "$signed_dir"
# Align before signing. Modifying an APK after signing would invalidate its signature.
zipalign -f -p 4 "$apk_input" "$aligned_apk"
zipalign -c -v 4 "$aligned_apk"
apksigner sign \
    --ks "$keystore" \
    --ks-key-alias "$alias_name" \
    --ks-pass env:KEYSTORE_PASSWORD \
    --key-pass env:KEY_PASSWORD \
    --out "$signed_dir/app-release.apk" \
    "$aligned_apk"
jarsigner \
    -keystore "$keystore" \
    -storepass:env KEYSTORE_PASSWORD \
    -keypass:env KEY_PASSWORD \
    -signedjar "$signed_dir/app-release.aab" \
    "$aab_input" \
    "$alias_name"

apksigner verify "$signed_dir/app-release.apk"
jarsigner -verify "$signed_dir/app-release.aab"
echo "Signed, zipaligned APK and signed AAB written to: $signed_dir"

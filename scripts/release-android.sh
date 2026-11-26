#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"
tools="$ANDROID_HOME/build-tools/34.0.0"
keystore="${KPB_ANDROID_KEYSTORE:-$HOME/.android/kpb-remote-release.p12}"
alias="${KPB_ANDROID_KEY_ALIAS:-kpb-remote}"

if [[ ! -f "$keystore" ]]; then
    printf '找不到 KPB Remote 发布签名密钥：%s\n' "$keystore" >&2
    exit 1
fi
signing_password="${KPB_ANDROID_KEYSTORE_PASSWORD:-}"
unset KPB_ANDROID_KEYSTORE_PASSWORD
if [[ -z "$signing_password" ]]; then
    signing_password=$(security find-generic-password -a "$(id -un)" \
        -s 'KPB Remote Android release signing' -w)
fi

gradle -p "$root/android" :app:assembleRelease -PkpbArm64
unsigned="$root/android/app/build/kpb-arm64/outputs/apk/release/app-release-unsigned.apk"
version=$("$tools/aapt" dump badging "$unsigned" | sed -n "s/^package:.* versionName='\([^']*\)'.*/\1/p")
: "${version:?无法读取 APK 版本}"

dist="$root/dist"
mkdir -p "$dist"
work=$(mktemp -d "$dist/.kpb-android-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT
name="KPB-Remote-$version-KPB-arm64.apk"

KPB_ANDROID_KEYSTORE_PASSWORD="$signing_password" "$tools/apksigner" sign \
    --ks "$keystore" --ks-key-alias "$alias" \
    --ks-pass env:KPB_ANDROID_KEYSTORE_PASSWORD --debuggable-apk-permitted false \
    --v4-signing-enabled false --out "$work/$name" "$unsigned"
"$tools/apksigner" verify --verbose --print-certs "$work/$name"
"$tools/zipalign" -c -p 4 "$work/$name"
mv -f "$work/$name" "$dist/$name"
printf '%s\n' "$dist/$name"

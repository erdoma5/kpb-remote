#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"

gradle -p "$root/android" :app:assembleDebug
mkdir -p "$root/dist"
cp "$root/android/app/build/outputs/apk/debug/app-debug.apk" "$root/dist/KPB-Remote-debug.apk"
printf '%s\n' "$root/dist/KPB-Remote-debug.apk"

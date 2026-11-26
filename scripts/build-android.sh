#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
export ANDROID_HOME="${ANDROID_HOME:-${ANDROID_SDK_ROOT:-$HOME/Library/Android/sdk}}"

build_dir="$root/android/app/build"
case "$#:${1-}" in
    0:) apk=KPB-Remote-debug.apk ;;
    1:--kpb)
        apk=KPB-Remote-arm64-debug.apk
        build_dir="$build_dir/kpb-arm64"
        set -- -PkpbArm64
        ;;
    *) printf 'Usage: %s [--kpb]\n' "$0" >&2; exit 64 ;;
esac

gradle -p "$root/android" :app:assembleDebug "$@"
mkdir -p "$root/dist"
cp "$build_dir/outputs/apk/debug/app-debug.apk" "$root/dist/$apk"
printf '%s\n' "$root/dist/$apk"

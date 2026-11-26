#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
case "$#:${1-}" in
    0:) format=zip ;;
    1:--dmg) format=dmg ;;
    1:--local-dmg) format=local-dmg ;;
    *) printf '用法：%s [--dmg | --local-dmg]\n' "$0" >&2; exit 64 ;;
esac

if [[ "$format" != local-dmg ]]; then
    : "${KPB_SIGN_IDENTITY:?请设置 Developer ID Application 签名身份}"
    : "${KPB_NOTARY_PROFILE:?请设置 notarytool 的钥匙串配置名}"
    if ! security find-identity -v -p codesigning | grep -Fq "\"$KPB_SIGN_IDENTITY\""; then
        printf '钥匙串中未找到指定的有效签名身份。\n' >&2
        exit 1
    fi
fi
export KPB_UNIVERSAL=1
dist="$root/dist"
mkdir -p "$dist"
work=$(mktemp -d "$dist/.kpb-mac-release.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

if [[ "$format" == zip ]]; then
    KPB_RELEASE=1 "$root/scripts/build-mac.sh"
    app="${KPB_MAC_APP_PATH:-$dist/KPB Remote.app}"
    /usr/bin/ditto -c -k --keepParent "$app" "$work/submission.zip"
    xcrun notarytool submit "$work/submission.zip" --keychain-profile "$KPB_NOTARY_PROFILE" --wait
    xcrun stapler staple "$app"
    xcrun stapler validate "$app"
    /usr/bin/ditto -c -k --keepParent "$app" "$work/distribution.zip"
    mv -f "$work/distribution.zip" "$dist/KPBRemote-notarized.zip"
    printf '%s\n' "$dist/KPBRemote-notarized.zip"
    exit
fi

mkdir "$work/image"
app="$work/image/KPB Remote.app"
if [[ "$format" == local-dmg ]]; then
    KPB_RELEASE=0 KPB_SIGN_IDENTITY=- KPB_MAC_APP_PATH="$app" "$root/scripts/build-mac.sh"
else
    KPB_RELEASE=1 KPB_MAC_APP_PATH="$app" "$root/scripts/build-mac.sh"
fi
ln -s /Applications "$work/image/Applications"

version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$app/Contents/Info.plist")
name="KPB-Remote-$version-macOS"
if [[ "$format" == local-dmg ]]; then name="$name-unnotarized"; fi
image="$work/$name.dmg"
hdiutil create -quiet -volname 'KPB Remote' -srcfolder "$work/image" -format UDZO "$image"
if [[ "$format" == dmg ]]; then
    codesign --sign "$KPB_SIGN_IDENTITY" --timestamp --identifier app.kpb.remote.diskimage "$image"
    xcrun notarytool submit "$image" --keychain-profile "$KPB_NOTARY_PROFILE" --wait
    xcrun stapler staple "$image"
    xcrun stapler validate "$image"
    codesign --verify --strict "$image"
fi
hdiutil verify -quiet "$image"
mv -f "$image" "$dist/$name.dmg"
printf '%s\n' "$dist/$name.dmg"

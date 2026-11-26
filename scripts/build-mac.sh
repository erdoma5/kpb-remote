#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
mac="$root/mac"
scratch="$mac/.build"
build=(--package-path "$mac" -c release)
if [[ "${KPB_UNIVERSAL:-0}" == "1" ]]; then
    scratch="$scratch/universal"
    build+=(--scratch-path "$scratch" --arch arm64 --arch x86_64)
fi
swift build "${build[@]}"
bin=$(swift build "${build[@]}" --show-bin-path)
app="${KPB_MAC_APP_PATH:-$root/dist/KPB Remote.app}"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Frameworks"
mkdir -p "$app/Contents/Resources"
executable="$app/Contents/MacOS/KPBRemote"
install -m 755 "$bin/KPBRemote" "$executable"
# SwiftPM may add an Xcode toolchain search path that Apple notarization rejects.
toolchain_rpaths=$(otool -l "$executable" | sed -nE \
    's|^[[:space:]]+path (/.*\/usr\/lib\/swift[^/]*\/macosx) \(offset [0-9]+\)$|\1|p' | sort -u)
while IFS= read -r rpath && [[ -n "$rpath" ]]; do
    xcrun install_name_tool -delete_rpath "$rpath" "$executable"
done <<< "$toolchain_rpaths"
cp "$mac/Info.plist" "$app/Contents/Info.plist"
cp "$mac/Resources/KPBRemote.icns" "$app/Contents/Resources/KPBRemote.icns"
ditto "$bin/LiveKitWebRTC.framework" "$app/Contents/Frameworks/LiveKitWebRTC.framework"
cp "$scratch/artifacts/webrtc-xcframework/LiveKitWebRTC/LiveKitWebRTC.xcframework/LICENSE" "$app/Contents/Resources/WebRTC-LICENSE"
ditto "$mac/Resources/KeyModel" "$app/Contents/Resources/KeyModel"
cp "$root/assets/kpb/KPB_Pocket_Block.glb" "$app/Contents/Resources/KeyModel/model.glb"
identity="${KPB_SIGN_IDENTITY:-}"
if [[ -z "$identity" ]]; then
    identity=$(security find-identity -v -p codesigning | sed -n 's/^[[:space:]]*[0-9][0-9]*)[[:space:]].*"\([^"]*\)"/\1/p' | head -n 1)
fi
if [[ -z "$identity" ]]; then
    identity="-"
    printf '%s\n' "警告：未找到签名身份，本次使用临时签名；重新构建后 macOS 可能要求重新授权。" >&2
fi
if [[ "${KPB_RELEASE:-0}" == "1" && "$identity" != Developer\ ID\ Application:* ]]; then
    printf '%s\n' "正式发布必须设置 KPB_SIGN_IDENTITY 为 Developer ID Application 签名身份。" >&2
    exit 1
fi
signature=(--force --sign "$identity")
if [[ "${KPB_RELEASE:-0}" == "1" ]]; then signature+=(--options runtime --timestamp); fi
codesign "${signature[@]}" "$app/Contents/Frameworks/LiveKitWebRTC.framework"
codesign "${signature[@]}" "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "签名身份：$identity"
printf '%s\n' "$app"

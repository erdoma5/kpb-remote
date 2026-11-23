#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
mac="$root/mac"
swift build --package-path "$mac" -c release
bin=$(swift build --package-path "$mac" -c release --show-bin-path)
app="${KPB_MAC_APP_PATH:-$root/dist/KPB Remote.app}"
mkdir -p "$app/Contents/MacOS"
mkdir -p "$app/Contents/Frameworks"
mkdir -p "$app/Contents/Resources"
install -m 755 "$bin/KPBRemote" "$app/Contents/MacOS/KPBRemote"
cp "$mac/Info.plist" "$app/Contents/Info.plist"
cp "$mac/Resources/KPBRemote.icns" "$app/Contents/Resources/KPBRemote.icns"
ditto "$bin/LiveKitWebRTC.framework" "$app/Contents/Frameworks/LiveKitWebRTC.framework"
cp "$mac/.build/artifacts/webrtc-xcframework/LiveKitWebRTC/LiveKitWebRTC.xcframework/LICENSE" "$app/Contents/Resources/WebRTC-LICENSE"
ditto "$mac/Resources/KeyModel" "$app/Contents/Resources/KeyModel"
cp "$root/assets/kpb/KPB_Atoms_White.glb" "$app/Contents/Resources/KeyModel/model.glb"
codesign --force --sign "${KPB_SIGN_IDENTITY:--}" "$app/Contents/Frameworks/LiveKitWebRTC.framework"
codesign --force --sign "${KPB_SIGN_IDENTITY:--}" "$app"
codesign --verify --deep --strict "$app"
printf '%s\n' "$app"

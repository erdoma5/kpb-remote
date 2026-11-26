#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
: "${KPB_SIGN_IDENTITY:?请设置 Developer ID Application 签名身份}"
: "${KPB_NOTARY_PROFILE:?请设置 notarytool 的钥匙串配置名}"
export KPB_RELEASE=1

"$root/scripts/build-mac.sh"
app="${KPB_MAC_APP_PATH:-$root/dist/KPB Remote.app}"
dist="$root/dist"
archive="$dist/KPBRemote-notarized.zip"
mkdir -p "$dist"
work=$(mktemp -d "$dist/.kpb-notary.XXXXXXXX")
trap 'rm -rf "$work"' EXIT

/usr/bin/ditto -c -k --keepParent "$app" "$work/submission.zip"
xcrun notarytool submit "$work/submission.zip" --keychain-profile "$KPB_NOTARY_PROFILE" --wait
xcrun stapler staple "$app"
xcrun stapler validate "$app"

/usr/bin/ditto -c -k --keepParent "$app" "$work/distribution.zip"
mv -f "$work/distribution.zip" "$archive"
printf '%s\n' "$archive"

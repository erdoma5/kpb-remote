#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
target="${KPB_MAC_INSTALL_PATH:-/Applications/KPB Remote.app}"
launch=true
case "${1:-}" in
    "") ;;
    --no-open) launch=false ;;
    *) printf '%s\n' "用法：$0 [--no-open]" >&2; exit 2 ;;
esac
if [[ $# -gt 1 || "$target" != /*.app || -L "$target" ]]; then
    printf '%s\n' "安装路径必须是绝对 .app 路径，且不能是符号链接。" >&2
    exit 2
fi

app_id() { /usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$1/Contents/Info.plist"; }
requirement() { codesign -d -r- "$1" 2>&1 | sed -n 's/^designated => //p'; }

id=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$root/mac/Info.plist")
parent=$(dirname "$target")
lock="$parent/.${target##*/}.install-lock"
mkdir "$lock"
work=""
replacing=false
was_running=false
cleanup_stage() {
    local result=$1
    if [[ -z "$work" ]]; then return; fi
    if [[ $result -ne 0 && "$replacing" == true ]]; then
        if [[ ! -e "$staged" && -e "$target" ]] && ! mv "$target" "$work/failed.app"; then
            printf '%s\n' "恢复失败，暂存目录保留在 $work" >&2
            return
        fi
        if [[ -e "$backup" ]] && ! mv "$backup" "$target"; then
            printf '%s\n' "恢复失败，旧版仍保存在 $backup" >&2
            return
        fi
    fi
    if [[ $result -ne 0 && "$launch" == true && "$was_running" == true ]]; then
        open "$target" || printf '%s\n' "旧版已恢复，请重新打开 $target" >&2
    fi
    rm -rf "$work"
}
trap 'cleanup_stage "$?"; rmdir "$lock"' EXIT
trap 'exit 130' INT
trap 'exit 143' TERM

previous_requirement=""
identity_override="${KPB_SIGN_IDENTITY:-}"
if [[ -e "$target" ]]; then
    if [[ "$(app_id "$target")" != "$id" ]]; then
        printf '%s\n' "安装位置已有其他应用：$target" >&2
        exit 1
    fi
    codesign --verify --deep --strict "$target"
    previous_requirement=$(requirement "$target")
    if [[ -z "$identity_override" ]]; then
        # Prefer the certificate already used by this installation.
        KPB_SIGN_IDENTITY=$(codesign -dv --verbose=4 "$target" 2>&1 | awk -F= '/^Authority=/ && !seen++ { print substr($0, 11) }')
        export KPB_SIGN_IDENTITY
    fi
fi

work=$(mktemp -d "$parent/.kpb-install.XXXXXXXX")
staged="$work/KPB Remote.app"
backup="$work/previous.app"

KPB_MAC_APP_PATH="$staged" "$root/scripts/build-mac.sh"
if [[ "$(app_id "$staged")" != "$id" ]]; then
    printf '%s\n' "构建产物的 Bundle ID 不正确。" >&2
    exit 1
fi
new_requirement=$(requirement "$staged")
if [[ -n "$previous_requirement" && "$previous_requirement" != "$new_requirement" ]]; then
    if [[ -z "$identity_override" ]]; then
        printf '%s\n' "签名要求与已安装版不同。要主动迁移签名，请明确设置 KPB_SIGN_IDENTITY。" >&2
        exit 1
    fi
    printf '%s\n' "签名已变更，macOS 可能要求重新授权。" >&2
fi

if [[ -e "$target" ]]; then
    was_running=$(/usr/bin/swift - "$target" <<'SWIFT'
import AppKit

let target = URL(fileURLWithPath: CommandLine.arguments[1]).resolvingSymlinksInPath().path
let running = NSWorkspace.shared.runningApplications.filter {
    $0.bundleURL?.resolvingSymlinksInPath().path == target
}
for app in running { _ = app.terminate() }
let deadline = Date().addingTimeInterval(5)
while running.contains(where: { !$0.isTerminated }) {
    guard Date() < deadline else { exit(1) }
    RunLoop.current.run(until: Date().addingTimeInterval(0.1))
}
print(!running.isEmpty)
SWIFT
)
fi
replacing=true
if [[ -e "$target" ]]; then mv "$target" "$backup"; fi
mv "$staged" "$target"
codesign --verify --deep --strict "$target"
if [[ "$launch" == true ]]; then open "$target"; fi

plist="$target/Contents/Info.plist"
version=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$plist")
build=$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$plist")
hash=$(shasum -a 256 "$target/Contents/MacOS/KPBRemote" | awk '{ print $1 }')
printf '已安装 %s (%s)\nSHA-256 %s\n%s\n' "$version" "$build" "$hash" "$target"

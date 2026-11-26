#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
export JAVA_HOME="${JAVA_HOME:-$(/usr/libexec/java_home -v 17)}"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

android="$root/android/app/src"
remote="$android/main/java/app/kpb/remote"
"$JAVA_HOME/bin/javac" -d "$work" "$remote/BridgeClient.java" "$remote/PairingCredential.java" \
    "$remote/RemoteInputController.java" "$remote/KeyPreviewInput.java" \
    "$android/test/java/app/kpb/remote/KeyPreviewFixture.java"
export KPB_KEY_PREVIEW_FIXTURE="$work"
swift test --package-path "$root/mac" --filter KeyPreviewSmokeTests

#!/bin/bash
set -euo pipefail

root=$(cd "$(dirname "$0")/.." && pwd)
swift test --package-path "$root/mac"

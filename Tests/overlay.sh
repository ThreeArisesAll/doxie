set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -O -whole-module-optimization -swift-version 5 Sources/{Geometry,Chase,Skeleton,Actions,Renderer,Overlay,Cursor}.swift Tests/Overlay/main.swift -o "$scratch/PanelTest"
"$scratch/PanelTest" "$PWD/Resources" "${1:-30}"

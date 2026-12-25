set -euo pipefail
cd "$(dirname "$0")"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -O -whole-module-optimization -swift-version 5 Sources/{Geometry,Chase,Skeleton,Actions,Renderer,Overlay}.swift Tests/main.swift -o "$scratch/DoxieTests"
"$scratch/DoxieTests" Resources

set -euo pipefail
cd "$(dirname "$0")/.."
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
xcrun swiftc -O -whole-module-optimization -swift-version 5 Sources/{Geometry,Chase,Skeleton,Actions,Renderer}.swift Tests/Metal/main.swift -o "$scratch/MetalTest"
"$scratch/MetalTest" "$PWD/Resources" "${1:-60}"

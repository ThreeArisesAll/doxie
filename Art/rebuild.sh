set -euo pipefail
cd "$(dirname "$0")/.."
dest="${1:-$PWD/build/Regenerated}"
mkdir -p "$dest"
dest=$(cd "$dest" && pwd)
if [[ "$dest" == "$PWD" ]]; then echo "请选择单独的生成目录，以保留可编辑的原件。"; exit 2; fi
blender="${BLENDER_BIN:-/Applications/Blender.app/Contents/MacOS/Blender}"
scratch=$(mktemp -d)
trap 'rm -rf "$scratch"' EXIT
mkdir -p "$dest/Art" "$dest/Resources"
cp Art/doxie.py "$dest/Art/"
cp Resources/Coat.metal "$dest/Resources/"
generator=("$blender" --background --factory-startup -noaudio --python-exit-code 1 --python "$dest/Art/doxie.py")
"${generator[@]}"
xcrun swiftc -swift-version 5 Sources/{Geometry,Chase,Skeleton,Actions,Renderer,Overlay,Cursor,Studio}.swift Tools/main.swift -o "$scratch/InspectAssets"
"$scratch/InspectAssets" "$dest/Resources" "$scratch"
iconutil -c icns -o "$dest/Resources/Doxie.icns" "$scratch/Doxie.iconset"
cp "$scratch/Doxie-3D.png" "$dest/"
"${generator[@]}" -- "$scratch/Actions.json"
"$blender" --background "$dest/Art/Biscuit.blend" -noaudio --python-exit-code 1 --python Tests/check_blend.py -- "$dest/Resources" "$scratch/Actions.json"
echo "$dest"

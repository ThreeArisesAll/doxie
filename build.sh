set -euo pipefail
cd "$(dirname "$0")"
destination="${1:-$PWD/build}"
mkdir -p "$destination"
stage=$(mktemp -d "$destination/.build.XXXXXX")
function cleanDoxieBuildDirectory() {
    if [[ -d "$stage/old.app" && ! -e "$destination/Doxie.app" ]]; then
        mv "$stage/old.app" "$destination/Doxie.app" || return
    fi
    rm -rf "$stage"
}
trap cleanDoxieBuildDirectory EXIT
app="$stage/Doxie.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
flags=(-O -whole-module-optimization -swift-version 5 -target "$(uname -m)-apple-macosx14.0")
if [[ "${PUBLIC_SYSTEM_ONLY:-0}" = 1 ]]; then flags+=(-D PUBLIC_SYSTEM_ONLY); fi
if [[ "${DIAGNOSTICS:-0}" = 1 ]]; then flags+=(-D DOXIE_DIAGNOSTICS); fi
if [[ "${QUICK:-0}" = 1 ]]; then flags+=(-Onone); fi
xcrun swiftc "${flags[@]}" Sources/*.swift -o "$app/Contents/MacOS/Doxie"
cp Info.plist "$app/Contents"
cp Resources/{Coat.metal,Doxie.json,Doxie.mesh,Doxie.icns} "$app/Contents/Resources/"
mkdir "$app/Contents/Resources/Sounds"
cp Resources/Sounds/{PawLeft,PawRight,Woof,WoofLight}.wav "$app/Contents/Resources/Sounds/"
if [[ -d Characters ]]; then
    mkdir -p "$app/Contents/Resources/Characters"
    for dir in Characters/*/; do
        if [[ -f "${dir}character.json" ]]; then
            cp -R "${dir%/}" "$app/Contents/Resources/Characters/"
        fi
    done
fi
plutil -lint "$app/Contents/Info.plist"
codesign --force --sign "${SIGN_IDENTITY:--}" --options runtime --timestamp=none "$app"
codesign --verify --deep --strict "$app"
if [[ -e "$destination/Doxie.app" ]]; then
    [[ "$(/usr/libexec/PlistBuddy -c 'Print :CFBundleIdentifier' "$destination/Doxie.app/Contents/Info.plist")" = studio.biscuit.Doxie ]]
    mv "$destination/Doxie.app" "$stage/old.app"
fi
mv "$app" "$destination/Doxie.app"
echo "$destination/Doxie.app"

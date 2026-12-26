#!/bin/zsh
set -eu
cd "$(dirname "$0")"
export MACOSX_DEPLOYMENT_TARGET=15.0
stage=$(mktemp -d /private/tmp/lupa.XXXXXX)
app="$stage/Lupa.app/Contents"
mkdir -p build/cache "$app/MacOS" "$app/Resources"
plutil -lint Info.plist
cp -X Info.plist "$app/"
swiftc -module-cache-path build/cache Icon.swift -o build/icon
build/icon "$app/Resources/Lupa.icns"
swiftc -swift-version 5 -module-cache-path build/cache -O Sources/*.swift -o "$app/MacOS/Lupa"
codesign --force --sign - "$stage/Lupa.app"
codesign --verify --strict "$stage/Lupa.app"
ditto -c -k --keepParent --norsrc "$stage/Lupa.app" Lupa.zip
ditto -x -k Lupa.zip "$stage/check"
codesign --verify --strict "$stage/check/Lupa.app"
ditto --norsrc "$stage/Lupa.app" Lupa.app
# A synced Documents folder can add Finder metadata to the local copy.
if xattr -p com.apple.FinderInfo Lupa.app >/dev/null 2>&1; then
    xattr -d com.apple.FinderInfo Lupa.app
fi
codesign --verify Lupa.app
echo "Lupa.app y Lupa.zip"

# Publicación solo en el proyecto local del autor.
if [[ "$PWD" == "$HOME/Documents/codex/Lupaa/Lupa-Guim" && "${PUBLICAR_GITHUB:-1}" == 1 ]]; then
    python3 "$HOME/Documents/codex/publicar-app.py" Lupa
fi

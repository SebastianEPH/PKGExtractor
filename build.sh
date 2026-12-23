#!/bin/zsh
# Compila "PKG Extractor.app" y su zip portable en build/.
set -e
cd ${0:A:h}
export MACOSX_DEPLOYMENT_TARGET=13.0
APP="build/PKG Extractor.app"

cargo build --release --locked --manifest-path engine/Cargo.toml
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
swiftc -O -parse-as-library -swift-version 5 -target arm64-apple-macos13.0 Sources/*.swift -o "$APP/Contents/MacOS/PKGExtractor"
cp engine/target/release/pkg-engine "$APP/Contents/MacOS/"
cp Resources/Info.plist "$APP/Contents/"
cp Resources/AppIcon.icns LICENSE THIRD_PARTY.md "$APP/Contents/Resources/"
codesign --force --sign - "$APP/Contents/MacOS/pkg-engine"
codesign --force --sign - "$APP"
rm -f build/PKG-Extractor-macOS-arm64.zip
ditto -c -k --keepParent "$APP" build/PKG-Extractor-macOS-arm64.zip
echo "Listo: $APP"

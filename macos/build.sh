#!/bin/sh
set -eu
cd "$(dirname "$0")"
build="$(mktemp -d)"
trap 'rm -rf "$build"' EXIT
app="$build/MoyuReader.app"
mkdir -p "$app/Contents/MacOS" dist
cp Info.plist "$app/Contents/"
cp -R Resources "$app/Contents/"
xcrun swiftc -sdk "${SDKROOT:-$(xcrun --sdk macosx --show-sdk-path)}" \
    -target arm64-apple-macosx12.0 -import-objc-header zip.h \
    Books.swift Keys.swift main.swift -larchive -o "$app/Contents/MacOS/MoyuReader"
codesign --force --sign - "$app"
codesign --verify --deep --strict "$app"
ditto -c -k --keepParent "$app" dist/MoyuReader-3.2.7-Mac.zip

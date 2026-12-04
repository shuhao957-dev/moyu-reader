#!/bin/bash
set -euo pipefail

cd "$(dirname "$0")"
sdk="$(xcrun --sdk macosx --show-sdk-path)"
stage="$(mktemp -d "${TMPDIR:-/tmp}/moyu-macos.XXXXXXXX")"
trap 'rm -rf "$stage"' EXIT
app="$stage/MoyuReader.app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources" build/macos-modules dist

/usr/bin/python3 - "$app/Contents/Resources/reader.html" <<'PY'
# Load only the shared HTML renderer. Building the native app requires no pip packages.
import ast
from pathlib import Path
from settings import get_settings_html
import sys

source = Path("reader.py")
tree = ast.parse(source.read_text(encoding="utf-8"), filename=str(source))
renderer = next(node for node in tree.body
                if isinstance(node, ast.FunctionDef) and node.name == "get_html")
namespace = {"get_settings_html": get_settings_html}
exec(compile(ast.Module(body=[renderer], type_ignores=[]), str(source), "exec"), namespace)
html = namespace["get_html"]()
html = html.replace('title="Ctrl+,"', 'title="⌘,"')
css = Path("macos/reader.css").read_text(encoding="utf-8")
html = html.replace("</head>", "<style>" + css + "</style></head>")
pages = Path("macos/pages.js").read_text(encoding="utf-8")
html = html.replace("</body>", "<script>" + pages + "</script></body>")
Path(sys.argv[1]).write_text(html, encoding="utf-8")
PY

cp macos/Info.plist "$app/Contents/Info.plist"
cp macos/MoyuReader.icns "$app/Contents/Resources/"
cp LICENSE "$app/Contents/Resources/LICENSE"
xcrun swiftc -O -target x86_64-apple-macos13.0 -sdk "$sdk" \
    -module-cache-path build/macos-modules -Xcc "-I$sdk/usr/include/libxml2" \
    macos/Books.swift macos/ReaderApp.swift -o "$app/Contents/MacOS/MoyuReader"
codesign --force --sign - "$app"
codesign --verify --strict "$app"
ditto "$app" dist/MoyuReader.app
ditto -c -k --keepParent "$app" "$stage/MoyuReader-2.1.6-mac-intel.zip"
mv "$stage/MoyuReader-2.1.6-mac-intel.zip" dist/

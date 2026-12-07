#!/bin/zsh
set -euo pipefail
cd "$(dirname "$0")"
mkdir -p .build/cache dist/拾句.app/Contents/MacOS dist/拾句.app/Contents/Resources
arch_name="$(uname -m)"
echo "正在编译拾句…"
xcrun swiftc -O -parse-as-library -target "${arch_name}-apple-macosx13.0" -module-cache-path .build/cache Sources/Shiju/Model.swift Sources/Shiju/CompactApp.swift -o dist/拾句.app/Contents/MacOS/Shiju
xcrun swiftc -module-cache-path .build/cache Tools/MakeIcon.swift -o .build/make-icon
.build/make-icon .build/AppIcon.iconset dist/拾句.app/Contents/Resources/AppIcon.icns
cp Resources/Info.plist dist/拾句.app/Contents/Info.plist
codesign --force --deep --sign - dist/拾句.app
echo "完成：dist/拾句.app"

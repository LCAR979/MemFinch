#!/bin/bash
set -eu
cd "$(dirname "$0")"
d=MemFinch.app/Contents
mkdir -p "$d/MacOS" "$d/Resources"
cp MemFinch.icns "$d/Resources/"
cat > "$d/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<plist version="1.0"><dict>
<key>CFBundleIconFile</key><string>MemFinch.icns</string>
<key>CFBundleIdentifier</key><string>local.memorylens.monitor</string>
<key>CFBundleName</key><string>内存透镜</string>
<key>CFBundleExecutable</key><string>MemFinch</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>CFBundleShortVersionString</key><string>0.1.1</string>
<key>CFBundleVersion</key><string>1</string>
<key>LSUIElement</key><true/>
</dict></plist>
PLIST
swiftc -target "$(uname -m)-apple-macosx14.0" -module-cache-path .cache -swift-version 5 -O -import-objc-header Probe.h *.swift -o "$d/MacOS/MemFinch"
codesign --force --sign - MemFinch.app

#!/usr/bin/env bash
set -euo pipefail
cd "$(dirname "$0")/../.."
output=.build/notch-audio
mkdir -p "$output/AudioProbe.app/Contents/MacOS"
flags=(-O -vfsoverlay Resources/SwiftToolchainOverlay.yaml -module-cache-path .build/module-cache-vfs)
swiftc "${flags[@]}" -target "$(uname -m)-apple-macosx13.0" Experiments/NotchAudio/NotchProbe.swift -o "$output/notch"
swiftc "${flags[@]}" -target "$(uname -m)-apple-macosx14.2" Experiments/NotchAudio/AudioProbe.swift -o "$output/AudioProbe.app/Contents/MacOS/AudioProbe"
cat > "$output/AudioProbe.app/Contents/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleIdentifier</key><string>com.marguerite.imaotobar.audio-feasibility</string>
<key>CFBundleName</key><string>ImaotoBar Audio Probe</string>
<key>CFBundleExecutable</key><string>AudioProbe</string>
<key>CFBundlePackageType</key><string>APPL</string>
<key>LSUIElement</key><true/>
<key>LSMinimumSystemVersion</key><string>14.2</string>
<key>NSAudioCaptureUsageDescription</key><string>仅为验证实时频谱，分析指定播放器输出，不保存音频。</string>
</dict></plist>
PLIST
codesign --force --sign - "$output/AudioProbe.app"

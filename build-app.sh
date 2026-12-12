#!/bin/zsh
set -eu
TASK_ROOT="$(cd "$(dirname "$0")" && pwd)"
APP_OUTPUT="${1:-$TASK_ROOT/dist/Q1 Keychron Controller.app}"
mkdir -p "$APP_OUTPUT/Contents/MacOS" "$APP_OUTPUT/Contents/Resources"
xcrun swiftc -swift-version 5 -target arm64-apple-macosx26.0 -O "$TASK_ROOT"/Sources/*.swift -o "$APP_OUTPUT/Contents/MacOS/Q1Glass" -framework SwiftUI -framework AppKit -framework IOKit -framework ServiceManagement -framework UserNotifications
cp "$TASK_ROOT/Info.plist" "$APP_OUTPUT/Contents/Info.plist"
cp "$TASK_ROOT/AppIcon.icns" "$APP_OUTPUT/Contents/Resources/AppIcon.icns"
xattr -dr com.apple.FinderInfo "$APP_OUTPUT" 2>/dev/null || true
xattr -dr com.apple.ResourceFork "$APP_OUTPUT" 2>/dev/null || true
codesign --force --sign - --identifier pt.bbacelar.q1glass "$APP_OUTPUT"
codesign --verify --deep --strict "$APP_OUTPUT"

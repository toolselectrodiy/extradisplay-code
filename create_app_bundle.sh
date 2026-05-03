#!/bin/zsh
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
BUILD_DIR="$ROOT_DIR/.build/release"
APP_DIR="$ROOT_DIR/dist/ExtraDisplay.app"
INSTALL_APP_DIR="/Applications/ExtraDisplay.app"
MACOS_DIR="$APP_DIR/Contents/MacOS"
FRAMEWORKS_DIR="$APP_DIR/Contents/Frameworks"

clear_signing_xattrs() {
  local target="$1"
  [[ -e "$target" ]] || return 0
  xattr -cr "$target"
  find "$target" -exec xattr -d com.apple.FinderInfo {} \; 2>/dev/null || true
  find "$target" -exec xattr -d com.apple.ResourceFork {} \; 2>/dev/null || true
  find "$target" -exec xattr -d com.apple.metadata:kMDItemFinderComment {} \; 2>/dev/null || true
  for _ in {1..5}; do
    xattr -d com.apple.FinderInfo "$target" 2>/dev/null || true
    sleep 0.1
  done
}

swift build -c release

mkdir -p "$MACOS_DIR"
mkdir -p "$APP_DIR/Contents/Resources"
mkdir -p "$FRAMEWORKS_DIR"

cp -X "$BUILD_DIR/ExtraDisplay" "$MACOS_DIR/ExtraDisplay"
WEBRTC_FRAMEWORK="$(find "$ROOT_DIR/.build" -path '*/release/LiveKitWebRTC.framework' -type d -print -quit)"
if [[ -z "$WEBRTC_FRAMEWORK" ]]; then
  WEBRTC_FRAMEWORK="$(find "$ROOT_DIR/.build/artifacts" -path '*/macos-arm64_x86_64/LiveKitWebRTC.framework' -type d -print -quit)"
fi
if [[ -n "$WEBRTC_FRAMEWORK" ]]; then
  rm -rf "$FRAMEWORKS_DIR/LiveKitWebRTC.framework"
  cp -RX "$WEBRTC_FRAMEWORK" "$FRAMEWORKS_DIR/LiveKitWebRTC.framework"
  install_name_tool -add_rpath "@executable_path/../Frameworks" "$MACOS_DIR/ExtraDisplay" 2>/dev/null || true
fi
if [[ -f "$ROOT_DIR/ExtraDisplay.icns" ]]; then
  cp -X "$ROOT_DIR/ExtraDisplay.icns" "$APP_DIR/Contents/Resources/ExtraDisplay.icns"
fi

/usr/libexec/PlistBuddy -c "Clear dict" "$APP_DIR/Contents/Info.plist" 2>/dev/null || true
/usr/libexec/PlistBuddy -c "Add :CFBundleDevelopmentRegion string en" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleExecutable string ExtraDisplay" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIdentifier string com.codex.ExtraDisplay" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleIconFile string ExtraDisplay" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleInfoDictionaryVersion string 6.0" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleName string ExtraDisplay" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundlePackageType string APPL" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleShortVersionString string 0.1" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :CFBundleVersion string 1" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :LSMinimumSystemVersion string 14.0" "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSAppleEventsUsageDescription string ExtraDisplay needs Apple event access when opening System Settings." "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSScreenCaptureUsageDescription string ExtraDisplay needs Screen Recording permission to stream the virtual extended display to the browser." "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSMicrophoneUsageDescription string ExtraDisplay does not use the microphone." "$APP_DIR/Contents/Info.plist"
/usr/libexec/PlistBuddy -c "Add :NSCameraUsageDescription string ExtraDisplay does not use the camera." "$APP_DIR/Contents/Info.plist"

clear_signing_xattrs "$APP_DIR"
clear_signing_xattrs "$FRAMEWORKS_DIR/LiveKitWebRTC.framework"
rm -rf "$APP_DIR/Contents/_CodeSignature"

if ! codesign --force --deep --sign - "$APP_DIR" >/dev/null; then
  sleep 1
  clear_signing_xattrs "$APP_DIR"
  clear_signing_xattrs "$FRAMEWORKS_DIR/LiveKitWebRTC.framework"
  xattr -d com.apple.FinderInfo "$APP_DIR" 2>/dev/null || true
  xattr -d com.apple.FinderInfo "$FRAMEWORKS_DIR/LiveKitWebRTC.framework" 2>/dev/null || true
  rm -rf "$APP_DIR/Contents/_CodeSignature"
  codesign --force --deep --sign - "$APP_DIR" >/dev/null
fi
sleep 1
clear_signing_xattrs "$APP_DIR"
clear_signing_xattrs "$FRAMEWORKS_DIR/LiveKitWebRTC.framework"
xattr -d com.apple.FinderInfo "$APP_DIR" 2>/dev/null || true
xattr -d com.apple.FinderInfo "$FRAMEWORKS_DIR/LiveKitWebRTC.framework" 2>/dev/null || true

rm -rf "$INSTALL_APP_DIR"
ditto --noextattr --noqtn "$APP_DIR" "$INSTALL_APP_DIR"
clear_signing_xattrs "$INSTALL_APP_DIR"
clear_signing_xattrs "$INSTALL_APP_DIR/Contents/Frameworks/LiveKitWebRTC.framework"
rm -rf "$INSTALL_APP_DIR/Contents/_CodeSignature"
codesign --force --deep --sign - "$INSTALL_APP_DIR" >/dev/null
codesign --verify --deep --strict --verbose=2 "$INSTALL_APP_DIR"

echo "Built app bundle at $APP_DIR"
echo "Installed clean app bundle at $INSTALL_APP_DIR"

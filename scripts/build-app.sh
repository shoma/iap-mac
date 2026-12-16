#!/usr/bin/env bash
set -euo pipefail

APP_NAME="IAP Desktop"
BUNDLE_NAME="IAPMac.app"
EXECUTABLE_NAME="IAPMac"
BUNDLE_ID="com.github.shoma.iap-mac"
BUILD_CONFIG="${BUILD_CONFIG:-release}"
OUTPUT_DIR="${OUTPUT_DIR:-dist}"

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "Building ${EXECUTABLE_NAME} (${BUILD_CONFIG})..."
swift build -c "$BUILD_CONFIG" --product "$EXECUTABLE_NAME"
BIN_PATH="$(swift build -c "$BUILD_CONFIG" --show-bin-path)/${EXECUTABLE_NAME}"

APP_DIR="${OUTPUT_DIR}/${BUNDLE_NAME}"
CONTENTS_DIR="${APP_DIR}/Contents"
MACOS_DIR="${CONTENTS_DIR}/MacOS"
RESOURCES_DIR="${CONTENTS_DIR}/Resources"

rm -rf "$APP_DIR"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "${MACOS_DIR}/${EXECUTABLE_NAME}"
chmod +x "${MACOS_DIR}/${EXECUTABLE_NAME}"

cat > "${CONTENTS_DIR}/Info.plist" <<EOF
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleDevelopmentRegion</key>
    <string>en</string>
    <key>CFBundleDisplayName</key>
    <string>${APP_NAME}</string>
    <key>CFBundleExecutable</key>
    <string>${EXECUTABLE_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleInfoDictionaryVersion</key>
    <string>6.0</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>0.1.0</string>
    <key>CFBundleVersion</key>
    <string>1</string>
    <key>LSMinimumSystemVersion</key>
    <string>14.0</string>
    <key>NSHighResolutionCapable</key>
    <true/>
</dict>
</plist>
EOF

# Ad-hoc codesign for local macOS execution
codesign --force --deep --sign - "$APP_DIR" >/dev/null 2>&1 || true

echo "Built macOS application bundle at: ${APP_DIR}"

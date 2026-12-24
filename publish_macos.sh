#!/bin/bash
# Publish macOS - Build and upload to TestFlight
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/scripts/app_dir.sh"
NLPA2_DIR="$APP_DIR"
GM_PSK_URL="${GM_PSK_URL:-https://key.9esim.com/psk}"

# Apple API credentials
API_KEY_ID="J463M352RG"
API_ISSUER_ID="2f922ec9-498c-4f58-a2e7-7ee0b0bb0f2a"

cd "$NLPA2_DIR"

# Desktop releases use the standard App Store identity, independent of Android defaults.
python3 scripts/prepare_flavor.py std

# Read version
VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
VERSION_NAME=$(echo $VERSION | cut -d'+' -f1)

echo "========================================="
echo "  Publishing macOS v$VERSION_NAME"
echo "========================================="

# Force system rsync for xcodebuild compatibility
export PATH="/usr/bin:$PATH"

echo ""
echo "💻 Building macOS..."
echo "-----------------------------------"
flutter build macos --release --dart-define=GM_PSK_URL="$GM_PSK_URL"

echo ""
echo "📦 Archiving macOS..."
cd macos
xcodebuild -workspace Runner.xcworkspace \
           -scheme Runner \
           -configuration Release \
           archive \
           -archivePath ../build/macos/Runner.xcarchive \
           -allowProvisioningUpdates

cd ..

echo ""
echo "📦 Exporting macOS App..."
xcodebuild -exportArchive \
           -archivePath build/macos/Runner.xcarchive \
           -exportOptionsPlist scripts/ExportOptions.plist \
           -exportPath build/macos/exported \
           -allowProvisioningUpdates

echo ""
echo "📤 Uploading macOS to TestFlight..."
PKG_FILE=$(find build/macos/exported -name "*.pkg" | head -n 1)

if [ -z "$PKG_FILE" ]; then
   echo "Warning: No PKG file found. Checking for APP..."
   APP_FILE=$(find build/macos/exported -name "*.app" | head -n 1)
   if [ ! -z "$APP_FILE" ]; then
       echo "⚠️  Found APP but no PKG. Manual upload may be required."
       echo "   APP: $APP_FILE"
   else
       echo "❌ Error: No export output found."
       exit 1
   fi
else
    echo "Found PKG: $PKG_FILE"
    xcrun altool --upload-app --type macos -f "$PKG_FILE" --apiKey "$API_KEY_ID" --apiIssuer "$API_ISSUER_ID"
    echo ""
    echo "✅ macOS uploaded to TestFlight!"
    echo "   https://appstoreconnect.apple.com/apps/6851485891/testflight"
fi

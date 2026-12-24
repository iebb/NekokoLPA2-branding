#!/bin/bash
# Publish iOS - Build and upload to TestFlight
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/scripts/app_dir.sh"
NLPA2_DIR="$APP_DIR"
GM_PSK_URL="${GM_PSK_URL:-https://key.9esim.com/psk}"

# Apple API credentials
API_KEY_ID="J463M352RG"
API_ISSUER_ID="2f922ec9-498c-4f58-a2e7-7ee0b0bb0f2a"

cd "$NLPA2_DIR"

# The published TestFlight app is the NLPA Pro App Store flavor.
python3 scripts/prepare_flavor.py std

# The reader-backed iOS VoWiFi plugin links a source-built Go framework and
# codec. They are deliberately absent from Git and must precede CocoaPods.
echo "Building the reader-backed VoWiFi framework from source..."
bash scripts/build_ios_vowifi.sh --framework-only
flutter pub get
# CocoaPods discovers vendored frameworks when installing. Run it even if the
# lockfile is unchanged, since a previous install may predate the Go build.
(cd ios && pod install)

# Read version
VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
VERSION_NAME=$(echo $VERSION | cut -d'+' -f1)

echo "========================================="
echo "  Publishing iOS v$VERSION_NAME"
echo "========================================="

# Force system rsync for xcodebuild compatibility
export PATH="/usr/bin:$PATH"


echo ""
echo "📱 Building iOS..."
echo "-----------------------------------"
flutter build ipa --release --no-pub --export-options-plist=scripts/ExportOptions.plist \
    --dart-define=GM_PSK_URL="$GM_PSK_URL"

echo ""
echo "📤 Uploading iOS to TestFlight..."
IPA_FILE=$(find build/ios/ipa -name "*.ipa" | head -n 1)
if [ -z "$IPA_FILE" ]; then
  echo "❌ Error: IPA file not found."
  exit 1
fi

echo "Found IPA: $IPA_FILE"
xcrun altool --upload-app --type ios -f "$IPA_FILE" --apiKey "$API_KEY_ID" --apiIssuer "$API_ISSUER_ID"

echo ""
echo "✅ iOS uploaded to TestFlight!"
echo "   https://appstoreconnect.apple.com/apps/6851485891/testflight"

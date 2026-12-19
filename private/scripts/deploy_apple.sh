#!/bin/bash
set -e
GM_PSK_URL="${GM_PSK_URL:-https://key.9esim.com/psk}"

# Hardcoded Credentials
API_KEY_ID="J463M352RG"
API_ISSUER_ID="2f922ec9-498c-4f58-a2e7-7ee0b0bb0f2a"

echo "Using API_KEY_ID: $API_KEY_ID"

echo "🚀 Starting App Store Deployment..."
echo "Team ID: 9733K94JUG"

# Force system rsync for xcodebuild compatibility (Homebrew rsync often fails during IPA export)
export PATH="/usr/bin:$PATH"

# --- Common Setup ---
echo "----------------------------------------"
echo "🧹 Cleaning and preparing..."
flutter clean
flutter pub get

# --- iOS ---
echo "----------------------------------------"
echo "📦 Building iOS (IPA)..."
flutter build ipa --release --export-options-plist=scripts/ExportOptions.plist --dart-define=GM_PSK_URL="$GM_PSK_URL"

echo "📤 Uploading iOS to App Store Connect..."
# Find the .ipa file
IPA_FILE=$(find build/ios/ipa -name "*.ipa" | head -n 1)
if [ -z "$IPA_FILE" ]; then
  echo "Error: IPA file not found."
  exit 1
fi
echo "Found IPA: $IPA_FILE"
xcrun altool --upload-app --type ios -f "$IPA_FILE" --apiKey "$API_KEY_ID" --apiIssuer "$API_ISSUER_ID"


# --- macOS ---
echo "----------------------------------------"
echo "📦 Preparing macOS Build..."
flutter build macos --release --dart-define=GM_PSK_URL="$GM_PSK_URL"

echo "📦 Archiving macOS..."
cd macos
xcodebuild -workspace Runner.xcworkspace \
           -scheme Runner \
           -configuration Release \
           archive \
           -archivePath ../build/macos/Runner.xcarchive \
           -allowProvisioningUpdates

cd ..

echo "📦 Exporting macOS App (PKG)..."
xcodebuild -exportArchive \
           -archivePath build/macos/Runner.xcarchive \
           -exportOptionsPlist scripts/ExportOptions.plist \
           -exportPath build/macos/exported \
           -allowProvisioningUpdates

echo "📤 Uploading macOS to App Store Connect..."
# Find the .pkg file (assuming app-store export creates a pkg)
PKG_FILE=$(find build/macos/exported -name "*.pkg" | head -n 1)

# If no pkg, maybe it exported an app?
if [ -z "$PKG_FILE" ]; then
   echo "Warning: No PKG file found. Checking for APP..."
   APP_FILE=$(find build/macos/exported -name "*.app" | head -n 1)
   if [ ! -z "$APP_FILE" ]; then
       echo "Found APP: $APP_FILE."
   else
       echo "Error: No export output found."
       exit 1
   fi
else
    echo "Found PKG: $PKG_FILE"
    xcrun altool --upload-app --type macos -f "$PKG_FILE" --apiKey "$API_KEY_ID" --apiIssuer "$API_ISSUER_ID"
fi

echo "----------------------------------------"
echo "✅ Deployment Scripts Finished!"

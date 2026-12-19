#!/bin/bash
# Version Bump Script for NekokoLPA2
# Bumps version to 2.0.[build+1]+[build+1]

set -e

cd "$(dirname "$0")/NekokoLPA2"

# Read current version from pubspec.yaml
CURRENT_VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
echo "Current version: $CURRENT_VERSION"

# Extract version and build number
VERSION_NAME=$(echo $CURRENT_VERSION | cut -d'+' -f1)
BUILD_NUMBER=$(echo $CURRENT_VERSION | cut -d'+' -f2)

# Increment build number
NEW_BUILD=$((BUILD_NUMBER + 1))
NEW_VERSION="${VERSION_NAME}+${NEW_BUILD}"

echo "New version: $NEW_VERSION"

# Update pubspec.yaml
if [[ "$OSTYPE" == "darwin"* ]]; then
    # macOS
    sed -i '' "s/^version: .*/version: $NEW_VERSION/" pubspec.yaml
    
    # Update version.dart
    if [ -f "lib/version.dart" ]; then
        sed -i '' "s/const String kAppVersion = .*/const String kAppVersion = '$VERSION_NAME';/" lib/version.dart
        sed -i '' "s/const String kAppBuildNumber = .*/const String kAppBuildNumber = '$NEW_BUILD';/" lib/version.dart
    fi
else
    # Linux
    sed -i "s/^version: .*/version: $NEW_VERSION/" pubspec.yaml
    
    # Update version.dart
    if [ -f "lib/version.dart" ]; then
        sed -i "s/const String kAppVersion = .*/const String kAppVersion = '$VERSION_NAME';/" lib/version.dart
        sed -i "s/const String kAppBuildNumber = .*/const String kAppBuildNumber = '$NEW_BUILD';/" lib/version.dart
    fi
fi

echo "✅ Version bumped to $NEW_VERSION"
echo ""
echo "Next steps:"
echo "  1. Review the version change"
echo "  2. Commit: git add pubspec.yaml && git commit -m 'chore: bump version to $NEW_VERSION'"
echo "  3. Run ./publish.sh to build and publish"

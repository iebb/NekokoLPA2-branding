#!/bin/bash
set -e

# Usage: ./release_remocard.sh [version_name]
# Example: ./release_remocard.sh 1.2

if [ -z "$1" ]; then
    echo "Usage: $0 <version_name>"
    exit 1
fi

NEW_VERSION="$1"
REMOCARD_DIR="companion/remocard"

if [ ! -d "$REMOCARD_DIR" ]; then
    echo "❌ Error: $REMOCARD_DIR not found."
    exit 1
fi

cd "$REMOCARD_DIR"

GRADLE_FILE="app/build.gradle.kts"

echo "🚀 Preparing RemoCard release $NEW_VERSION..."

# 1. Update versionName and increment versionCode (locally first)
CURRENT_CODE=$(grep "versionCode =" $GRADLE_FILE | awk '{print $3}')
NEW_CODE=$((CURRENT_CODE + 1))

echo "Updating version locally: $NEW_VERSION (Code: $NEW_CODE)"

# Use sed to update the values
sed "s/versionCode = .*/versionCode = $NEW_CODE/" $GRADLE_FILE > ${GRADLE_FILE}.tmp && mv ${GRADLE_FILE}.tmp $GRADLE_FILE
sed "s/versionName = .*/versionName = \"$NEW_VERSION\"/" $GRADLE_FILE > ${GRADLE_FILE}.tmp && mv ${GRADLE_FILE}.tmp $GRADLE_FILE

# 2. Build APKs BEFORE committing or tagging
echo "📦 Building APKs..."
if ! ./gradlew clean assembleRelease; then
    echo "❌ Build failed! Reverting version changes..."
    git checkout $GRADLE_FILE
    exit 1
fi

# 3. Locate APKs
UNIVERSAL_APK="app/build/outputs/apk/release/app-universal-release.apk"
ARM64_APK="app/build/outputs/apk/release/app-arm64-v8a-release.apk"

if [ ! -f "$UNIVERSAL_APK" ] || [ ! -f "$ARM64_APK" ]; then
    echo "❌ APKs not found after build!"
    exit 1
fi

# 4. Success! Now commit and tag
echo "✅ Build successful. Committing and tagging..."
git add $GRADLE_FILE
git commit -m "Bump version to $NEW_VERSION ($NEW_CODE)"
git tag -a "v$NEW_VERSION" -m "Release v$NEW_VERSION"

# 5. Push and Release
echo "📤 Uploading to GitHub..."

# Push tag first so GitHub can create a release from it
git push origin master "v$NEW_VERSION"

if command -v gh &> /dev/null; then
    gh release create "v$NEW_VERSION" \
        --title "Release v$NEW_VERSION" \
        --notes "Automated release of v$NEW_VERSION" \
        "$UNIVERSAL_APK#RemoCard-universal-$NEW_VERSION.apk" \
        "$ARM64_APK#RemoCard-arm64-$NEW_VERSION.apk"
    
    echo "✅ Release v$NEW_VERSION published successfully!"
else
    echo "⚠️ 'gh' CLI not found. Skipping GitHub upload."
fi

# Push the commit
git push origin master

echo "🎉 Done! RemoCard Version $NEW_VERSION is out."

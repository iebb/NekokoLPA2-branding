#!/bin/bash
set -e

# Usage: ./publish_android.sh [--std | --privileged | --multi | --sekiu | --esim9]

VARIANT="all"
if [ "$1" == "--std" ]; then
    VARIANT="std"
elif [ "$1" == "--multi" ]; then
    VARIANT="multi"
elif [ "$1" == "--sekiu" ]; then
    VARIANT="sekiu"
elif [ "$1" == "--privileged" ]; then
    VARIANT="privileged"
elif [ "$1" == "--esim9" ]; then
    VARIANT="esim9"
fi

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/scripts/app_dir.sh"
NLPA2_DIR="$APP_DIR"

cd "$NLPA2_DIR"

# Check if build script exists (Python)
if [ ! -f "scripts/build.py" ]; then
    echo "Error: scripts/build.py not found."
    exit 1
fi

# Read version
VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
VERSION_NAME=$(echo $VERSION | sed 's/\+/-/')

echo "========================================="
echo "  Publishing Android ($VARIANT) v$VERSION_NAME"
echo "========================================="

# Helper to build and copy
function build_and_collect() {
    local variant=$1
    echo ""
    echo "📦 Packaging $variant..."
    
    python3 scripts/prepare_flavor.py "$variant"
    
    python3 scripts/build.py "$variant" "android"
    
    # Identify artifact to copy to root release dir
    # The script places artifacts in NekokoLPA2/release/
    # We want to move/copy them to SCRIPT_DIR/release/v...
    
    local ROOT_RELEASE_DIR="$SCRIPT_DIR/release/v$VERSION_NAME"
    mkdir -p "$ROOT_RELEASE_DIR"
    
    # We look for files created in release/ matching expected patterns
    # Note: filenames in script are deterministic.
    
    # Copy all files from local release to root release
    # (assuming we clean release before?)
    # A bit risky if we run parallel. But this script is sequential.
    
    # Let's target specific files based on variant
    if [ "$variant" == "privileged" ]; then
        cp release/ee.nekoko.nlpa2-${VERSION_NAME}.magisk.zip "$ROOT_RELEASE_DIR/"
        cp release/ee.nekoko.nlpa2.privileged-${VERSION_NAME}-arm64-v8a.apk "$ROOT_RELEASE_DIR/"
        PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa2.privileged-${VERSION_NAME}-arm64-v8a.apk)
        echo "   -> Copied magisk zip to $ROOT_RELEASE_DIR/"
    else
        # Android
        if [ "$variant" == "std" ]; then
             cp release/ee.nekoko.nlpa2.std-${VERSION_NAME}-arm64-v8a.apk "$ROOT_RELEASE_DIR/"
             PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa2.std-${VERSION_NAME}-arm64-v8a.apk)
        elif [ "$variant" == "multi" ]; then
             cp release/ee.nekoko.nlpa2.multi-${VERSION_NAME}-arm64-v8a.apk "$ROOT_RELEASE_DIR/"
             PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa2.multi-${VERSION_NAME}-arm64-v8a.apk)
             
             cp release/ee.nekoko.nlpa2.multi-${VERSION_NAME}-armeabi-v7a.apk "$ROOT_RELEASE_DIR/"
             PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa2.multi-${VERSION_NAME}-armeabi-v7a.apk)
        elif [ "$variant" == "sekiu" ]; then
             cp release/ee.nekoko.nlpa2.sekiu-${VERSION_NAME}-arm64-v8a.apk "$ROOT_RELEASE_DIR/"
             PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa2.sekiu-${VERSION_NAME}-arm64-v8a.apk)
        elif [ "$variant" == "esim9" ]; then
             cp release/ee.nekoko.nlpa.flavor1-${VERSION_NAME}-arm64-v8a.apk "$ROOT_RELEASE_DIR/"
             PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa.flavor1-${VERSION_NAME}-arm64-v8a.apk)
        fi
        echo "   -> Copied APK to $ROOT_RELEASE_DIR/"
    fi
     
    # Special handling for privileged zip that was copied above
    if [ "$variant" == "privileged" ]; then
         PUBLISH_LIST+=("$ROOT_RELEASE_DIR"/ee.nekoko.nlpa2-${VERSION_NAME}.magisk.zip)
    fi
}

PUBLISH_LIST=()

if [ "$VARIANT" == "all" ] || [ "$VARIANT" == "std" ]; then
    build_and_collect "std"
fi

if [ "$VARIANT" == "all" ] || [ "$VARIANT" == "multi" ]; then
    build_and_collect "multi"
fi

if [ "$VARIANT" == "all" ] || [ "$VARIANT" == "sekiu" ]; then
    build_and_collect "sekiu"
fi

if [ "$VARIANT" == "all" ] || [ "$VARIANT" == "privileged" ]; then
    build_and_collect "privileged"
fi

if [ "$VARIANT" == "all" ] || [ "$VARIANT" == "esim9" ]; then
    build_and_collect "esim9"
fi

# Collecting final artifacts for upload list
ROOT_RELEASE_DIR="$SCRIPT_DIR/release/v$VERSION_NAME"
# PUBLISH_LIST is now populated by build_and_collect function
# We no longer glob everything in directory to prevent uploading stale/unrelated artifacts in parallel runs

if [ ${#PUBLISH_LIST[@]} -eq 0 ]; then
    echo "⚠️  No artifacts found in $ROOT_RELEASE_DIR"
    exit 0
fi

echo ""
echo "✅ Builds complete! Artifacts:"
for item in "${PUBLISH_LIST[@]}"; do
    echo "   $item"
done

# Upload to GitHub Release
if command -v gh &> /dev/null; then
    echo ""
    echo "📦 Uploading to GitHub Release v$VERSION..."
    TAG_NAME="v$VERSION"
    
    if gh release view "$TAG_NAME" --repo iebb/NekokoLPA2 &>/dev/null; then
        gh release upload "$TAG_NAME" --repo iebb/NekokoLPA2 --clobber "${PUBLISH_LIST[@]}"
        echo "✅ Upload complete!"
    else
         echo "⚠️  GitHub Release $TAG_NAME not found."
    fi
else
    echo "⚠️  GitHub CLI not found, skipping upload."
fi

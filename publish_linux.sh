#!/bin/bash
set -e

# Usage: ./publish_linux.sh [--std | --esim9]

VARIANT="std"
if [ "$1" == "--std" ]; then
    VARIANT="std"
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
echo "  Publishing Linux ($VARIANT) v$VERSION_NAME"
echo "========================================="

# Helper to build and collect
function build_and_collect() {
    local variant=$1
    echo ""
    echo "📦 Packaging Linux $variant..."
    
    python3 scripts/prepare_flavor.py "$variant"
    python3 scripts/build.py "$variant" "linux"
    
    local ROOT_RELEASE_DIR="$SCRIPT_DIR/release/v$VERSION_NAME"
    mkdir -p "$ROOT_RELEASE_DIR"
    local tar_pattern="release/*-x64.tar.gz"
    local appimage_pattern="release/*-x64.AppImage"

    if [ "$variant" == "std" ]; then
        tar_pattern="release/ee.nekoko.nlpa2.linux-*-x64.tar.gz"
        appimage_pattern="release/ee.nekoko.nlpa2.linux-*-x64.AppImage"
    elif [ "$variant" == "esim9" ]; then
        tar_pattern="release/ee.nekoko.nlpa.flavor1-*-x64.tar.gz"
        appimage_pattern="release/ee.nekoko.nlpa.flavor1-*-x64.AppImage"
    fi

    shopt -s nullglob
    local tar_files=($tar_pattern)
    local appimage_files=($appimage_pattern)
    shopt -u nullglob
    
    # Identify artifact to copy to root release dir
    if [ ${#tar_files[@]} -gt 0 ]; then
        cp "${tar_files[@]}" "$ROOT_RELEASE_DIR/"
        for item in "${tar_files[@]}"; do
            PUBLISH_LIST+=("$ROOT_RELEASE_DIR/$(basename "$item")")
        done
        echo "   -> Copied Linux bundle to $ROOT_RELEASE_DIR/"
    fi
    
    if [ ${#appimage_files[@]} -gt 0 ]; then
        cp "${appimage_files[@]}" "$ROOT_RELEASE_DIR/"
        for item in "${appimage_files[@]}"; do
            PUBLISH_LIST+=("$ROOT_RELEASE_DIR/$(basename "$item")")
        done
        echo "   -> Copied AppImage to $ROOT_RELEASE_DIR/"
    fi
    
    if [ ${#PUBLISH_LIST[@]} -eq 0 ]; then
        echo "   ❌ Error: Linux artifacts not found!"
        exit 1
    fi
}

PUBLISH_LIST=()

build_and_collect "$VARIANT"

# Collecting final artifacts for upload list
ROOT_RELEASE_DIR="$SCRIPT_DIR/release/v$VERSION_NAME"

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

# Call Update Metadata Script if available (go up one level from NLPA2_DIR to project root)
cd "$SCRIPT_DIR"
if [ -f "scripts/publish_update_metadata.sh" ]; then
    echo "Updating metadata..."
    UPDATE_WORKER_URL="$UPDATE_WORKER_URL" UPDATE_WORKER_KEY="$UPDATE_WORKER_KEY" ./scripts/publish_update_metadata.sh "$VARIANT" "linux"
fi

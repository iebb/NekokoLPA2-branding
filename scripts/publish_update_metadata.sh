#!/bin/bash
set -e

# Usage: ./scripts/publish_update_metadata.sh <variant>
# run from project root

VARIANT=$1
PLATFORM=${2:-android}

if [ -z "$VARIANT" ]; then
    echo "Usage: $0 <variant> [platform]"
    exit 1
fi

if [ -z "$GH_TOKEN" ]; then
    echo "Error: GH_TOKEN is not set."
    exit 1
fi

echo "========================================="
echo "Updating Update Server Metadata for $VARIANT"
echo "========================================="

# 1. Parse Version
VERSION=$(grep "^version:" NekokoLPA2/pubspec.yaml | sed 's/version: //')
VNAME=$(echo $VERSION | cut -d'+' -f1)
VBUILD=$(echo $VERSION | cut -d'+' -f2)
VVERSION_CLEAN=$(echo $VERSION | sed 's/\+/%2B/g')
VFNAME_VERSION=$(echo $VERSION | sed 's/\+/-/')

# 2. Skip cloning updates repo (git-based reporting removed)

# 3. Determine Filename and Paths
if [ "$PLATFORM" == "android" ]; then
    if [ "$VARIANT" == "std" ]; then
        FILENAME="ee.nekoko.nlpa2.std-${VFNAME_VERSION}-arm64-v8a.apk"
        APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
    elif [ "$VARIANT" == "multi" ]; then
        FILENAME="ee.nekoko.nlpa2.multi-${VFNAME_VERSION}-arm64-v8a.apk"
        APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
        
        # Also upload the armeabi-v7a variant metadata
        FILENAME_V7="ee.nekoko.nlpa2.multi-${VFNAME_VERSION}-armeabi-v7a.apk"
        APK_PATH_V7="release/v${VFNAME_VERSION}/${FILENAME_V7}"
        URL_V7="https://github.com/iebb/NekokoLPA2/releases/download/v${VVERSION_CLEAN}/${FILENAME_V7}"
        
        if [ -f "$APK_PATH_V7" ] || ls $APK_PATH_V7 1> /dev/null 2>&1; then
            echo "Notifying build worker for armeabi-v7a..."
            python3 NekokoLPA2/scripts/update_config_json.py none "android-armeabi-v7a" "$VARIANT" "$VNAME" "$VBUILD" "$URL_V7" "$APK_PATH_V7"
        fi
    elif [ "$VARIANT" == "sekiu" ]; then
        FILENAME="ee.nekoko.nlpa2.sekiu-${VFNAME_VERSION}-arm64-v8a.apk"
        APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
    elif [ "$VARIANT" == "esim9" ]; then
        FILENAME="ee.nekoko.nlpa.flavor1-${VFNAME_VERSION}-arm64-v8a.apk"
        APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
    elif [ "$VARIANT" == "privileged" ]; then
        FILENAME="ee.nekoko.nlpa2-${VFNAME_VERSION}.magisk.zip"
        # For privileged, signature extraction uses the raw APK build output, not the zip
        APK_PATH="NekokoLPA2/build/app/outputs/flutter-apk/app-arm64-v8a-privileged-release.apk"
    else
        echo "Unknown variant: $VARIANT"
        exit 1
    fi
elif [ "$PLATFORM" == "linux" ]; then
    BASE_FILENAME="ee.nekoko.nlpa2.linux-${VFNAME_VERSION}"
    if [ "$VARIANT" == "esim9" ]; then
        BASE_FILENAME="ee.nekoko.nlpa.flavor1-${VFNAME_VERSION}"
    fi

    # Update AppImage
    FILENAME="${BASE_FILENAME}-x64.AppImage"
    URL="https://github.com/iebb/NekokoLPA2/releases/download/v${VVERSION_CLEAN}/${FILENAME}"
    APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
    
    echo "Updating build worker for ${VARIANT}-appimage..."
    # Always use std-appimage key for Linux regardless of variant if we are enforcing std only?
    python3 NekokoLPA2/scripts/update_config_json.py none "$PLATFORM" "${VARIANT}-appimage" "$VNAME" "$VBUILD" "$URL" "$APK_PATH"

    # Update TGZ
    FILENAME="${BASE_FILENAME}-x64.tar.gz"
    URL="https://github.com/iebb/NekokoLPA2/releases/download/v${VVERSION_CLEAN}/${FILENAME}"
    APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"

    echo "Updating build worker for ${VARIANT}-tgz..."
    python3 NekokoLPA2/scripts/update_config_json.py none "$PLATFORM" "${VARIANT}-tgz" "$VNAME" "$VBUILD" "$URL" "$APK_PATH"
    
    # Also update the base variant key to point to AppImage (convention)
    FILENAME="${BASE_FILENAME}-x64.AppImage"
    URL="https://github.com/iebb/NekokoLPA2/releases/download/v${VVERSION_CLEAN}/${FILENAME}"
    APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
    echo "Updating build worker for base ${VARIANT}..."
    python3 NekokoLPA2/scripts/update_config_json.py none "$PLATFORM" "${VARIANT}" "$VNAME" "$VBUILD" "$URL" "$APK_PATH"
    
    # Git-based reporting removed
    exit 0
elif [ "$PLATFORM" == "windows" ]; then
    BASE_FILENAME="ee.nekoko.nlpa2.std-${VFNAME_VERSION}"
    if [ "$VARIANT" == "esim9" ]; then
        BASE_FILENAME="ee.nekoko.nlpa.flavor1-${VFNAME_VERSION}"
    fi
    FILENAME="${BASE_FILENAME}-windows-x64.zip"
    APK_PATH="release/v${VFNAME_VERSION}/${FILENAME}"
fi

URL="https://github.com/iebb/NekokoLPA2/releases/download/v${VVERSION_CLEAN}/${FILENAME}"

echo "Variant: $VARIANT"
echo "Platform: $PLATFORM"
echo "Version: $VNAME + $VBUILD"
echo "URL: $URL"
echo "Ref Path: $APK_PATH"

if [ ! -f "$APK_PATH" ]; then
    echo "Error: Reference file not found at $APK_PATH"
    echo "Current directory: $(pwd)"
    ls -R release/ || true
fi

# 4. Notify Build Worker (local config path is set to none)
echo "Notifying build worker..."
python3 NekokoLPA2/scripts/update_config_json.py none "$PLATFORM" "$VARIANT" "$VNAME" "$VBUILD" "$URL" "$APK_PATH"

# 5. Git-based commitment and push removed
echo "Metadata update completed (Worker only)."

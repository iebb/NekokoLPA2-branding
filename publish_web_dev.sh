#!/bin/bash
# Publish Web - Build and deploy to Cloudflare Pages
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/scripts/app_dir.sh"
NLPA2_DIR="$APP_DIR"

cd "$NLPA2_DIR"

# Read version
VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
VERSION_NAME=$(echo $VERSION | cut -d'+' -f1)

echo "========================================="
echo "  Publishing Web v$VERSION_NAME"
echo "========================================="

# Check for wrangler
if ! command -v wrangler &> /dev/null; then
    echo "❌ Error: wrangler not found"
    echo "   Install: npm install -g wrangler"
    exit 1
fi

echo ""
echo "🎨 Preparing Flavor..."
echo "-----------------------------------"
python3 scripts/prepare_flavor.py std

echo ""
echo "🌐 Building Web..."
echo "-----------------------------------"
flutter build web --dart-define=APP_VARIANT=std --dart-define=GM_PSK_URL="${GM_PSK_URL:-}"

echo ""
echo "📤 Deploying to Cloudflare Pages..."
echo "-----------------------------------"
wrangler pages deploy build/web --project-name weblpa-dev --commit-dirty

echo ""
echo "✅ Web deployed!"
echo "   https://web.lpa.ee"

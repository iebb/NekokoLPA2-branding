#!/bin/bash
# Publish GitHub Release - Create release and upload Android artifacts
set -e

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
NLPA2_DIR="$SCRIPT_DIR/NekokoLPA2"
NEKOKO_DIR="$SCRIPT_DIR/NekokoLPA2"

cd "$NLPA2_DIR"

# Read version
if [ -z "$VERSION" ]; then
    VERSION=$(grep "^version:" pubspec.yaml | sed 's/version: //')
fi
VERSION_NAME=$(echo $VERSION | sed 's/\+/-/')

echo "========================================="
echo "  Creating GitHub Release v$VERSION_NAME"
echo "========================================="

# Check for GitHub CLI
if ! command -v gh &> /dev/null; then
    echo "❌ Error: GitHub CLI (gh) not found"
    exit 1
fi


echo ""
echo "📝 Updating Changelog Repository..."
echo "-----------------------------------"
if [ -d "$NEKOKO_DIR/.git" ]; then
    cd "$NEKOKO_DIR"

    # Copy latest changelog
    cp "$SCRIPT_DIR/CHANGELOG.md" .

    # Commit and push
    git add CHANGELOG.md README.md
    git commit -m "docs: update changelog for v$VERSION" || echo "No changes to commit"
    git tag "v$VERSION" || echo "Tag already exists"
    git push origin master || echo "Push failed"
    git push origin "v$VERSION" || echo "Tag push failed"
    echo "✅ Changelog repository updated"
else
    echo "⚠️  NekokoLPA2 repository not found or not a git repo, skipping changelog sync"
fi

echo ""
echo "📦 Creating GitHub Release..."
echo "-----------------------------------"

# Extract release notes from CHANGELOG.md
if [ -z "$RELEASE_NOTES" ]; then
    # Use a safer way to extract release notes that handles special characters like '+'
    RELEASE_NOTES=$(awk -v ver="[$VERSION]" 'index($0, "## " ver) == 1 {p=1; next} p && /^## \[/ {p=0} p' "$SCRIPT_DIR/CHANGELOG.md" | sed '/^$/d' | head -n 20)
fi

if [ -z "$RELEASE_NOTES" ]; then
    RELEASE_NOTES="Android builds for NekokoLPA2 v$VERSION"
fi

ARTIFACT_TABLE=$(python3 "$SCRIPT_DIR/scripts/generate_release_table.py")

FULL_RELEASE_NOTES="$RELEASE_NOTES

## Artifacts

$ARTIFACT_TABLE"

TAG_NAME="v$VERSION"
echo "Publishing to GitHub Release $TAG_NAME..."

# Check if release already exists
RELEASE_EXISTS=$(gh release view "$TAG_NAME" --repo iebb/NekokoLPA2 &>/dev/null && echo "yes" || echo "no")

if [ "$RELEASE_EXISTS" = "yes" ]; then
    echo "⚠️  Release $TAG_NAME already exists."
    gh release edit "$TAG_NAME" \
        --repo iebb/NekokoLPA2 \
        --title "NekokoLPA2 $TAG_NAME" \
        --notes "$FULL_RELEASE_NOTES"
else
    echo "📦 Creating new release $TAG_NAME..."
    # Create release (empty, just tag and notes) - artifacts will be uploaded by platform scripts
    gh release create "$TAG_NAME" \
        --repo iebb/NekokoLPA2 \
        --title "NekokoLPA2 $TAG_NAME" \
        --notes "$FULL_RELEASE_NOTES"
    
    echo "✅ Release created. Platform scripts will upload artifacts."
fi

echo ""
echo "✅ GitHub Release Ready!"
echo "   https://github.com/iebb/NekokoLPA2/releases/tag/$TAG_NAME"

#!/usr/bin/env bash
# Publish the selected stable release to KosmoNeko Cloudflare Pages.
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
VERSION=$(awk '/^version:/ {print $2; exit}' "$SCRIPT_DIR/NekokoLPA2/pubspec.yaml")
RELEASE_TAG="${1:-v$VERSION}"

if ! command -v gh >/dev/null; then
    echo "GitHub CLI is required: install gh and run gh auth login." >&2
    exit 1
fi

gh workflow run publish_web.yml --repo iebb/NekokoLPA2 --ref master \
    -f "release_tag=$RELEASE_TAG"
echo "Requested web deployment for $RELEASE_TAG."
echo "https://github.com/iebb/NekokoLPA2/actions/workflows/publish_web.yml"

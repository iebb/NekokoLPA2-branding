#!/usr/bin/env bash
#
# Print the Flutter version the public app is built with, so it is pinned only
# there. Workflows append the output to $GITHUB_ENV:
#
#   FLUTTER_VERSION=3.47.2
set -euo pipefail

cd "$(dirname "$0")/.."
version=$(sed -nE 's/^ +FLUTTER_VERSION: *([0-9]+\.[0-9]+\.[0-9]+) *\r?$/\1/p' \
    NekokoLPA2/.github/workflows/build.yml)
if [ -z "$version" ]; then
    echo "No FLUTTER_VERSION in NekokoLPA2/.github/workflows/build.yml" >&2
    exit 1
fi
echo "FLUTTER_VERSION=$version"

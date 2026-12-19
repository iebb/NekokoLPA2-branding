#!/bin/bash
# Script to deploy the deep-link-site to Cloudflare Pages

# Navigate to the repo root (assumes script is in NekokoLPA2/scripts/)
SCRIPTPATH="$( cd -- "$(dirname "$0")" >/dev/null 2>&1 ; pwd -P )"
ROOTPATH="$( cd "$SCRIPTPATH/../.." >/dev/null 2>&1 ; pwd -P )"

echo "Deploying deep-link-site from $ROOTPATH/deep-link-site..."

# Check if wrangler is installed
if ! command -v wrangler &> /dev/null
then
    echo "Error: wrangler command not found. Please install it with 'npm install -g wrangler'."
    exit 1
fi

cd "$ROOTPATH"
wrangler pages deploy deep-link-site --project-name install-lpa-ee

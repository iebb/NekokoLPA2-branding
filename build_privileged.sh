#!/bin/bash
source "$(dirname "$0")/scripts/app_dir.sh"
cd "$APP_DIR"
./build_privileged.sh "$@"

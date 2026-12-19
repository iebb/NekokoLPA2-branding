#!/usr/bin/env bash
# Keep the old entry point on the maintained build/sign/upload path.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
exec "$ROOT/publish_play.sh" "$@"

#!/usr/bin/env bash
set -euo pipefail
umask 077

# publish_play.sh
# Builds Play AABs and uploads them using the Google Play service account.

TARGET="${1:---all}"
GM_PSK_URL="${GM_PSK_URL:-https://key.9esim.com/psk}"

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
source "$SCRIPT_DIR/scripts/app_dir.sh"
NLPA2_DIR="$APP_DIR"
OUTPUTS_DIR="$SCRIPT_DIR/outputs/bundle"
SERVICE_ACCOUNT_PATH="${GOOGLE_PLAY_SERVICE_ACCOUNT_FILE:-$SCRIPT_DIR/store/.creds/google-play-service-account.json}"

echo "========================================="
echo "  Publishing to Google Play Store"
echo "========================================="

echo "🐍 Checking Python dependencies..."
# Ubuntu 24.04 + system Python refuses `pip install` per PEP 668. Use a venv
# outside the work dir: the runner's temp dir in CI, the user cache elsewhere.
PLAY_VENV="${PLAY_VENV:-${RUNNER_TEMP:-${XDG_CACHE_HOME:-$HOME/.cache}}/nlpa-play-venv}"
if [ ! -x "$PLAY_VENV/bin/python" ]; then
  echo "  Creating venv at $PLAY_VENV"
  mkdir -p "$(dirname "$PLAY_VENV")"
  python3 -m venv "$PLAY_VENV"
fi
"$PLAY_VENV/bin/pip" install --quiet --upgrade \
  google-api-python-client google-auth-httplib2 google-auth-oauthlib
PYTHON_BIN="$PLAY_VENV/bin/python"

if [ -n "${GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_BASE64:-}" ]; then
  mkdir -p "$(dirname "$SERVICE_ACCOUNT_PATH")"
  printf '%s' "$GOOGLE_PLAY_SERVICE_ACCOUNT_JSON_BASE64" | base64 --decode > "$SERVICE_ACCOUNT_PATH"
fi

if [ ! -f "$SERVICE_ACCOUNT_PATH" ]; then
  echo "Error: Google Play service account JSON not found at $SERVICE_ACCOUNT_PATH"
  exit 1
fi

mkdir -p "$OUTPUTS_DIR"

cd "$NLPA2_DIR"

TARGET_ARGS=()

if [[ "$TARGET" == "--all" || "$TARGET" == "--std" ]]; then
  echo ""
  echo "📦 Building Store AAB (ee.nekoko.nlpa)..."
  python3 scripts/prepare_flavor.py store
  flutter build appbundle --release --flavor store \
      --dart-define=APP_VARIANT=std --dart-define=ENABLE_ZXING=false \
      --dart-define=GM_PSK_URL="$GM_PSK_URL" \
      --obfuscate --split-debug-info=release/symbols \
      --no-pub

  STORE_AAB_SRC="$NLPA2_DIR/build/app/outputs/bundle/storeRelease/app-store-release.aab"
  STORE_AAB_DST="$OUTPUTS_DIR/app-store-release.aab"
  cp "$STORE_AAB_SRC" "$STORE_AAB_DST"
  TARGET_ARGS+=(--target "ee.nekoko.nlpa=$STORE_AAB_DST")
fi

if [[ "$TARGET" == "--all" || "$TARGET" == "--lite" ]]; then
  echo ""
  echo "📦 Building Lite AAB (ee.nekoko.lpa)..."
  python3 scripts/prepare_flavor.py lite
  flutter build appbundle --release --flavor lite \
      --dart-define=LITE_BUILD=true --dart-define=APP_VARIANT=lite \
      --dart-define=ENABLE_ZXING=false \
      --dart-define=GM_PSK_URL="$GM_PSK_URL" \
      --obfuscate --split-debug-info=release/symbols \
      --no-pub

  LITE_AAB_SRC="$NLPA2_DIR/build/app/outputs/bundle/liteRelease/app-lite-release.aab"
  LITE_AAB_DST="$OUTPUTS_DIR/app-lite-release.aab"
  cp "$LITE_AAB_SRC" "$LITE_AAB_DST"
  # Google's API cannot create an app; it leaves a draft release until the app is published.
  # A new release would cancel a review in progress, so that review is left to finish first.
  TARGET_ARGS+=(--target "ee.nekoko.lpa=$LITE_AAB_DST" --skip-missing ee.nekoko.lpa
    --keep-review ee.nekoko.lpa)
fi

if [[ "$TARGET" == "--all" || "$TARGET" == "--esim9" ]]; then
  echo ""
  echo "📦 Building Esim9 AAB (ee.nekoko.nlpa.flavor1)..."
  python3 scripts/prepare_flavor.py esim9
  flutter build appbundle --release --flavor esim9 \
      --dart-define=ESIM9_BUILD=true --dart-define=APP_VARIANT=esim9 \
      --dart-define=ENABLE_ZXING=false \
      --dart-define=GM_PSK_URL="$GM_PSK_URL" \
      --dart-define=SENTRY_DSN="${SENTRY_DSN:-}" \
      --obfuscate --split-debug-info=release/symbols \
      --no-pub

  ESIM9_AAB_SRC="$NLPA2_DIR/build/app/outputs/bundle/esim9Release/app-esim9-release.aab"
  ESIM9_AAB_DST="$OUTPUTS_DIR/app-flavor1-release.aab"
  cp "$ESIM9_AAB_SRC" "$ESIM9_AAB_DST"
  TARGET_ARGS+=(--target "ee.nekoko.nlpa.flavor1=$ESIM9_AAB_DST")
fi

if [ ${#TARGET_ARGS[@]} -eq 0 ]; then
  echo "Error: Unsupported target $TARGET"
  exit 1
fi

echo ""
echo "🔏 Verifying Play AAB signatures..."
for arg in "${TARGET_ARGS[@]}"; do
  if [[ "$arg" == *=* ]]; then
    AAB_PATH="${arg#*=}"
    jarsigner -verify -verbose -certs "$AAB_PATH" > /dev/null
    "$PYTHON_BIN" - "$AAB_PATH" "$GM_PSK_URL" <<'PY'
import sys
from zipfile import ZipFile

bundle_path, endpoint = sys.argv[1:]
with ZipFile(bundle_path) as bundle:
    app_libraries = [
        name for name in bundle.namelist()
        if name.startswith("base/lib/") and name.endswith("/libapp.so")
    ]
    if not app_libraries or any(
        endpoint.encode() not in bundle.read(name) for name in app_libraries
    ):
        raise SystemExit(f"GM PSK endpoint is missing from {bundle_path}")
print(f"Verified GM PSK endpoint in {bundle_path}")
PY
    if [[ "$arg" != ee.nekoko.nlpa=* ]]; then
      "$PYTHON_BIN" scripts/check_lite_bundle.py "$AAB_PATH"
    fi
  fi
done

if [ -n "${PLAY_BUILD_ONLY:-}" ]; then
  echo "✅ Built without uploading: $OUTPUTS_DIR"
  exit 0
fi

echo ""
echo "🚀 Uploading to Play Store..."
cd "$SCRIPT_DIR"
GOOGLE_PLAY_SERVICE_ACCOUNT_FILE="$SERVICE_ACCOUNT_PATH" \
  "$PYTHON_BIN" store/play_store_submission.py "${TARGET_ARGS[@]}"

echo ""
echo "✅ Done!"

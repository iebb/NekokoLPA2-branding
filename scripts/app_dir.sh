# Sourced by the build and release scripts. Sets APP_DIR to the app --
# NekokoLPA2/ with the private overlay laid over it -- and stops when the
# overlay is missing, since a build without it is the public app.
APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)/NekokoLPA2"
if [ ! -f "$APP_DIR/scripts/prepare_flavor.py" ]; then
    echo "NekokoLPA2/ lacks the private overlay; run scripts/assemble.sh --link" \
        "(or --copy in CI) first." >&2
    exit 1
fi

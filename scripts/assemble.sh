#!/usr/bin/env bash
#
# Lay the private overlay over the public app.
#
# The app is NekokoLPA2/, a submodule holding the open-source repository.
# private/ mirrors its tree and holds only what is not public: branding,
# flavors, signing, release scripts and the Pro test reader plugin.
# A file in private/ is added to the app, or replaces the public file at the
# same path. Private code reaches the app only through plugin hooks, so the
# overlay never edits a public file in place.
#
#   scripts/assemble.sh --link    development: symlink private/ into
#                                 NekokoLPA2/ and hide it from that repo's git
#   scripts/assemble.sh --copy    CI: copy private/ into NekokoLPA2/
#   scripts/assemble.sh --unlink  undo --link
#
# Both modes regenerate the assembled app registry, including overlay plugins.
# After --link, work in NekokoLPA2/: its git sees only public changes, which
# are committed and pushed there; private files are edited through the links
# and committed here. Re-run --link after adding or removing a private file.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${NEKOKO_APP:-$ROOT/NekokoLPA2}"
OVERLAY="$ROOT/private"
MARK_BEGIN="# >>> kasutera private overlay (scripts/assemble.sh)"
MARK_END="# <<< kasutera private overlay"
REGISTRY="lib/plugins/build_plugin_registry.dart"

if [ ! -f "$APP/pubspec.yaml" ]; then
    echo "NekokoLPA2/ is not checked out; run: git submodule update --init" >&2
    exit 1
fi

overlay_files() {
    # Untracked files too, so a new private file links before it is committed.
    (cd "$OVERLAY" && git ls-files --cached --others --exclude-standard)
}

# Historical Apple releases are assembled against their original public tag.
# Keep the Pro reader out of tags
# predating the reader plugin API. Unlink still removes every overlay link.
compatible_overlay_files() {
    if grep -q 'get readerAdapters' "$APP/lib/plugins/plugin_base.dart"; then
        overlay_files
    else
        overlay_files | grep -Ev '^(lib/plugins/veuicc_plugin[.]dart$|lib/veuicc/|test/veuicc/)'
    fi
}

exclude_file() {
    local file
    file="$(git -C "$APP" rev-parse --path-format=absolute --git-path info/exclude)"
    mkdir -p "$(dirname "$file")"
    echo "$file"
}

clear_exclude_block() {
    local file
    file="$(exclude_file)"
    [ -f "$file" ] || return 0
    python3 - "$file" "$MARK_BEGIN" "$MARK_END" <<'PY'
import sys
path, begin, end = sys.argv[1:4]
lines, out, skip = open(path).read().split('\n'), [], False
for line in lines:
    if line == begin: skip = True; continue
    if line == end: skip = False; continue
    if not skip: out.append(line)
open(path, 'w').write('\n'.join(out).rstrip('\n') + '\n')
PY
}

regenerate_registry() {
    if [ -f "$APP/scripts/signing_credentials.py" ]; then
        python3 "$APP/scripts/signing_credentials.py" --app "$APP" --optional
    fi
    (cd "$APP" && dart run scripts/generate_plugin_registry.dart >/dev/null)
}

unlink_overlay() {
    clear_exclude_block
    while IFS= read -r rel; do
        local target="$APP/$rel"
        if git -C "$APP" ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then
            git -C "$APP" update-index --no-skip-worktree -- "$rel"
            rm -f "$target"
            git -C "$APP" checkout -- "$rel"
        elif [ -L "$target" ]; then
            rm -f "$target"
        fi
    done < <(overlay_files)
    git -C "$APP" update-index --no-skip-worktree -- "$REGISTRY"
    git -C "$APP" checkout -- "$REGISTRY"
}

case "${1:-}" in
    --link)
        unlink_overlay 2>/dev/null || true
        excluded=()
        while IFS= read -r rel; do
            target="$APP/$rel"
            mkdir -p "$(dirname "$target")"
            if git -C "$APP" ls-files --error-unmatch -- "$rel" >/dev/null 2>&1; then
                # A public file the private build replaces; git keeps ignoring
                # the replacement until --unlink.
                git -C "$APP" update-index --skip-worktree -- "$rel"
            else
                excluded+=("/$rel")
            fi
            rm -f "$target"
            ln -s "$(python3 -c 'import os,sys; print(os.path.relpath(sys.argv[1], sys.argv[2]))' \
                "$OVERLAY/$rel" "$(dirname "$target")")" "$target"
        done < <(compatible_overlay_files)
        {
            echo "$MARK_BEGIN"
            printf '%s\n' "${excluded[@]}"
            echo "$MARK_END"
        } >> "$(exclude_file)"
        git -C "$APP" update-index --skip-worktree -- "$REGISTRY"
        regenerate_registry
        echo "Linked $(compatible_overlay_files | wc -l | tr -d ' ') private files into NekokoLPA2/."
        ;;
    --copy)
        while IFS= read -r rel; do
            mkdir -p "$(dirname "$APP/$rel")"
            rm -f "$APP/$rel"
            cp -p "$OVERLAY/$rel" "$APP/$rel"
        done < <(compatible_overlay_files)
        regenerate_registry
        echo "Copied $(compatible_overlay_files | wc -l | tr -d ' ') private files into NekokoLPA2/."
        ;;
    --unlink)
        unlink_overlay
        echo "Removed the private overlay from NekokoLPA2/."
        ;;
    *)
        echo "usage: $0 --link | --copy | --unlink" >&2
        exit 2
        ;;
esac

#!/usr/bin/env bash
#
# Point the NekokoLPA2 submodule at public master and commit the move.
#
# All public code lives in NekokoLPA2; NekokoLPA2-branding records which of its commits
# the private builds use. Run this after pushing to NekokoLPA2 or merging a
# pull request there. The Public Sync workflow does it daily, and ci.sh refuses
# to release while the pointer is behind.
#
#   scripts/update_public.sh           move the pointer and commit
#   scripts/update_public.sh --check   exit 1 unless the pointer is at public master
set -euo pipefail

cd "$(dirname "$0")/.."

git -C NekokoLPA2 fetch --quiet origin master
target=$(git -C NekokoLPA2 rev-parse origin/master)
current=$(git rev-parse HEAD:NekokoLPA2)

if [ "$current" = "$target" ]; then
    echo "NekokoLPA2 is at public master ${target:0:7}."
    exit 0
fi
if git -C NekokoLPA2 merge-base --is-ancestor "$target" "$current"; then
    echo "NekokoLPA2 has commits public master lacks; push them from NekokoLPA2/ first." >&2
    exit 1
fi
if [ "${1:-}" = "--check" ]; then
    echo "NekokoLPA2 is behind public master; run scripts/update_public.sh:" >&2
    git -C NekokoLPA2 log --oneline "$current..$target" >&2
    exit 1
fi

# The overlay's links and skip-worktree entries would get in the checkout's way.
exclude=$(git -C NekokoLPA2 rev-parse --path-format=absolute --git-path info/exclude)
linked=false
if grep -q 'kasutera private overlay' "$exclude" 2>/dev/null; then
    linked=true
    scripts/assemble.sh --unlink >/dev/null
fi

# Fast-forward a local master rather than resetting it, so an unpushed commit
# there is never thrown away.
if git -C NekokoLPA2 show-ref --quiet refs/heads/master; then
    git -C NekokoLPA2 checkout --quiet master
    git -C NekokoLPA2 merge --quiet --ff-only origin/master
else
    git -C NekokoLPA2 checkout --quiet -b master origin/master
fi

if $linked; then
    scripts/assemble.sh --link >/dev/null
fi

# A private file replaces the public one at its path, so a public change there
# never reaches the private build until it is ported to the private copy.
masked=$(git -C NekokoLPA2 diff --name-only "$current" "$target" \
    | while IFS= read -r rel; do [ -e "private/$rel" ] && echo "$rel"; done || true)
notes=$(git -C NekokoLPA2 log --format='- %s (%an)' "$current..$target")
if [ -n "$masked" ]; then
    notes+=$'\n\nChanged in public but replaced by private/; port by hand:\n'
    notes+=$(sed 's/^/- /' <<<"$masked")
fi

git add NekokoLPA2
git commit --quiet -m "chore: point NekokoLPA2 at ${target:0:7}" -m "$notes"
echo "Moved NekokoLPA2 to public master ${target:0:7}."
if [ -n "$masked" ]; then
    echo "These changed in public but private/ replaces them; port the changes:" >&2
    sed 's/^/  private\//' <<<"$masked" >&2
fi

#!/usr/bin/env bash
#
# Point the NekokoLPA2 submodule at public master and commit the move.
#
# All public code lives in NekokoLPA2; NekokoLPA2-branding records which of its commits
# the private builds use. Nobody has to run this: the Public Sync workflow does
# daily, and ci.sh and the monthly release do before shipping.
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

# A text file in private/ is a branded copy of the public one, so the public
# change since the last pointer is merged into it. Images are replaced outright
# and need nothing. What cannot be merged keeps its private version.
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
merged=
masked=
while IFS= read -r rel; do
    file="private/$rel"
    [ -f "$file" ] || continue
    if git -C NekokoLPA2 show "$current:$rel" >"$work/base" 2>/dev/null \
        && git -C NekokoLPA2 show "$target:$rel" >"$work/new" 2>/dev/null; then
        # An empty file counts as text; -I treats a binary one as no match.
        if [ -s "$file" ] && ! grep -Iq . "$file"; then continue; fi
        cp "$file" "$work/ours"
        if git diff --quiet HEAD -- "$file" \
            && git merge-file -q "$work/ours" "$work/base" "$work/new"; then
            if ! cmp -s "$work/ours" "$file"; then
                cat "$work/ours" >"$file"   # keeps the file's mode
                git add "$file"
                merged+="- $rel"$'\n'
            fi
            continue
        fi
    fi
    masked+="- $rel"$'\n'
done < <(git -C NekokoLPA2 -c core.quotePath=false diff --no-renames --name-only "$current" "$target")

notes=$(git -C NekokoLPA2 log --format='- %s (%an)' "$current..$target")
if [ -n "$merged" ]; then
    notes+=$'\n\nPublic changes merged into private/:\n'"$merged"
fi
if [ -n "$masked" ]; then
    notes+=$'\n\nChanged in public but could not be merged into private/:\n'"$masked"
fi

# The published commit, not whatever the checkout is at: it may be ahead with
# commits that are not pushed yet.
git update-index --cacheinfo "160000,$target,NekokoLPA2"
git commit --quiet -m "chore: point NekokoLPA2 at ${target:0:7}" -m "$notes"
echo "Moved NekokoLPA2 to public master ${target:0:7}."
if [ -n "$merged" ]; then
    printf 'Merged public changes into private/:\n%s' "$merged"
fi
if [ -n "$masked" ]; then
    printf 'Could not merge these into private/; the private versions stay:\n%s' "$masked" >&2
    if [ -n "${GITHUB_ACTIONS:-}" ]; then
        echo "::warning::Public changes not merged into private/: $(tr '\n' ' ' <<<"$masked")"
    fi
fi

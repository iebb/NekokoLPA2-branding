#!/bin/bash
# Release master, with everything merged into the public repository.
set -euo pipefail
cd "$(dirname "$0")"

git checkout --quiet master
git pull --quiet --ff-only origin master
./scripts/update_public.sh
git push origin master

git branch -D release 2>/dev/null || true
git checkout -b release master
git push origin release -f
git checkout master

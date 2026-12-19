#!/bin/bash
# A release carries everything merged into the public repository.
./scripts/update_public.sh --check || exit 1

git branch -D release || true
git checkout -b release master
git push origin release -f
git checkout master

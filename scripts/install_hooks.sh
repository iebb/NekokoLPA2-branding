#!/bin/bash
# Point git at the tracked hooks in .githooks.
#
# They live in the repository rather than .git/hooks so that they are reviewed,
# versioned and shared; .git/hooks is per-clone and was empty, which is why the
# Crowdin sync only ever ran in CI.
set -euo pipefail

cd "$(git rev-parse --show-toplevel)"
git config core.hooksPath .githooks
echo "core.hooksPath -> .githooks"
echo "Hooks enabled:"
for hook in .githooks/*; do
  [[ -x "$hook" ]] && echo "  $(basename "$hook")"
done

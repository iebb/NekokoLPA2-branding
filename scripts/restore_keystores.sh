#!/usr/bin/env bash
#
# Write the Android keystores from encrypted Actions secrets into signer/.
#
# Each keystore is a base64 secret named ANDROID_KEYSTORE_ followed by its file
# name in upper case with every other character as `_`: 9esim.jks is
# ANDROID_KEYSTORE_9ESIM_JKS. Their passwords stay in
# ANDROID_SIGNING_CREDENTIALS_JSON.
#
#   scripts/restore_keystores.sh            write every keystore
#   scripts/restore_keystores.sh --cleanup  delete them again
set -euo pipefail

cd "$(dirname "$0")/.."

KEYSTORES=(9esim.jks community.jks sakura.jks WenZiWanKaCommunityKey.jks nekokobeef.pfx)

if [ "${1:-}" = "--cleanup" ]; then
    for file in "${KEYSTORES[@]}"; do rm -f "signer/$file"; done
    exit 0
fi

umask 077
mkdir -p signer
missing=()
for file in "${KEYSTORES[@]}"; do
    name="ANDROID_KEYSTORE_$(tr '[:lower:]' '[:upper:]' <<<"$file" | tr -c 'A-Z0-9\n' '_')"
    value="${!name:-}"
    if [ -z "$value" ]; then
        missing+=("$name")
        continue
    fi
    printf '%s' "$value" | base64 --decode > "signer/$file"
done

if [ ${#missing[@]} -gt 0 ]; then
    echo "Missing keystore secrets: ${missing[*]}" >&2
    exit 1
fi
echo "Restored ${#KEYSTORES[@]} keystores into signer/."

# Remaining private boundary

The [Pro vEUICC test reader](veuicc.md) uses the overlay plugin interface. Providers (3HK, eSIM.cc, eSIM.gg), TYBLE, desktop VoWiFi/SMS, SIM probes, Android OMAPI and the normal/rooted app behavior are maintained in NekokoLPA2.

## This migration

| Area | NekokoLPA2 | NekokoLPA2-branding |
| --- | --- | --- |
| Build and flavor engine | `NekokoLPA2/scripts/build.py`, `prepare_flavor.py` | Brand JSON manifests, icons and platform identities |
| Signing credentials loader and lineage helper | `NekokoLPA2/scripts/` and public integration tests | Lineage proof; keystores and passwords as encrypted Actions secrets |
| Windows installer and icon tools | `NekokoLPA2/scripts/` | Branded Windows resources and existing publisher choices |
| Play uploader and temporary credential helper | `NekokoLPA2/scripts/` | Thin compatibility entry points and deployment account selection |
| Release artifact table | `NekokoLPA2/scripts/generate_release_table.py` | Non-secret artifact manifest |
| Update writer and config reader | `NekokoLPA2/services/update-service/` | Two import shims, existing Wrangler settings and secrets |
| Bluetooth diagnostic | `NekokoLPA2/scripts/connect_9esim.py` | Compatibility entry point |
| Local Wrangler/Gradle runtime caches | Ignored local files | No tracked cache copies |

The build/flavor JSON manifests preserve the previous settings exactly. Existing signing keys and the rotation proof are unchanged. The legacy bundle script delegates to the maintained Play publisher, eliminating another inline-password copy. Release-table generation uses the shared environment-password loader.

The old overlay had 16 files under `private/scripts/`, totaling 1,990 lines. It now has five files: two small brand JSON manifests, Apple export settings and the two Apple/site deployment helpers. Generic implementations moved to the public repository. The server migration moves 560 lines of implementation out of this repository and leaves one-line entry points. 12 generated cache files leave Git tracking while existing local copies can remain ignored.

## Community/Open builds

Public Community and rooted Community builds use the committed public key without this repository or a repository Secret. The public release job uses the [pinned reproduction recipe](../NekokoLPA2/docs/reproducible-community.md), which compares two fresh-container builds before accepting the APK. Private signing settings cannot override the public Community recipe.

## What remains, and the next reduction

This repository contains artwork, branded platform projects, brand configuration and release/deployment orchestration. The Pro vEUICC plugin also lives here. App signing keys are held in encrypted Actions secrets. Users supply their own lab eUICC credentials at runtime.

The next substantial reduction would replace whole Android Gradle and Apple Xcode project overlays with generated projects driven by those brand manifests. That requires validating every package/bundle identity, entitlements, signing choice and upgrade path. Artwork could also be generated from a smaller set of original sources after verifying that all current variants render identically. These changes are separate from moving shared source and have not been claimed complete here.

Production Workers, D1 data, store submissions and the published 2.4.2+602 assets are not changed by this source migration.

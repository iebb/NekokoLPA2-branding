# NekokoLPA2-branding

The branding and release overlay for NekokoLPA2. The complete application is the
public repository, checked out here as the `NekokoLPA2/` submodule; this
repository holds brand assets, the Pro test reader and release orchestration. Signing
keystores are not in it: they are encrypted Actions secrets (see
[docs/signing.md](docs/signing.md)).

The default app, update selection and release-feed publisher are open in NekokoLPA2.
All provider plugins, including 3HK, eSIM.cc and eSIM.gg, core readers and update
logic are public. The [vEUICC test reader](docs/veuicc.md) is a Pro-only
overlay plugin managed in Settings. Community is an Android variant name.
Windows, macOS and Linux use the NLPA Pro name.
Shared build/flavor engines, Windows installer tools, lineage signing, Play uploading and the update/config service are also public. This repository supplies brand manifests and deployment choices. See [the migration audit](docs/public-migration.md).

## Structure

```
NekokoLPA2-branding/  (https://github.com/iebb/NekokoLPA2-branding)
├── NekokoLPA2/            # The app: the public repository (git@github.com:iebb/NekokoLPA2.git)
├── private/               # Overlay laid over NekokoLPA2/:
│                          #   branding, platform identities, Pro vEUICC plugin
├── scripts/
│   ├── assemble.sh        # Lay private/ over NekokoLPA2/ (--link, --copy, --unlink)
│   └── update_public.sh   # Point NekokoLPA2/ at public master
├── icons/, store/         # Store and branding sources
├── update-worker/, config-worker/ # Deployment settings + public-service import shims
├── signer/                # apksigner.jar; keystores are restored from secrets
├── CHANGELOG.md           # Symlink to NekokoLPA2/CHANGELOG.md
├── CHANGELOG-private.md   # Notes on the private features
├── bump.sh                # Version bump (edits NekokoLPA2/pubspec.yaml)
├── ci.sh                  # Release: pushes the release branch
└── publish_*.sh           # Per-platform build and publish
```

[AGENTS.md](AGENTS.md) explains how the overlay works and how to work on the app.

TYBLE readers (including eight-digit 9eSIM B0 Plus devices), experimental desktop
VoWiFi/SMS and plain-SIM probing live in the public NekokoLPA2 repository. The
overlay uses those same implementations.

## Quick Start

### Building

With the overlay in place (`scripts/assemble.sh --link`, or `--copy` for a
throwaway checkout):

```bash
cd NekokoLPA2
python3 scripts/prepare_flavor.py std      # or another flavor in its FLAVORS table
python3 scripts/build.py std android       # android, linux or all
```

### Version Management

```bash
# Bump version to 2.0.[build+1]+[build+1]
./bump.sh

# The version lives in the public app: commit and push it there
cd NekokoLPA2
git commit -am "chore: bump version to 2.0.X"
git push origin master
```

### Publishing

**Release (CI builds Android, Windows and Linux, and creates the GitHub release):**
```bash
./ci.sh
```

Run **Publish Apple** from GitHub Actions on `master` to build NLPA Pro for
iOS and macOS as a universal purchase (Apple ID `6851485891`) and 9eSIM for iOS.
The separate `LITE_IOS` and `LITE_MACOS` targets use the former NekokoLPA 2
record (`6757540723`) and its original signing credentials. Uploads to that listing wait for Pro to be live.
Choose `verify` for a signed build check,
`upload` to deliver the build to App Store Connect, or `submit` to upload and
send it to App Review. If Apple accepted the binary but processing outlasted
the workflow, use `submit_existing` with its exact app tag to resume on Linux.
This action checks the app, platform, version and build and never uploads a
binary. Both submission actions need release notes. When NLPA Pro's App
Store name does not contain NekokoLPA, `submit` adds it to the keywords. Xcode
manages Kosmoneko provisioning with the existing team signing credentials. The workflow takes
the version and build number from the pinned NekokoLPA2 source.

Every workflow runs on GitHub-hosted runners, which are free for this public
repository.

The iOS publisher first builds its VoWiFi framework and codec from source.
Install the pinned Go/gomobile/gobind toolchain described in
[the iOS build guide](NekokoLPA2/docs/ios-vowifi.txt) and put the Go tools on PATH.

**Individual Platform Publish:**
```bash
./publish_android.sh   # Build Android APKs only
./publish_ios.sh       # Build and upload iOS to TestFlight
./publish_macos.sh     # Build and upload macOS to TestFlight
./publish_web.sh       # Deploy the current published release to Cloudflare Pages
./publish_github.sh    # Create GitHub Release with Android artifacts
```

**What each script does:**
- ✅ `publish_android.sh` - Builds universal APK, arm64 APK, and Magisk module
- ✅ `publish_ios.sh` - Builds IPA and uploads to TestFlight via xcrun altool
- ✅ `publish_macos.sh` - Builds PKG and uploads to TestFlight via xcrun altool
- ✅ `publish_web.sh` - Starts the public release's KosmoNeko Cloudflare Pages workflow
- ✅ `publish_github.sh` - Updates changelog repo and creates GitHub Release

**Requirements:**
- GitHub CLI: `brew install gh` + `gh auth login`
- Wrangler: `npm install -g wrangler` + authenticated
- Xcode with valid Apple Developer credentials

**Retry Failed Platforms:**
If a platform fails, you can rerun just that platform locally:
```bash
./publish_ios.sh      # Retry iOS only
./publish_github.sh   # Retry GitHub Release only
```

## Apps

| App | Google Play | App Store | Source |
| --- | --- | --- | --- |
| NLPA Pro | `ee.nekoko.nlpa` | `ee.nekoko.nlpa.pro` | this repository, `std` / `store` flavors |
| NekokoLPA | `ee.nekoko.lpa` | `ee.nekoko.nlpa2` | this repository, `lite` flavor |
| 9eSIM | `ee.nekoko.nlpa.flavor1` | `com.9esim.nlpa` | this repository, `esim9` flavor |
| NLPA 1 Classic | `ee.nekoko.nlpa1` | `ee.nekoko.nlpa` | [iebb/NekokoLPA](https://github.com/iebb/NekokoLPA) |

NekokoLPA and 9eSIM are the lite edition, described in
[build variants](NekokoLPA2/docs/build-variants.md#editions).

`PLAY_BUILD_ONLY=1 ./publish_play.sh --lite` builds NekokoLPA's signed bundle
without uploading it. Google Play signs the installed app with the 9eSIM key,
because cards check the certificate of the installed app, not of the upload.

While Google is reviewing NekokoLPA, releases skip it with a warning, because
a new upload would cancel that review. After the review, run **Publish Android**
again with `play_only`, or leave it to the next release.

## Release Artifacts

After a publish script runs, artifacts will be in `release/vX.X.X/`:

**Android (automatically uploaded to GitHub Releases):**
- `ee.nekoko.nlpa2.std-X.X.X-universal.apk` - Universal APK
- `ee.nekoko.nlpa2.std-X.X.X-arm64-v8a.apk` - ARM64 split APK
- `ee.nekoko.nlpa2-X.X.X.magisk.zip` - Privileged Magisk module

**iOS/macOS (automatically uploaded to TestFlight):**
- Uploaded via `xcrun altool`
- [NLPA Pro builds](https://appstoreconnect.apple.com/apps/6851485891/testflight)
- [NekokoLPA builds](https://appstoreconnect.apple.com/apps/6757540723/testflight)

**Web:**
- Public release source is built and deployed to [web.lpa.ee](https://web.lpa.ee) in KosmoNeko's `weblpa` Pages project; see [the web release guide](NekokoLPA2/docs/web-release.md).

## Changelogs

- **CHANGELOG.md** - The public changelog, a symlink into `NekokoLPA2/`; the GitHub
  release notes are read from it
- **CHANGELOG-private.md** - Notes on the private features

## Development Workflow

1. **Link the overlay** once per checkout: `scripts/assemble.sh --link`
2. **Make changes** in `NekokoLPA2/`. Its git sees only the public files; private
   files are edited through the links and committed here
3. **Update CHANGELOG.md** with user-facing changes
4. **Commit and push** public changes in `NekokoLPA2/`, private ones here
5. **Bump and release**: `./bump.sh`, push the bump in `NekokoLPA2/`, then `./ci.sh`,
   which moves the pointer itself. Public Sync also moves it daily, and Monthly
   Release ships on the 1st without anyone running anything

## Localization Workflow

[TRANSLATIONS.md](TRANSLATIONS.md) has the full flow. In short: edit only
`NekokoLPA2/l10n/app_en.arb`; the Crowdin Sync workflow in the public repository uploads English changes
and commits downloaded translations there. Pointer moves no longer trigger translation sync.

## Documentation

- [AGENTS.md](AGENTS.md) - How the two repositories fit together
- [TRANSLATIONS.md](TRANSLATIONS.md) - Translation flow
- [CHANGELOG.md](CHANGELOG.md) - Version history
- [NekokoLPA2/README.md](NekokoLPA2/README.md) - App documentation

## Links

- **Branding Repository**: https://github.com/iebb/NekokoLPA2-branding (public)
- **Public Repository**: git@github.com:iebb/NekokoLPA2.git (public)
- **Releases**: https://github.com/iebb/NekokoLPA2/releases

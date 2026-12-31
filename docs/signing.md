# Signing and publishing credentials

No signing key is stored in this repository. The Android keystores and every
password are encrypted GitHub Actions secrets in `iebb/NekokoLPA2-branding`:

- `ANDROID_KEYSTORE_9ESIM_JKS`, `ANDROID_KEYSTORE_COMMUNITY_JKS`,
  `ANDROID_KEYSTORE_SAKURA_JKS`, `ANDROID_KEYSTORE_WENZIWANKACOMMUNITYKEY_JKS`
  and `ANDROID_KEYSTORE_NEKOKOBEEF_PFX`: each keystore, base64-encoded. The name
  is `ANDROID_KEYSTORE_` followed by the file name in upper case with every other
  character as `_`.
- `ANDROID_SIGNING_CREDENTIALS_JSON`: an object containing `passwords` (keystore
  basename to password) and `gradle_properties` (the contents of
  `android/key.properties`).
- `GOOGLE_PLAY_SERVICE_ACCOUNT_JSON`: the service-account JSON for both branded
  Play applications.

`scripts/restore_keystores.sh` writes the keystores into `signer/` with mode 0600
at the start of a signing job, and `--cleanup` deletes them when it ends.
`signer/` is ignored except for `apksigner.jar`. The overlay restores
`android/key.properties` with mode 0600 when assembling. APK signing reads
password environment variables through `apksigner`'s `env:` option. Play
publishing restores a separate temporary service-account file for each job and
removes it afterward.

To replace a keystore secret:

```bash
base64 -i 9esim.jks | gh secret set ANDROID_KEYSTORE_9ESIM_JKS -R iebb/NekokoLPA2-branding
```

`signing/multi.lineage` is the public rotation proof; Android embeds it in every
APK it signs, so it is not secret.

For local releases, put the keystores in `signer/`, keep the signing JSON in
`~/.config/nekokolpa/kasutera-signing.json` or set
`NLPA_SIGNING_CREDENTIALS_FILE`, and set `GOOGLE_PLAY_SERVICE_ACCOUNT_FILE` to an
untracked service-account file for Play publishing. Do not put credentials in
command arguments or logs.

The signing jobs run on GitHub-hosted runners. They trigger only on pushes and
manual dispatch, never on pull requests, and skip in forks. Workflow runs from
outside contributors' pull requests need approval.

Run the **Validate signing credentials** workflow to test the secrets against
the five keystores and validate the Play key without building or publishing a
release. Apple credentials are the `APPLE_*` secrets used by `publish_apple.yml`.

The build/flavor engines, credentials loader, lineage helper and Play uploader
are public under `NekokoLPA2/scripts/`. This repository supplies only
`private/scripts/build_variants.json`, `private/scripts/flavors.json`, the
artifact manifest and deployment choices.

## Apple SDK selection

For Pro, Lite and 9eSIM, **Publish Apple** selects the newest stable Xcode
installed on the hosted Xcode 27 image. It checks the device SDK before
building and compares the exported IPA or PKG's `DTSDKName` with that SDK
before upload. Both iOS and macOS require SDK 27 or later. If the runner is
busy, wait for capacity. Do not switch to an older SDK.

Use `action=verify` to build, sign and inspect the packages without uploading
them. The `submit_existing` action resumes a build already accepted by Apple
and does not recompile it or change its SDK.

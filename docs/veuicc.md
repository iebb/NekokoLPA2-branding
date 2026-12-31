# vEUICC for NLPA Pro

vEUICC runs a software eUICC inside the app for SGP.26 laboratory tests. Use
a test identity and a matching lab SM-DP+. No eUICC signing keys, sample
identities or preconfigured cards ship with NLPA. The SGP.22 v2 card engine
runs in a Dart isolate. It uses the project's ASN.1 runtime and Pointy Castle.
It stores the SAIP profile elements, including applet data. It does not run
Java Card code or provide a modem or network registration bridge.

## Add a card

1. Open **Settings → Connectivity → vEUICC → Add a test eUICC**.
2. Choose all identity files together, or select one ZIP with the files in
   a single directory. Use the Vesta names below. No password is required.
3. Check the 32-digit EID read from the eUICC certificate. Enter a card
   name and the lab SM-DP+ host. Include any explicit port in the address.
   Omit the scheme, path and matching ID.
4. Tap **Add a test eUICC**. The card appears after the reader checks
   the certificate chain, EID, signing key and server configuration, and
   closes the initial session. A failed import leaves existing cards alone.
5. Select **vEUICC · <name>** from the normal reader list. Use the usual
   profile download, enable, disable, delete and notification actions. Use
   the same SM-DP+ address in the activation code and identity configuration.

| Files | Purpose |
| --- | --- |
| `ci.der`, `eum.der`, `euicc.der` | Test CI, manufacturer and eUICC certificates in DER |
| `euicc-key.pem` | Corresponding unencrypted EC signing key in SEC1 or PKCS#8 PEM format |
| `dpauth.der` and `dppb.der`, or `dp-oid.der` | SM-DP+ certificate pins or service OID. Choose one method |
| `server-ci.der`, `dp-subca.der`, `dp-ci-subca.der`, `ci-subca.der`, `eum-subca.der` | Optional issuers where required by the chain |
| `ds-address` with either `dsauth.der` or `ds-oid.der` | Optional SM-DS policy, with `ds-ci.der`, `ds-subca.der` or `ds-ci-subca.der` as needed |
| `card.json`, `applets.json` | Included in a full export. The manifest fills in the form. The JSON restores the card state |

Use the flat, single-identity Vesta layout. Folder trees for additional
identities or multiple server policies are unsupported. ZIP entries can be
stored or deflated. The applets.json limit is 64 MiB and each other file is
limited to 128 KiB. The ZIP itself is limited to 65 MiB.

The reader accepts the flat identity files used by
[Vesta](https://github.com/damonto/vesta/tree/d62438de9ce743dbc39e211250098985a03e66a0/docs/references/gsma/sgp26-test-identity).
Only the identity files are portable between the two engines. A ZIP with
`applets.redb` is rejected. Selecting only the certificates and key creates
a fresh card. Keep any existing redb data with its original reader.

## Inspect, export and delete

**The signing key, profiles, applets and exported ZIP are plaintext at the
application level. Use only disposable test credentials.** Anyone who can
read these files can read their contents. Keep the source files, device and
exports under lab access controls. Never commit them.

Expand a card in Settings to see its EID and local directory. **View signing
key** reads the PEM on demand. **Export card as ZIP** asks for confirmation,
closes an idle card, snapshots its files and reconnects it. Export and
deletion are refused while a channel is busy. Reimporting a ZIP creates a
separate reader with a fresh local ID, even if the EID matches another card.
The LPA's own per-EID preferences and history are separate from the export.

Each card has a directory named `vEUICC/<random-id>` under application
support, or under the app's `no_backup` on Android. The directory inherits the
operating system's app access controls. The pure Dart reader does not set an
Apple backup exclusion flag. Device or desktop backups can contain the files.
Deleting a card removes its local directory. Backups, picker caches, exports
and LPA history may remain.

## Storage and session behavior

- `card.json` holds the label, EID and configured server address.
- `euicc-key.pem` is the original signing key. The key is read when the
  worker opens the card and when explicitly viewed or exported.
- `applets.json` is versioned, human-readable JSON. Each profile stores its
  ICCID in EF-ICCID order, AID, enabled state, nickname, metadata and an
  ordered list of hex-encoded SAIP elements. The file also contains the
  configured default SM-DP+, notification counter and pending signed entries.
  Writes use a temporary file in the same directory and a rename.
- The worker checks the certificate identity, key pair, server signatures,
  bound package authentication and profile ICCID. It keeps challenge, session
  and ephemeral keys in memory. Closing the logical channel discards them.
- Use SGP.26 lab identities with a P-256 or brainpoolP256r1 named curve and
  ECDSA/SHA-256. The tested setup uses Variant O and a loopback SM-DP+.
  This is a laboratory implementation with a limited ES10 command set.
  It does not implement full SGP.22 conformance or SGP.22 v3.

## Build and test

The plugin is in `private/lib/veuicc`. It adds no native library, build
hook or external service. Prepare a Pro flavor before building. The plugin is
available on `std`, `store` and `privileged`. Lite and 9eSIM omit it from their
registry. The public app supplies generic reader and settings hooks.
Historical public tags without these hooks skip the plugin during assembly.
Web and HarmonyOS do not offer this adapter.

```sh
./scripts/assemble.sh --link
cd NekokoLPA2
python3 scripts/prepare_flavor.py std
flutter pub get
flutter test --dart-define=APP_VARIANT=std test/veuicc
```

To exercise the card engine, set `VEUICC_TEST_IDENTITY` to the local
SGP.26 test identity folder from the Vesta test kit. For the complete
download and notification test also set `VEUICC_TEST_LOCAL_SMDP=1` and start
a matching pySim lab SM-DP+ at `127.0.0.1:18443` with order `VESTA`.
Use the host alone in profile notification metadata. Some lab servers copy
the port into this field, which is invalid. The test directs the signed
notifications explicitly to the loopback server and checks its HTTP 204
receipts before removing the matching queue entries. It never changes
the application's normal notification address checks.

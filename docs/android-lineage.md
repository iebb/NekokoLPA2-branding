# Private lineage recipe

The signing helper and its integration tests are maintained in [NekokoLPA2](../NekokoLPA2/docs/android-lineage.md).

This overlay retains the existing five keystores, `signing/multi.lineage`, and the experimental `ee.nekoko.nlpa2.multi.lineage` identity. The order remains Sakura, Community, 9eSIM, WenZiWanKa, Nekoko. These keys and proof have not been regenerated or replaced.

```sh
./scripts/assemble.sh --link
cd NekokoLPA2
python3 scripts/android_lineage.py create --legacy-multi --out ../signing/multi.lineage
# Creation refuses to overwrite the proof already present.
python3 scripts/build.py lineage android
```

The experimental build remains outside the normal release matrix and Play submissions. It requires separate device validation; it is not a replacement update for the existing multi-signed package.

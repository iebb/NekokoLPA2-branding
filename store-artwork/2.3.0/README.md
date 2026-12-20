# 2.3.0 store artwork

Two generated backgrounds were combined with the existing exact logos and fresh, real 2.3.0 iOS app screens. Profile names, card identifiers and activation data in the screenshots are fictional samples. The capture hook was isolated from all distributed builds.

## Final exports

- `exports/std/`: three 1242 x 2688 iPhone screenshots and one 1024 x 500 Google Play feature graphic for NekokoLPA.
- `exports/9esim/`: three 1290 x 2796 iPhone screenshots and one 1024 x 500 Google Play feature graphic for 9eSIM.

The iPhone screenshots replace the corresponding en-US phone sets for version 2.3.0. Existing iPad and macOS screenshots are retained. Google Play feature graphics update the en-US listings; Android screenshots are retained.

`manifest.json` records exact ImageGen prompts, source commits, hashes and export dimensions. `current-screens/` preserves native UI captures; `capture-source/` preserves the temporary capture code and deterministic compositor. `source-screens/` preserves the prior store artwork for recovery.

Delivery readbacks are recorded in `apple-artwork-state.json` and `google-play-artwork-state.json`. Apple processing must be COMPLETE for every uploaded screenshot. Store review and public availability are separate states.

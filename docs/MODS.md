# Local texture packs and mods

## Supported profile

The Phase 1 manager supports the dedicated SORA adapter. Use the Kairo launch patch followed by `adapters/sora-textures.patch` in the separate SORA worktree and rebuild that bundle. Stock SORA and earlier launch adapters do not honor the Kairo texture environment flag. The manager does not write into the stock SORA directory or another application's preference domain.

The implementation follows SORA's `src/azahar_fuji_mac/Swift/SoraPacksView.swift`, `FujiBridge.mm` and `src/video_core/custom_textures/custom_tex_manager.cpp`. At launch the engine builds its effective title profile from the 16-digit title ID. Kairo sets the per-process flag `KAIRO_TEXTURES=1` for a managed active texture pack. The patched bridge uses it to set the in-memory title override `useCustomTextures` before applying graphics settings. Placing files alone does not enable that override.

## Workflow and format

Select the game first and choose an **unpacked local folder**. Import places a private copy on the inactive shelf. Enable it before Play, disable it to return to the previous unmodified directory layout, or remove it to archive the copy. Up to one managed texture tree and one mod tree may coexist per game. Combine compatible folders upstream if a game has multiple layers. Neither cloud distribution nor arbitrary archive extraction is enabled.

- The texture root may contain nested directories. Default names use the engine's `tex1_<width>x<height>_<hex hash>_<format>` convention. PNG and KTX 1 are recognized. DDS requires a manifest with `skip_mipmap` set to false. File signature checks catch missing or obviously invalid image headers. SORA performs actual decoding.
- A root `pack.json` supplies an optional version and filename mappings. A texture manifest must have boolean options for `flip_png_files`, `skip_mipmap` and `use_new_hash`. When supplied, a title ID must agree with the selected game. Missing version information remains unspecified.
- A mod root contains a populated `romfs`, `romfs_ext` or `exefs` directory, or one of `code.ips`, `code.bps`, `exheader.bin` or `code.bin`. Only install trusted local mods. Format checks do not establish authorship, safety or game revision compatibility.
- A conflicting 3DS title ID component, symlinks, special files, excessive nesting, more than 100,000 entries or more than 8 GiB of payload prevent admission. A folder without a title identifier requires the user's choice of game. An accepted tree is structurally compatible. Kairo cannot prove that every texture hash matches a particular revision.

## Storage and failure behavior

All Kairo paths below are relative to its local application support root. Payloads are local, separate from saves and reproducible game caches.

| State | Directory |
|---|---|
| Inactive | `Packs/<game-id>/textures` or `Packs/<game-id>/mods` |
| Active texture | `Sessions/<game-id>/load/textures/<UPPERCASE-TITLE-ID>` |
| Active mod | `Sessions/<game-id>/load/mods/<UPPERCASE-MOD-ID>` |
| Removed | `RemovedPacks/<unique-id>` |

The mod ID clears the 3DS update bit pattern according to SORA's ComputeModID. Every package receives an internal .kairo-pack receipt. The worker must hold its session lock for mutations and preflight. It first validates the selected source, then uses a local copy-on-write clone where possible or a regular copy, and rechecks the staged tree. Exclusive renames change state without replacing conflicting folders. An existing unmanaged destination stays protected. Kairo does not merge or delete those files. Deactivation and removal never modify the original import source. Archive copies and interrupted staging directories can consume disk until manually reviewed.

Preparation checks managed active trees for unsafe entries, changed byte counts and supported content. This is a structural check with no signature or per-file digest. It assumes a trusted quiescent local filesystem. It does not guard against malicious concurrent writers or certify a rendered frame.

## Tests

```sh
clang -fobjc-arc -Wall -Wextra -Werror native/packs.m tests/packs.m -framework AppKit -o build/test-packs
build/test-packs
# Optional local read-only source. Never set in CI.
build/test-packs "$AUTHORIZED_LOCAL_TEXTURE_FOLDER"
```

The synthetic test checks mismatched title, invalid manifest, nested and top-level symlinks, ownership conflicts, byte preservation, mod and texture state changes. It also passed locally under AddressSanitizer and UndefinedBehaviorSanitizer. An authorized 16,426-PNG texture directory, approximately 1.4 GiB, passed an isolated local import, activation, preflight, deactivation and archival. One sample took 5.46 seconds for import and 1.17 seconds for activation plus preflight. This measures file handling. It does not prove a specific replacement texture appeared in the emulator.

A separate isolated Kairo worker session imported and enabled that same texture set, then launched the matching local title with the patched SORA adapter. The emulator log reported custom textures enabled and legacy defaults for this pack. Missing texture hash warnings were present. SORA exited cleanly on request and the worker recorded nine seconds. No existing save directory was used. A second test used SORA's Metal screenshot API directly against an isolated copy of the active tree. It produced real game frames. Those local images are excluded from source control.

### Visual replacement check

Two disposable roots ran the same title with the same SORA Metal binary, 2× resolution, guest input sequence and 800 × 960 capture size. One had the copied pack and the process flag enabled. The other had no pack and the flag disabled. The final settings log in each run agreed with the requested mode.

For each run, seven title-screen samples were taken at two-second intervals. The upper 175 rows of the lower display (x 0–799, y 480–654 in the combined frame) remained pixel-identical within each run. Across modes, 80,484 of those 140,000 RGB pixels differed. Of those, 72,967 changed by at least eight levels in at least one 8-bit channel. The character illustration showed visibly sharper linework with the pack enabled. The comparison excludes the moving background on the top display. This confirms a visible effect on the tested screen, with no assertion of complete replacement coverage.

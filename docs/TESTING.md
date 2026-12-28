# Validation

## 0.3.0

scripts/test.sh includes native NX fixtures, save vault, Switch catalog and selective sharing suites. tests/unified.py drives the actual worker with synthetic installed apps and native profile trees. It covers discovery, import, retries, replacement, interrupted sessions, local changes, cloud consent and stale previews. The optional live provider procedure in SAVE_MANAGEMENT.md requires a signed-in test machine. No CI test should depend on personal software or credentials.

Build with scripts/build.sh --release. Run .tools/blood/bin/blood check, then scripts/test.sh from the repository root. Tests use synthetic inputs. Avoid concurrent compiler operations on the same Blood store.

- Six native programs exercise archive limits and path handling, cloud transport using a local folder, cartridge parsing and icons, cache and manifest storage, package safety and catalog variants.
- Five Blood tests include a 200-trial verify.property pagination check and a UI test sending Down and Up through the actual scene to select All Games, open a card and queue Play. The synthetic window is not a full macOS input test.
- Fourteen Python worker tests including immutable export exercise separate process restarts, folder and file import, duplicate content, edits, invalid artwork, malformed inputs, lock contention, redirected paths, corrupt or missing history, recovery, offline retries and two-device conflicts including a 10 MiB save.
- Optional live tests are build/test-cloud --icloud and python3 tests/icloud.py. Both leave isolated Kairo-Test-UUID folders in the current user's iCloud Drive. The latter requires an active provider and a built binary. These tests are excluded from CI.
- For manual validation select a compatible SORA adapter and a legally owned game. Open its card, press Spielen, verify the separate process and quit SORA. Alternatively pass --play followed by a persisted content ID to build/Kairo.app/Contents/MacOS/Kairo. Verify the recorded time, then relaunch and check the same library. Test recovery only in an isolated root.

In Phase 0 on macOS 26.7.4 arm64, the development and release apps each launched a real cartridge via --play. Two clean sessions recorded 12 seconds combined. One existing in-game save directory was copied into a dedicated Kairo game root and archived. No original save was replaced. The short sessions did not establish that the emulator wrote new game progress. Synthetic changes and recovery were tested separately. The desktop automation service did not authorize Kairo input. Screenshots came from Blood's own presented frames, excluding macOS window borders. See [benchmarks](PERFORMANCE.md).

## Phase 1

The default suite also runs eight migration, profile and artwork cases and six session regressions. Provider access, disk exhaustion, GUI frame capture and real emulator sessions remain opt-in. See [storage](ICLOUD_SYNC.md), [emulators](EMULATORS.md), [packs](MODS.md) and [performance](PERFORMANCE.md). Run tests/storage_disk.py only on a Mac with permission to mount a disposable HFS+ image.

For development captures, launch the executable inside the app with KAIRO_ROUTE set to overview, library, detail, history, cloud, artwork, packs, emulator, profile, storage or settings. KAIRO_VIEWPORT accepts 960x650, 1280x800, 1440x900, max or full. KAIRO_THEME accepts dark or light. KAIRO_SNAPSHOT writes the rendered content on presentation. A window-only system capture also includes macOS controls. Avoid publishing personal frames or databases. Use KAIRO_TEST_ROOT to isolate state.

## 0.2.1 profile regression

The default suite includes native inventory and backup checks, isolated blank-slot rejection and two mock application bundles. Run the GUI tests and live emulator probes sequentially. Use APFS copies of the data directory under a new absolute test root, a copied preferences plist and the explicit test adapter described in [SORA comparison](SORA_COMPARISON.md). Never point a fixture at installed data. Verify the per-game profile, backup manifest checksums, two successive launches after changing and removing settings, an interrupted session and unchanged stock preferences. Use the [graphics matrix](GRAPHICS.md) for private comparisons.

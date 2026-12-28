# Validation

Build with scripts/build.sh --release. Run .tools/blood/bin/blood check, then scripts/test.sh from the repository root. Tests use synthetic inputs. Avoid concurrent compiler operations on the same Blood store.

- Three native programs exercise archive limits and path handling, cloud transport using a local folder, and cartridge parsing and icons.
- Five Blood tests include a 200-trial verify.property pagination check and a UI test sending Down and Up through the actual scene to select All Games, open a card and queue Play. The synthetic window is not a full macOS input test.
- Thirteen Python worker tests exercise separate process restarts, folder and file import, duplicate content, edits, invalid artwork, malformed inputs, lock contention, redirected paths, corrupt or missing history, recovery, offline retries and two-device conflicts including a 10 MiB save.
- Optional live tests are build/test-cloud --icloud and python3 tests/icloud.py. Both leave isolated Kairo-Test-UUID folders in the current user's iCloud Drive. The latter requires an active provider and a built binary. These tests are excluded from CI.
- For manual validation select a compatible SORA adapter and a legally owned game. Open its card, press Spielen, verify the separate process and quit SORA. Alternatively pass --play followed by a persisted content ID to build/Kairo.app/Contents/MacOS/Kairo. Verify the recorded time, then relaunch and check the same library. Test recovery only in an isolated root.

On macOS 26.7.4 arm64, the development and release apps each launched a real cartridge via --play. Two clean sessions recorded 12 seconds combined. One existing in-game save directory was copied into a dedicated Kairo game root and archived. No original save was replaced. The short sessions did not establish that the emulator wrote new game progress. Synthetic changes and recovery were tested separately. The desktop automation service did not authorize Kairo input. Screenshots came from Blood's own presented frames, excluding macOS window borders. See [benchmarks](PERFORMANCE.md).

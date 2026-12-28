# Blood evaluation for Phase 0

## Reproducible installation

The [Blood website](https://blood-lang.org/) links the official toolchain. The [v0.0.25 release](https://github.com/anomalyco/blood/releases/tag/v0.0.25) was the latest GitHub release returned by `gh release view -R anomalyco/blood` on 2026-12-28. The [upstream README](https://github.com/anomalyco/blood/blob/v0.0.25/README.md) calls it pre-alpha and warns of breaking changes and incomplete ownership checks. Kairo pins 0.0.25 (store vintage #e480e909), macOS arm64, upstream commit `427981f4d5a53da52eaa1f70b75170bd23c2de46`.

On Apple Silicon, macOS 15+ with Xcode Command Line Tools installed, run from the project root:

```sh
scripts/bootstrap.sh
export PATH="$PWD/.tools/blood/bin:$PATH"
blood --version
blood check
scripts/build.sh
open build/Kairo.app
```

The bootstrap downloads a pinned [official installer](https://github.com/anomalyco/blood/blob/v0.0.25/tools/install/install.sh) and release archive, validates both SHA-256 digests, then calls the installer's local-archive mode in a private project directory. It leaves shell startup files alone. First installation and fetching uncached dependencies require network access. The project follows [package.blood](https://github.com/anomalyco/blood/blob/v0.0.25/docs/guide/packages.md) with a source directory and a package lock. Run `blood pkg lock` only when intentionally changing dependencies. Keep the toolchain version, artifact checksums and dependency lock together during upgrades. The app bundle is assembled by the build script with a plist and local ad hoc signature. Signing for distribution and notarization remain separate work.

## Evidence and tradeoffs

Reviewed the pinned [agent instructions](https://github.com/anomalyco/blood/blob/v0.0.25/AGENTS.md), [Blood skill](https://github.com/anomalyco/blood/blob/v0.0.25/skills/blood/SKILL.md), [examples](https://github.com/anomalyco/blood/tree/v0.0.25/examples) and the language and host APIs in the repository. Use `blood guide`, `blood map` and `blood show` against the pinned version when examples disagree with source.

- On macOS 26.7.4 arm64, the installer passed both a manual verified-archive install and a fresh isolated bootstrap. The generated `blood new hello` example passed one test and printed its greeting. A standalone `extern service` passed a UTF-8 byte slice to an ARC-enabled Objective-C function linked with AppKit and received the expected length.
- Built and opened the [Prefs switch](https://github.com/anomalyco/blood/blob/v0.0.25/pkg/ui/app/guide_tests.blood) in a temporary project. The high-level `ui.app.run` opens a standard dark window and hides its texture host. Kairo instead uses the lower-level [smoke example](https://github.com/anomalyco/blood/blob/v0.0.25/pkg/ui/examples/smoke.blood) loop with Window, Scene, poll_inputs_with, step_with, present, upload_image and release_image. The [macOS renderer](https://github.com/anomalyco/blood/tree/v0.0.25/pkg/ui/mac) uses AppKit, CoreText and Metal. Local screenshot checks included isolated test data in both appearance modes. The renderer's screenshot API works independently of desktop recording permission.
- [Standard services](https://github.com/anomalyco/blood/tree/v0.0.25/std/sys) cover files, processes and clocks. [Structured tasks](https://github.com/anomalyco/blood/blob/v0.0.25/std/tasks.blood) exist. The app uses a serialized child worker and asynchronous native process and pipe handling to keep emulator waits and file access away from the render loop. The UI polls for worker responses at roughly 350 ms when idle. Startup cost, state serialization and cancellation are tradeoffs to revisit.
- [SQL adapter](https://github.com/anomalyco/blood/blob/v0.0.25/pkg/sql/sqlite/package.blood) uses Blood's bsqlite implementation. Declare transitive capability grants explicitly. Verify compatibility against standard SQLite readers, interrupted transactions and upgrades before expanding persistence. The database is device-local.
- [Blood image](https://github.com/anomalyco/blood/tree/v0.0.25/pkg/image) supports decode and resampling. Its documented default decode omits EXIF rotation and ICC transforms. ImageIO supports transformed platform thumbnails and NSCache eviction. Kairo also needs the emulator-specific icon extraction path.
- [FFI](https://github.com/anomalyco/blood/blob/v0.0.25/docs/guide/ffi.md) allows symbol-scoped C linkage with per-OS sources, flags and frameworks. Platform code handles panels, NSWorkspace, app bundle detection, process lifecycle, cloud resource keys, file coordination, safe file operations, hashing, archive IO and thumbnail generation. CommonCrypto provides SHA-256 because upstream warns about unaudited cryptography. The native boundary is substantial. Isolate portable archive and path rules further before a Windows port.
- The [testing guide](https://github.com/anomalyco/blood/blob/v0.0.25/docs/guide/testing.md) covers native tests and verification. In an isolated UI copy with five test records, a `verify.property` check passed 200 trials (seed 494, arbitrary u32 page index, select_rows must clamp to a valid page). This exploratory test is separate from project CI. It provides sampled evidence only. A future finite-state save-history model should check concurrent edits, retries and recovery.

## Portability and risks

Blood ships a Windows x86-64 archive. [Windows bootstrap](https://github.com/anomalyco/blood/blob/v0.0.25/docs/windows-bootstrap.md) is experimental and requires Clang, lld-link, Microsoft C++ tools and Windows SDK. The [UI package](https://github.com/anomalyco/blood/blob/v0.0.25/pkg/ui/package.blood) includes Win32, Direct3D 12, DirectWrite and accessibility sources. Kairo still requires a Windows host, symbol fallbacks, app packaging, native process and lock handling, path validation and an independently tested iCloud for Windows adapter. No Windows run is implied.

Upstream issue triage found [compiler evaluation memory growth](https://github.com/anomalyco/blood/issues/10866), [Windows exFAT cache behavior](https://github.com/anomalyco/blood/issues/10860) and [dependency version handling](https://github.com/anomalyco/blood/issues/10851). These are upstream reports, not locally reproduced defects. No fundamental macOS compiler blocker was required to run the tested UI.

**Recommendation.** Keep pinned Blood for the first Phase 1 iteration. The native render loop, testing and SQL integration are usable. Require a Windows build spike, reproducible transaction recovery tests and compatibility checks before broad deployment. Re-evaluate the size of platform-specific code and the cost of each compiler upgrade at that gate.

## Phase 1 decision

Keep 0.0.25 for the next platform experiment. The direct motion dependency resolves to the same pinned upstream revision. The renderer uses View.spring with motion.SWIFT for hover, a reduced-motion preference, measured scroll position and explicit texture lifetimes. Compile-time ownership checks required an owned clone of the short date slice. Explicit comparisons removed ambiguity in the timing probe. Neither case required bypassing verification or changing toolchains.

Blood still controls program entry, event handling, layout, SQL and save/session policy. The Objective-C adapters have grown to a comparable source size. Moving portable validation and catalog logic behind typed Blood interfaces is a prerequisite for an economical second platform. Keep NSURLSession and Keychain behind the macOS boundary. The [Windows probe](WINDOWS.md) and [frame trace](PERFORMANCE.md) are the next decision gates.

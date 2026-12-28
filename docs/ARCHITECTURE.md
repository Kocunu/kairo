# Architecture

## Unified Library

The existing games row remains the installation record. An idempotent additive migration adds editions and play_sessions without replacing user metadata. A title initially refers to one installation. A future explicit grouping can share editions.game. Restore compatibility always depends on the independently verified scope. An event-confirmed session and its elapsed time update are committed together where record_time is used.

Blood routes requests to [runtime adapters](RUNTIMES.md), chooses a save scope and controls opt-in. The local worker owns the database and serializes its native requests. UTF-8 tab-delimited strings cross the bridge synchronously and the callee retains no caller memory. The [vault](SAVE_MANAGEMENT.md) and [library exchange](SHARING.md) have separate histories. No local SQLite file is replicated.

## Profile boundary in 0.2.1

Blood resolves the per-game selection before the machine-wide default. Discovery prefers an existing installation or SORA data tree. Without either, the legacy isolated workflow remains available. A missing adapter blocks native launch. The worker rechecks the bundle, local cartridge and title before starting a child. It never imports native files into the isolated version graph. A title-specific review marker survives crashes. Manual backup after inspection can clear it. An independent lock covers preflight and postflight snapshots, with the adapter holding the same lock while running. Stock SORA does not participate, so never start it concurrently.

The existing UTF-8 TSV bridge carries profile origins and inspection results. The worker derives paths locally, inspects the requested game on demand and returns copied strings. No new pointers cross the boundary. See [adapter audit](SORA_COMPARISON.md), [save discovery](SAVE_DISCOVERY.md) and [graphics validation](GRAPHICS.md).

The Blood program has two entry paths. The main process owns the Metal scene and input. Its actions launch the same executable as a short-lived worker with an argument vector. The worker owns SQLite, filesystem I/O and, for Play, a foreground emulator child. One root lock serializes worker access. A per-game lock prevents restore while the adapter holds a session. The worker releases the game lock before spawn and reacquires it after exit. All clients must follow the same locking protocol.

| Boundary | Ownership |
|---|---|
| src/ui.blood | German UI, message reducer, layout, filtering, texture lifecycle |
| src/views.blood | Featured art, virtualized grid, details, gallery, packs and storage |
| native/images.m | Background ImageIO decoding, aspect fit, swatch and mask |
| native/catalog.m | Product catalog, NSURLSession, parsing, Keychain and variant cache |
| native/profiles.m | Application bundle inspection and literal argument vectors |
| native/storage.m | Content manifests, staged copies, offline pins and export |
| native/packs.m | Receipts, folder validation and exclusive moves for SORA |
| src/model.blood | Typed game view, polling and byte-slice FFI |
| src/library.blood | Blood sql.sqlite.Open, bound SQL, import and per-device settings |
| src/profile.blood | Format checks, profile data, title path mapping, optional metadata contract |
| src/saves.blood | Session ordering, history graph, conflict rules and recovery |
| native/bridge.m | AppKit panels, ImageIO, native appearance and accessibility settings, worker pipe, NSTask, flock, Finder, OS log |
| native/rom.m | Bounded cartridge reads and SMDH to PNG conversion with AppKit |
| native/archive.m | Secure local directory packing, exclusive creation and atomic directory swaps |
| native/cloud.m | File coordination, resource values, hydration and CommonCrypto SHA-256 |

The native process adapter handles AppKit and NSTask lifecycle because session timing requires an engine signal and per-process exit status. Parallel image decoding uses ImageIO and dispatch queues. Native storage uses exclusive rename and streaming file descriptors to bound memory and preserve prior directories. These platform operations require APIs beyond the generic Blood services. SQL, launch decisions, navigation and version selection remain Blood code. Windows must replace the Darwin implementations. Do not share open SQLite files.

The FFI transports UTF-8 byte slices synchronously. A request returns a result length, then read copies that many bytes from process-local storage. This pair is single-threaded per process. Command and response fields are tab-separated, rows newline-separated. Import rejects tabs and line breaks. The UI drains the worker pipe asynchronously and polls for the completed state. Background images use an independent count-limited NSCache. The worker logs generic database failures without paths or game data.

## Local layout

Under `~/Library/Application Support/Kairo`, library.sqlite contains games and prefs. A game ID is the lowercase SHA-256 digest of the cartridge bytes. Title IDs are separate and only used for emulator paths. The prefs table contains device ID, executable, cloud folder, last known sync status, active version and review flags. Artwork holds imported images. Sessions/<game-id> is a separate writable SORA root. Versions/<game-id> is immutable local history. Quarantine stores crash copies where possible. Caches/Kairo/Games under the user's Library holds disposable, verified game copies. No cleanup command removes cloud files.

A clean session is timed from KAIRO_STARTED to child exit using system uptime. Time includes paused emulation. The review flag is stored before spawn. If the worker disappears or the child crashes, automatic launch is blocked until explicit recovery or backup. A crash copy is best effort. Reconcile checks hashes and parent links before selecting a save. See [storage protocol](ICLOUD_SYNC.md). Integrity checks detect accidental damage. They do not authenticate a malicious cloud writer.

## Phase 1 contracts

Startup creates any missing presentation table and fills absent per-game rows. Manual cover paths remain in games. Hero and logo paths live in presentation. Catalog suggestions are resolved at read time. SQLite stays local. A shared manifest accepts data fields only. Executables, profile selection, switches and absolute paths are local decisions. A custom emulator receives a verified sidecar-safe game copy in its persistent session directory. This copy is outside the cache quota.

The app submits at most one worker job at a time. Its private progress file reports provider observations while a background task drains the child pipe. The UI polls this small file while busy. Image workers own immutable keys and NSData until delivery to the main queue. A synchronous FFI call copies ready RGBA bytes into a caller-owned slice. No worker retains that slice. The UI holds at most 64 textures and releases entries leaving the working set. The decoded NSCache has a 40 MiB cost target and a 48-entry target. Neither is a total process memory ceiling.

Blood owns scene composition, input, filtering, SQL, session decisions and the version graph. Objective-C also implements substantial provider parsing, quota and pack rules. Keep the platform contracts under regression tests and reduce this duplication before adding another host.

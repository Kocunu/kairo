# Architecture

The Blood program has two entry paths. The main process owns the Metal scene and input. Its actions launch the same executable as a short-lived worker with an argument vector. The worker owns SQLite, filesystem I/O and, for Play, a foreground emulator child. One root lock serializes worker access. A per-game lock prevents restore while the adapter holds a session. The worker releases the game lock before spawn and reacquires it after exit. All clients must follow the same locking protocol.

| Boundary | Ownership |
|---|---|
| src/ui.blood | German UI, message reducer, layout, filtering, texture lifecycle |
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

# iCloud Drive transport

## 0.3.0 opt-in

Select a dedicated trusted folder for profile checkpoints. Folder choice alone publishes nothing. Enable each game and profile separately. Changing that folder resets grants. Pause stops the new profile exchange and library sharing. The older isolated cartridge transport below has its own controls.

For the existing SORA profile, NXNative, managed mGBA and registered dedicated saves see [save protocol](SAVE_MANAGEMENT.md). Startup compares the last managed local profile against the current checkpoint without publishing it. A changed game must pass preflight before automatic adoption. Concurrent REN sync blocks Kairo reconciliation. [Sharing](SHARING.md) uses explicit send, preview and local acceptance per category. Neither protocol uploads an app, shader cache or controller settings by design. Only point custom profiles at dedicated save folders.

## 0.2.1 scope

Automatic save reconciliation below applies only to isolated Kairo sessions. The existing SORA profile keeps saves, local backups, both sets of state slots, configuration, layout, controls, shader caches and packs on this Mac. Explicit cartridge staging remains available. No profile switch initiates migration. Shared play time, mods, packs and compatible state replication remain future work.

A user-selected folder is an ordinary filesystem location. The macOS adapter
does not request a private ubiquity container or access CloudKit. The user's Mac
manages the Apple account and iCloud Drive. The local unsandboxed test binary
worked without iCloud entitlements or a developer account. System privacy
permissions, sandbox bookmarks and the user's provider configuration still
matter. Using app-specific iCloud Documents or CloudKit would require
[configuring the iCloud capability and containers](https://developer.apple.com/documentation/xcode/configuring-icloud-services).

## Adapter contract

Run these synchronous functions on workers. Foundation exposes URL resource
keys, provider notifications and coordination that ordinary file APIs lack.

- KFetch checks provider status, requests [a download](https://developer.apple.com/documentation/foundation/filemanager/startdownloadingubiquitousitem(at:))
  if needed and polls fresh URL values for up to 45 seconds. A downloaded
  but stale version is insufficient. Individual OS calls can take longer.
  [NSMetadataQuery](https://developer.apple.com/documentation/foundation/nsmetadataubiquitousitempercentdownloadedkey)
  can provide percentage data where available. Phase 1 reports measured percentages when available, otherwise stages.
- KStage accepts a matching SHA-256 cache entry offline. This is safe for
  content-addressed immutable files. A cache hit says nothing about newer saves.
  On miss the adapter coordinates source and destination, hashes the temporary
  copy and publishes with exclusive rename. A mismatch leaves existing data
  intact. Only the local copy should be passed to the emulator.
- KPublish copies one immutable file using [NSFileCoordinator](https://developer.apple.com/documentation/foundation/nsfilecoordinator)
  and exclusive rename. Repeating an identical write succeeds. Reusing the
  same name for different bytes fails. Use unique IDs, publish payload before
  manifest, validate referenced files on receipt and keep local history.
  Provider ordering is not guaranteed. Coordination is local to the Mac.
- KStatus uses NSURLIsUbiquitousItemKey and provider metadata. A write to
  the folder is distinct from [an upload acknowledgement](https://developer.apple.com/documentation/foundation/urlresourcevalues/ubiquitousitemisuploaded).
  This does not imply another machine has received the file. A missing provider
  flag gives local status only. Query each immutable file separately.
- Provider conflicts are checked via URL metadata and [NSFileVersion](https://developer.apple.com/documentation/foundation/nsfileversion).
  They block copying. The adapter never resolves or deletes conflicting
  versions. Divergent history with different filenames needs independent
  ancestry checks at the application layer.
- Keep SQLite, device configuration and writable saves local. Never run cache
  removal against the selected folder. [Provider eviction](https://developer.apple.com/documentation/foundation/filemanager/evictubiquitousitem(at:))
  is exercised only on a freshly created test fixture after upload confirmation.
  On Windows replace these macOS functions with a provider-aware backend.
  Placeholder hydration, conflict reporting and acknowledgement on Windows
  have not been tested.

## Reproduction

```sh
mkdir -p build
clang -fobjc-arc -Wall -Wextra -Werror native/cloud.m tests/cloud.m -framework Foundation -o build/test-cloud
build/test-cloud
# Opt-in only. Creates and retains one unique Kairo-Test-UUID folder in iCloud Drive.
build/test-cloud --icloud
```

On macOS 26.7.4 arm64, a three-byte synthetic file published in 17.50 ms.
The OS confirmed upload about seven seconds later. Status changed to
“Nur in iCloud” after eviction. Download, local staging and checksum
verification completed in 529.18 ms. The local control measured 7.86 and
1.54 ms for publication and staging respectively. These are single samples.
The test also rejected a changed publication, a wrong expected digest and
a mismatched existing cache entry, and reused a valid cache with a missing
source. A pass alone does not prove a round trip on other machines. Inspect
the upload and eviction lines. No second hardware device was involved.

## Local archive

KPack accepts a quiescent directory and a fresh destination outside that
directory. Missing source returns “Leer”. Even an existing empty directory
is a distinct snapshot. KSA1 stores sorted relative names, empty directories,
file data and an internal SHA-256 trailer. It omits .DS_Store and filesystem
metadata. It does not interpret emulator-specific data or verify its semantic
validity. SHA-256 detects damage and cannot establish the author's identity.
Only restore trusted histories with a verified external digest.

The macOS adapter rejects symlink entries, special files, traversal, control
characters, ambiguous separators and oversized input. Limits per archive are
512 MiB of payload, 4,096 entries, 32 path components, 255 UTF-8 bytes per
component and 1,023 bytes per relative path. Streams use 64 KiB buffers.
Callers must supply trusted local parent directories and exclude concurrent
writers including emulator processes. An application lock cannot exclude
external writers. KUnpack extracts exclusively into a fresh sibling, verifies
the trailer and swaps with the target atomically via renamex_np(RENAME_SWAP).
The previous directory stays next to the restored one as Kairo-Backup-UUID.
An interrupted operation can leave extra copies. No retention policy removes
them. The Windows port will need its own transaction/recovery strategy.

```sh
clang -fobjc-arc -Wall -Wextra -Werror native/archive.m tests/archive.m -framework Foundation -o build/test-archive
build/test-archive
```

Local test coverage includes deterministic output, old directory preservation,
restoring to a missing target, bad digest, traversal with recomputed digest,
symlinks and sparse over-limit files. Both local tests also passed when built
with -fsanitize=address,undefined on macOS 26.7.4 arm64.

## Blood history policy

The selected directory contains Games/<game-id>/Saves. Each immutable archive is named with UTC date, version ID, up to two predecessor IDs, archive SHA-256, device ID, byte size, SORA version, platform, emulator, host architecture and save kind. The containing folder supplies the game ID. No home paths are shared. Savestates are excluded. The immutable local directory doubles as an outbox. Opening history, backing up, playing and restoring retry reconciliation. Pending entries survive restarts without sharing database files.

The current working directory is packed before play or manual restore unless an interrupted session requires review. Unchanged bytes do not create a new ordinary snapshot. A topological check rejects missing parents and cycles. A single compatible head can be staged before launch. Two heads block automatic launch until the user chooses a version. The next restore records both parents. More heads require manual review. SHA-256 and the archive trailer are checked before activation. Concurrent late arrivals can create another conflict. No last-writer-wins policy is used.

The application-level test `python3 tests/icloud.py` wrote two synthetic snapshots to an isolated real iCloud Drive folder. macOS reported upload in progress and then confirmed upload. A second local root imported both versions and recovered the older bytes. Both roots were on this Mac.

## Homebrew transport smoke test

The live KStage test used the unmodified open-source [Pong 3DS v1.0.2 release](https://github.com/AntonioND/pong-3ds/releases/tag/v1.0.2).
The provider acknowledged upload of 2,402,744 bytes, eviction yielded “Nur in iCloud”, and redownload, cache staging and independent hash comparison took 857.699 ms. The transport accepts arbitrary game bytes. This .3dsx example is outside the profile's launch formats. No personal ROM was sent to iCloud. This test does not start the game.

To reproduce, use a fresh working directory under build and a logged-in iCloud Drive. The test only publishes a known fixture digest. It retains a new Kairo-Test folder.

```sh
mkdir -p build/Kairo-Test-homebrew
gh release download v1.0.2 -R AntonioND/pong-3ds -p pong-3ds.zip -D build/Kairo-Test-homebrew
unzip -p build/Kairo-Test-homebrew/pong-3ds.zip pong-3ds/pong-3ds.3dsx >build/Kairo-Test-homebrew/pong.3dsx
clang -fobjc-arc -I native native/cloud.m tests/homebrew.m -framework Foundation -o build/transport
build/transport
```

## Phase 1 • Game files and storage

Selecting a folder enables ordinary save reconciliation. Copying a game is a separate, explicit action per cartridge. Existing personal games and the stock SORA folders are never migrated in bulk. In the shared folder each game has:

- Games/<sha256>/Game/cartridge.3ds or cartridge.cci, containing the verified immutable bytes.
- Manifests/<sha256>.json, a schema-1 descriptor with sha256, ext, tid and title. Publication follows ROM verification. Discovery reads small descriptors, derives paths from a strict digest and extension whitelist and leaves ROMs unhydrated. Titles remain the first published names. Renaming a local title does not rewrite a remote descriptor.
- Games/<sha256>/Saves with separate archived versions as documented above.

The local library retains its own SQLite database. Discovering the same ID twice leaves existing paths and edits intact. Play verifies the cartridge hash and title ID before launching from the local cache. An available cache or retained offline copy can be used without access to the source. When only a placeholder exists, KFetch requests hydration. KProgress reports phases, the provider's [download percentage](https://developer.apple.com/documentation/foundation/nsmetadataubiquitousitempercentdownloadedkey) if present, and measured hash progress on large files. No interpolation or timers are used as evidence of completion. The provider may temporarily still report download activity after bytes are readable.

The optional limit in MiB applies to admission of new game cache files. Zero disables it. It does not silently purge older entries. An existing pinned copy under Application Support/Pinned can rebuild a purged cache even when a lower limit was subsequently configured. The storage total includes both game caches and retained copies, so logical bytes can exceed physical APFS usage. The separate backup count covers Versions. It excludes working directories, exports and previous directory swaps retained under Sessions. Free-space requests reject pinned games, links, unexpected paths, mismatched data and an unverified or sole original. They only unlink a validated cache copy after checking an independent original. Clearing a pin first verifies the cache. Neither operation evicts a provider file or touches a save. Commands run under the session lock. A trusted local directory hierarchy remains essential.

On a session the launch path prepares game-specific mod and texture state after reconciling versions. The local publication journal records the intended filename before creating an immutable version and only recovers a matching digest. A review marker is set before any directory swap. A failed post-swap merge keeps that marker and blocks automatic play until an explicit restore succeeds. The previous working directory remains intact. Export writes an exclusive, verified KSA1 archive to Exports/<game-id>/<version-id>.sav and reveals it. These are in-game saves only. SORA version and device are displayed per archive, and a live status suffix may change after the list is drawn.

### Regression and evidence

    clang -fobjc-arc -Wall -Wextra -Werror -I native native/{archive,cloud,rom,storage}.m tests/storage.m -framework AppKit -o build/storage
    build/storage
    python3 tests/storage_session.py

The second command suite uses a temporary test executable implementing the SORA argument and start-marker contract. It requires its own test root, opens only a synthetic hashed NCCH header in that root, checks pre-launch restore and writes a sentinel slot. It does not emulate gameplay. Separate tests terminate the worker, simulate an emulator error, replay an interrupted local journal, block a truncated pending archive and deny write permission after an atomic directory swap. Another opt-in regression, python3 tests/storage_disk.py, fills an isolated 24 MiB temporary HFS+ image at the pending archive path. On the development Mac, ENOSPC left both working save and preceding archive unchanged, and retry after detaching the image succeeded.

Live tests require an active iCloud provider and retain separate Kairo-Test UUID folders. Run only on a test account or with permission.

    build/storage --icloud
    python3 tests/storage_session.py --icloud StorageSession.test_cloud_only_launch

The first verified upload, eviction, download, cache limits, pinning and offline recovery of a synthetic 2 MiB file. The second exercised the integrated worker using two isolated local libraries. The OS reported upload acknowledgement followed by “Nur in iCloud” for the game. Discovery, download, verified staging, restoration, separate test-process execution, changed-save publication with upload acknowledgement, replica verification and rollback passed in 12.567 seconds in a repeat with acknowledgement verified specifically for the changed archive. This does not establish hardware-to-hardware synchronization, real SORA gameplay from cloud, or Windows support.

## Real SORA launch from iCloud

A second live check used the unencrypted executable NCCH from the MIT-licensed [3DS-TEST v1.0 homebrew](https://github.com/16BitWonder/3DS-TEST/releases/tag/v1.0). The payload was 1.5 MiB with SHA-256 `42cb9da5a54c108bf05509bb7c76ded7bd92d3f0d9d14b7b15a0b85a35f335e1`. This was a standalone executable section. Kairo does not install CIA files.

1. Import the raw executable as a .3ds file into isolated library A. Choose a new Kairo-Test UUID directory, publish only this game and wait for provider acknowledgment.
2. Evict the test file via NSFileManager. Confirm “Nur in iCloud” and discover the manifest from an empty local library B.
3. Launch through B's play worker with the dedicated SORA build. Verify the engine marker, rendered title screen and staged SHA-256. Quit the specific child normally and check elapsed time.

This passed on one Mac using SORA 0.5.2. SQLite recorded five seconds. The homebrew produced no save. A separate integrated test with a deterministic game process verified save changes, provider acknowledgment of the new archive and restoration in 11.825 s on the final local build. Cross-device behavior remains unverified.

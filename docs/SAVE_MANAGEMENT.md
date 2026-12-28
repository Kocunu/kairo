# In-game save snapshots

## Scope and ownership

Blood resolves the selected installation and device profile, checks whether the runtime is idle, holds the worker lock and requests a snapshot before launch and after a confirmed clean exit. A directory is the unit of recovery. Select only a dedicated save folder. Close the game and any other writers before importing, restoring or synchronizing. A launch through another application can change saves between Kairo sessions. The next preflight reads the current working tree before consulting shared history.

- SORA native uses the title's SDMC data directory. NativeBackups remains a separate safety layer. Isolated SORA sessions retain their own KSA1 version graph. Original and adapter state slots stay local and separate.
- NXNative uses the selected account's committed save tree. The adjacent lock is held during operations. The work directory, runtime backups and caches stay outside. Known top-level EnhancedInputUserSettings and OptionSaveData files with and without a .sav suffix stay local and survive swaps.
- mGBA uses a dedicated in-game save folder. Custom applications require explicit registration of a dedicated folder. Kairo cannot infer the format or identify unrelated private files within a folder you select.

The vault treats a save as opaque data. It does not interpret chapters, convert memory cards, infer cross-platform compatibility from names, or manage emulator snapshots. A tree with no nonzero save bytes, excluding SORA format metadata, has no evidence of progress and produces no new snapshot. A previously nonempty slot becoming blank blocks normal publication. Keep independent backups.

## Storage protocol

The synchronous worker bridge receives UTF-8 fields separated by tabs. The fields are vault, operation, installation digest, runtime, version, profile, device, local directory, optional shared root, operation argument and edition. The ten-field test form defaults edition to the installation digest. No caller buffer is retained. History returns newest-first rows containing immutable ID, date, size, device, runtime version, observed status and parents. All other write operations return an empty result on success or a German diagnostic.

Local Vault/&lt;game&gt;/&lt;runtime&gt;/&lt;version&gt;/&lt;profile&gt; contains immutable History JSON manifests and Objects binary files named by SHA-256. Current and Pending remain local. The corresponding selected folder is Games/&lt;game&gt;/Vault/&lt;runtime&gt;/&lt;version&gt;/&lt;profile&gt;. A manifest records the installation-specific game key, edition, runtime, version, profile, device installation identity, architecture, creation time, predecessors and relative file map. The map stores directories and each file's hash, length and payload flag. Two versions differing in one of two files store three data objects. Modification time alone cannot select a winner.

The scanner rejects symlinks, duplicate case-folded names, hard-linked files, unsafe components and trees outside the archive limits of 512 MiB, 4,096 entries or 32 levels. Changed trees are staged and read again after a short quiet interval. Object and manifest publication is exclusive. A receiver verifies hashes, scope and ancestry before application. An enabled provider can fast-forward a single compatible branch during preflight or explicit sync. Concurrent edits produce separate heads until the user explicitly restores a version. This creates a new generation retaining all observed heads as predecessors. Changes that arrive later can cause another conflict. A missing provider root leaves work local and pending. Provider errors can block launch. Upload confirmation requires the system to report completion for the manifest and all of its objects. An ordinary local folder cannot prove an iCloud upload.

Export creates Exports/&lt;game&gt;/&lt;snapshot-id&gt; with manifest.json and referenced Objects. Import the whole folder under its unchanged name. A changed scope, invalid hash or cross-version import fails. There is no signing or authentication of other cloud writers. Only use trusted folders and devices. A checksum cannot prove game-specific validity.

## Recovery

A restore first archives current progress. It materializes and independently scans a sibling directory, checks for empty slot regressions, preserves known device files, verifies the working tree again and writes a local journal before an atomic directory swap. The old directory survives as Kairo-Backup-&lt;UUID&gt;. A changed outgoing tree triggers a best-effort swap back while retaining both trees. On retry the journal checks whether the intended payload or the previous payload is present. Unexpected data requires manual review. External applications that ignore locks can still race a snapshot. Abrupt power loss, stale cloud views and arbitrary device failures cannot be ruled out. No automatic pruning runs.

## Regression tests

Run from the repository root on macOS with a writable local build directory.

```sh
clang -fobjc-arc -Wall -Wextra -Werror native/{archive,cloud,vault}.m tests/vault.m -framework AppKit -o build/test-vault
build/test-vault
```

The default suite covers stable and changed trees, empty slots, shared content, account lock exclusion, settings preservation, rollback, scoped import, two offline branches, explicit conflict resolution, damaged blobs and manifests, a malformed journal and unsafe paths. The optional command `build/test-vault --icloud` creates a fresh Kairo-Test UUID directory under the signed-in user's iCloud Drive. It publishes only synthetic checkpoints and retains those files. In one local run upload acknowledgements, eviction, hydration, a second edit and rollback passed in 22.704 seconds across two isolated library roots on one Mac. No physical second device or Windows provider was involved.

## External edits

After successful snapshot operations the application remembers the managed runtime, profile and version locally. At startup it compares that scope's current local file map against the active manifest. A discrepancy raises a review hint. This read-only audit never prepares a cloud destination. It can observe an in-progress write. Actual preflight repeats the checks with locking and stability verification. Only the most recently watched profile per installation is audited, and only while it is still selected.

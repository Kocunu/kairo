# Native save discovery and safeguards

## Scope

Kairo distinguishes the installed SORA data directory from Kairo's per-game isolated profile. Discovery and backup read SORA. Only the emulator writes its working tree. Native generations never enter the isolated save graph, the manifest catalog, or cloud publication. There is no automatic conversion or restore across profiles, title IDs, regions, emulator builds, or operating systems.

The adapter follows SORA's `src/core/file_sys/archive_source_sd_savedata.cpp`, `src/core/savestate.cpp` and `src/azahar_fuji_mac/Swift/SoraSaveRecovery.swift`. The current macOS installation uses `~/Library/Application Support/SORA`. The SORA SDMC layout uses two 32-digit strings of zeros. The title ID comes from the cartridge header, split into the upper and lower eight hexadecimal digits in lowercase.

| Data | Relative location | Handling |
|---|---|---|
| In-game files | `sdmc/Nintendo 3DS/<zero>/<zero>/title/<hi>/<lo>/data/00000001/` | Inspect payload and preserve the whole data directory, including format metadata next to the files. |
| States | `states/<TITLE>.<slot>.cst` | Count files with the CST marker, plausible size and matching embedded title. Back up these files and any sibling .cst.png previews. Recognize numbered slots 00–13 including automatic saves, undo and movie-qualified names. |
| Adapter states | `KairoStates/<TITLE>.<slot>.cst` | Same checks. Count separately and prefix backup filenames with `adapter-` to avoid collisions. |
| SORA recovery | `Backups/<TITLE>/<milliseconds>/data` | Count 13-digit recovery folders with nonzero in-game payload. Inspect and validate older copies manually with SORA's recovery UI. |
| Extended data | SORA's distinct extdata ID, if declared by the title | Outside Kairo's ordinary in-game backup. Preserve the emulator directory independently. |

A nonzero byte is evidence of payload. It cannot prove a particular game can load the contents. A format header alone provides no such evidence. Inspection ignores Finder metadata and the format file when classifying payload. A title with all-zero slots is flagged even if its format file contains data. First launch with blank slots is permitted. Per-title history blocks an entirely empty downgrade or a formerly nonzero slot becoming zero-length or zero-filled. SORA addresses saves by title. The guard checks local native manifests across every game digest for that title, including alternate dumps. A malformed manifest blocks verification until reviewed. Kairo never merges histories or imports across regions. Review an intentionally cleared slot manually. A missing individual slot alongside other valid files can represent an intentional deletion. Immutable copies remain.

State detection cannot certify compatibility. SORA requires a supported revision and validates the original ROM path hash, size, file timestamp, title, update version, graphics backend, CPU settings and payload checksum when loading. A staged cartridge at a different path can therefore be byte-identical and still fail. Never bypass SORA's identity gate. A malformed state for the requested title blocks launch until reviewed. Other title IDs remain separate. No state is auto-loaded by Kairo.

## Backup protocol

The worker calls `guard` with operation, emulator root, lowercase SHA-256 game ID and title ID. The inspect operation produces one localized field. Before and after return an empty field on success. A preflight failure stops launch. For each distinct backup Kairo stores

    NativeBackups/<game-id>/<manifest-sha256>/
        manifest.json
        data.sav
        <TITLE>.<slot>.cst
        <TITLE>.<slot>.cst.png
        adapter-<TITLE>.<slot>.cst
        adapter-<TITLE>.<slot>.cst.png

Only existing file types appear. An absent data directory with no states has nothing to copy. KSA1 packages the data directory. Verification extracts the archive into a new private staging directory, compares slot evidence and checks a second deterministic archive digest. State hashes are checked after transfer. A sorted JSON manifest binds title, slot evidence and SHA-256 digests. Exclusive publication and digest verification prevent replacing a generation. Repeated inputs reuse the same verified generation. The directory key authenticates no writer. Keep backups private and trust only your own local storage.

Before publication, `KSaveCompared` extracts the verified previous local head into a private temporary directory and compares working files against that inventory. The same archive extractor protects isolated restores before the atomic directory swap. It rejects a blank or metadata-only archive over a working save and an individually blanked matching file in a mixed tree. A prior working directory survives successful swaps. These checks cover writes made by Kairo. They cannot stop a game or an unrelated running emulator from changing files independently. Keep the emulator closed during manual recovery. A process or disk failure can leave a hidden staging directory. Never delete or overwrite a working save based solely on a timestamp.

## Validation

Run this offline in a checkout on macOS.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Wextra -Werror native/{archive,cloud,saveguard}.m tests/saveguard.m -framework AppKit -o build/test-saveguard
build/test-saveguard
```

The test covers new, metadata-only and all-zero data, individual blank slots alongside nonzero files, previous-head comparisons, alternate dumps of the same title, normal restoration into a fresh root, title and path validation, state previews, movie filenames, automatic slot 13, matching slot numbers in both state folders, deduplication, redirected paths and corrupt copies. The archive and save guard tests also passed with AddressSanitizer and UndefinedBehaviorSanitizer. In an isolated local exercise using copies of three profiles, the active save tree and states were byte-identical before and after the probes. Repeated snapshots produced one verified generation per title. These checks validate preservation, not gameplay.

For historical discovery, inspect the exact SORA title tree, SORA recovery copies, earlier Fuji and Azahar profiles, app containers and existing local Kairo histories separately. Compare the embedded program ID and region before considering any manual migration. Update and DLC title trees are distinct from the ordinary game-save path. Avoid using an empty working directory or a matching filename as proof that another title's files are compatible.

# NXNative and REN

Kairo opens an existing macOS game bundle. It neither builds a game nor imports the builder's source archives. An installed builder alone is insufficient. The local REN fork uses the same launcher protocol and can have several distinct profile namespaces. This integration follows the installed runtime's `docs/frontends.md`, `REN.md`, `dm/mac/launcher.c`, `dm/host/session_events.h`, `dm/host/save_sync.c` and `dm/host/hle_account_users.c`. See also the [upstream front-end protocol](https://github.com/seedds/nxnative/blob/main/docs/frontends.md). Compatibility is verified per build.

## Discovery

Blood invokes a worker for explicit discovery, import and play. The synchronous Objective-C adapter returns UTF-8 TSV using the existing request/read copy boundary. It retains no caller memory. No game runs during discovery. No application or data tree is copied. Local icon previews can be cached in NXIcons, under Kairo's Application Support directory.

Search roots are the two standard Mac Applications folders, local REN's Apps directory, the SW download directory and its immediate subfolders. The scanner can use input/output folder hints from a local title's last_build.json under Application Support/nxnative. Hints are restricted to Downloads and fun under the current home. It never uses the builder as a launcher. Canonical bundle paths collapse duplicate links. No keys, source archives or encrypted content are required for discovery.

Only locally trusted software should be imported. The scanner reads Info.plist, DMTitleID, CFBundleShortVersionString, DMCommit and RENVersion when present. It checks the bundled launcher and dmhost, the DMModuleFiles inventory and the standard RomFS resource location. This is a structural check. macOS remains responsible for launch policy. Support for a game is established only by a real session.

The worker operations are:

- `nx scan` returns rows with installation ID, display title, title ID, version, canonical bundle path, local PNG path, save directory, readiness flag, runtime, size, save summary, independent sync indicator and save scope. The size is the sum of logical regular file lengths in Contents and can differ from physical disk use on APFS.
- `nx resolve <id>` recomputes the identity and returns one matching row. The local key binds the canonical path, Info.plist, launcher and dmhost SHA-256 digests. A moved or changed installation requires fresh inspection. A second real copy remains independent. Kairo checks an existing ID before inserting into SQLite.
- `nx idle <id>` rejects an unavailable profile, active launcher or dmhost for that title, or busy adjacent save lock. The vault also locks during transfers.
- `nx launch <id>` revalidates the installed bundle and starts its own nxnative executable with the single argument --no-launcher. The runtime reads its own settings, controller mappings, env.txt and window preferences. Use the normal app directly to change settings. No shell is involved.

## Lifecycle

The runtime sets its own working directory and launches dmhost. The worker waits for the launcher, which forwards termination signals and waits for dmhost. A private, per-run DM_EVENTS file captures schema 1 events. Only matching start/title and end/PID events produce play time. Duration excludes the launcher's settings and preliminary loading. A missing handshake, crash, lost GPU or inconsistent exit cannot be reported as a successful session. A crash can leave a private events file and an interrupted-session review flag.

## Save boundary

The dedicated save root under Application Support is derived from the compiled launcher's exact support directory template. The standard NXNative or REN namespace alone cannot distinguish custom REN builds. Only an unambiguous supported namespace and a matching title ID are accepted. Different variants can have unrelated saves. Kairo never picks a save by its modification time, matching display title or extension.

Only the committed first account's save directory is supported. A custom save override, additional save_userN directories or a non-default active account prevents automatic management. Launcher options, device-specific settings, lock, work and backup siblings, caches, temporary directories and PSOs are excluded. The summary describes files, not proof of chapter progress. An account-only or option-only directory can exist before a campaign. The game itself owns automatic and manual slots. The tested REN release has no supported emulator savestate interface.

The portable save scope binds namespace, bundle identifier, title ID, game and runtime versions, account and both executable digests. It omits the absolute path. Identical versions shown to the user do not establish binary compatibility. Cross-build and Windows conversion are unsupported. Kairo also exposes whether the runtime already requests independent cloud sync to prevent simultaneous synchronization engines. See [save management](SAVE_MANAGEMENT.md).

## Verification

Compile and run the offline launcher fixture on macOS with:

```sh
mkdir -p build
clang -fobjc-arc -Wall -Wextra -Werror native/nx.m tests/nx.m -framework AppKit -framework ImageIO -o build/test-nx
build/test-nx
```

With KAIRO_TEST_ROOT, discovery is limited to Applications under that fresh absolute test directory. Link only authorized test bundles there. Use independent copies of the correct support namespace and title's committed save tree. The child receives the test home, save and temporary paths. Runtime sync is disabled and the active account is set to the first slot. Saved launcher choices can still be read from macOS preferences. Do not edit them or run two profiles concurrently. Capture windows and logs only in ignored, private storage.

In local validation five distinct REN bundles were identified, including aliases, dedicated profile variants, two titles without bundled icons and a title without existing save payload. Two titles completed a session, verified a deduplicated backup, preserved a synthetic change in a second version, restored both directions and relaunched. File digests confirmed the original profiles were unchanged. This validates tree recovery and host startup. It does not certify every chapter or complete gameplay.

| Private test case | Committed files at discovery | Observed outcome |
| --- | ---: | --- |
| A, customized display profile | 3 | German title screen, runtime settings logged, two clean sessions with reversible restore between them |
| B, default profile | 1 | Rendered opening sequence, selected MetalFX and language settings logged, two clean sessions with reversible restore between them |
| C, customized version profile | 4 | Session start and clean exit. Two device settings files excluded from the snapshot. Initial shader preparation took 31.98 seconds in the runtime log. No gameplay validation |
| D, empty save | 0 | After a delayed first launch was cancelled, a second launch reached the intro and recorded 42 seconds. During shutdown dmhost logged signal 11 in MPSGraph and exited 139. Kairo flagged the session for review and skipped automatic publication. No specific renderer or game defect was established |
| E, account data | 1 | First cold macOS start took about 178 seconds before dmhost. The external test harness timed out, but the game displayed its intro. A second isolated run completed with a confirmed session and local snapshot |

Timing above is local to these builds and data copies. Test names are anonymized to keep the personal game catalog out of the public repository. All five use in-game data only. The runtime can replace or reset data independently. Do not start a second copy, a different runtime variant or a separate synchronization tool against the same active folder.

# Known issues and open validation

## Protect your data

- Keep independent backups. Only the dedicated SORA profile versions regular game saves. Separate cartridge hashes have separate histories even when title IDs match. Stock saves, NAND, keys, extdata and savestates are outside automatic migration and sync.
- The selected cloud folder must be trusted. Its descriptors and archives have integrity checks but no writer authentication. Cached status is the last observation. A missing remote branch can arrive later. Choose a version explicitly for two divergent heads. More branches or incomplete ancestry may require manual recovery.
- Retained archives, prior working directories, interrupted staging, quarantined files, personal artwork, custom profile copies and removed packs can grow. The configurable cache limit governs game copies. It is not a global disk quota. A worker cannot exclude changes by other programs or guarantee durability through arbitrary power loss.
- One active worker serializes library actions. Restarting the UI cannot reattach to every external process. Launchers that return after spawning another process or reuse existing instances can report inaccurate times. Verify profiles before use. They run trusted local programs under your account.
- Only a user-selected game's explicit publish action copies its cartridge. A connected folder enables save reconciliation. Both live libraries in our tests ran on one Mac. No second hardware device or Windows provider was tested.

## Product scope

- Product matching targets 3DS cartridges. Ambiguous results are skipped. There is no interactive candidate resolver, authenticated IGDB or ScreenScraper integration, or guaranteed portrait and full-HD coverage. SteamGridDB requires a user key and remains unverified live. Nintendo catalog pages can change. No reviews or scores are estimated.
- The pack manager handles unpacked folders on the patched SORA build. It supports one texture and one mod tree per game. No pack upload, automatic archive extraction, stock emulator activation or multi-layer precedence is implemented.
- The appearance uses Blood components, SF Symbols and system dialogs. Native overflow menus use the ellipsis button. Right-click routing, tooltips, VoiceOver, drag and drop, deep keyboard navigation and live accessibility changes require further work. Extreme labels may truncate. The storage list is paged. Continuous virtualization applies to the game grid.
- 10,000 present files still take materially longer to inspect than in Phase 0. CPU and memory rise during scrolling. Display tracing shows hitches. Stable 60 or 120 Hz, lifetime leak freedom and the built-in panel remain open.
- Blood remains pre-alpha. Lint reports an unused texture helper, generic database error handling and string copies during artwork lookup. Check, lint and build run sequentially. Windows still needs platform implementations and a linked build. macOS signing is ad hoc. No notarization, project license or binary release is included.

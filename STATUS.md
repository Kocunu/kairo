# Kairo 0.2.0-alpha.1 · Build 2

Phase 1 local release candidate on Apple Silicon. Blood 0.0.25 remains pinned. Baseline 30d0faf. The implementation and verification are split between PRs #21 and #22 against milestone 2. Hosted macOS runner capacity delayed verification. Consult the current Actions status before treating CI as green.

## Verified locally

- Existing three-game library and preferences compared equal to the pre-migration snapshot. Integrity checks returned ok. The presentation table has three matching rows. The user library remains disconnected from cloud migration.
- Three visual concepts and four real review passes. Window-only screenshots, before images, prototypes, logs and emulator captures live under ignored build/p1. No personal media belong in the repository.
- Three product matches, regional artwork variants, SORA with real textures, mGBA, actual cloud-only homebrew boot, isolated changed-save upload and rollback. The two test libraries shared one Mac. See docs/ICLOUD_SYNC.md.
- Release compilation from a fresh source archive, signature verification, Blood check, 5 Blood tests, 6 native suites and 28 Python tests passed. Lint advisories remain. See docs/PERFORMANCE.md for Instruments and memory measurements.

## Next gates

Check hosted CI before closing #20. Keep #6 open for assistive-technology and ProMotion evidence. Resolve file inspection cost and hitches. Validate with two physical devices and link a Windows 11 build. Preserve the stock emulator and user-controlled sync policy.

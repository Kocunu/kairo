# Roadmap

## Unified Library follow-up

1. Validate hosted builds and runtime shutdown on additional installations. Keep separate recovery history for unverified formats.
2. Test authenticated physical device pairs, replay interrupted provider operations and add a persistent transfer queue. Extend explicit selection to compatible packs and mods only after format validation.
3. Build edition grouping, per-account selection and richer runtime configuration. Benchmark actual display presentation, long gaming sessions and memory pressure.
4. Implement a Windows host using the boundaries in docs/WINDOWS.md.

## Phase 0 exit review

M0–M2 have a working macOS baseline. M3 supports a dedicated SORA build with an engine-start event. M4 has tested local save recovery, two simulated devices and real iCloud Drive transport. A real homebrew game was staged from iCloud. A combined cloud-to-emulator launch remains open. M5 includes local release builds, tests, snapshots and performance samples. Frame-rate, accessibility and full fault injection remain open. M6 recommends a gated Blood continuation.

## Phase 1 evaluation

The native design, 3DS catalog, game manifests, protected local copies, SORA pack manager and additional profiles are usable on Apple Silicon. One real homebrew started through iCloud with SORA. A separate deterministic game process tested changing and restoring cloud saves. The version graph remains limited to explicit resolution of two branches. See [measurements](docs/PERFORMANCE.md) and [open validation](docs/KNOWN_ISSUES.md).

## Phase 2 priorities

1. Validate sync on two physical devices under disconnection, partial arrivals and disk pressure. Make journal repair and external backup import inspectable.
2. Batch local file state queries, defer deep folder reads and profile cover memory. Test keyboard, VoiceOver and the built-in ProMotion panel with populated libraries.
3. Run a linked Windows 11 build with provider, process and path adapters before stabilizing the shared format.
4. Add disambiguation, provider-specific authorization and cache retention. Expand managed packs only when the emulator exposes a verifiable contract.

# Roadmap

## Phase 0 exit review

M0–M2 have a working macOS baseline. M3 supports a dedicated SORA build with an engine-start event. M4 has tested local save recovery, two simulated devices and real iCloud Drive transport. A real homebrew game was staged from iCloud. A combined cloud-to-emulator launch remains open. M5 includes local release builds, tests, snapshots and performance samples. Frame-rate, accessibility and full fault injection remain open. M6 recommends a gated Blood continuation.

## Phase 1 evaluation

The native design, 3DS catalog, game manifests, protected local copies, SORA pack manager and additional profiles are usable on Apple Silicon. One real homebrew started through iCloud with SORA. A separate deterministic game process tested changing and restoring cloud saves. The version graph remains limited to explicit resolution of two branches. See [measurements](docs/PERFORMANCE.md) and [open validation](docs/KNOWN_ISSUES.md).

## Phase 2 priorities

1. Validate sync on two physical devices under disconnection, partial arrivals and disk pressure. Make journal repair and external backup import inspectable.
2. Batch local file state queries, defer deep folder reads and profile cover memory. Test keyboard, VoiceOver and the built-in ProMotion panel with populated libraries.
3. Run a linked Windows 11 build with provider, process and path adapters before stabilizing the shared format.
4. Add disambiguation, provider-specific authorization and cache retention. Expand managed packs only when the emulator exposes a verifiable contract.

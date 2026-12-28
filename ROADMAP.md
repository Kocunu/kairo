# Roadmap

## Phase 0 exit review

M0–M2 have a working macOS baseline. M3 supports a dedicated SORA build with an engine-start event. M4 has tested local save recovery, two simulated devices and real iCloud Drive transport. A real homebrew game was staged from iCloud. A combined cloud-to-emulator launch remains open. M5 includes local release builds, tests, snapshots and performance samples. Frame-rate, accessibility and full fault injection remain open. M6 recommends a gated Blood continuation.

## Phase 1 candidates

1. Add durable session recovery, explicit import of existing saves and safe review of damaged or incomplete replicas. Exercise real iCloud devices with out-of-order arrivals, disconnection and disk pressure.
2. Validate Blood on Windows 11 x64 and prototype file-provider, locking, process and path adapters before stabilizing the format.
3. Add a portable manifest catalog, explicit game download queue, bounded cover virtualization and measured scrolling. Expand keyboard and assistive technology coverage.
4. Extend profiles beyond the SORA protocol. Evaluate metadata providers without embedding credentials. Keep mods, texture packs, controllers and cross-architecture state transfer behind compatibility tests.

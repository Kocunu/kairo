# SORA graphics verification for 0.2.1

## Scope and reproducibility

These are local Apple Silicon tests. The distributed SORA app lacked the launcher entry point, and the test host lacked Accessibility event-posting permission. The reference is an instrumented rebuild of the stock SwiftUI app using the stock build's linked core, renderer and bridge. It opens a supplied cartridge via the existing game session store. It runs in its own preferences domain. The installed stock executable and the local stock bundle matched by SHA-256. No installed app was replaced.

The paired captures use the Kairo worker with an instrumented native adapter and the reference app. Both received the same timed key-down and key-up calls through the SORA bridge with the existing key bindings. This exercises the mapping and emulation layer. Physical keyboard delivery and an unmodified direct-launch comparison remain manual checks. Separate worker launches used the release-candidate adapter without key instrumentation.

1. Copy the native profile to a fresh test home per run. Verify the copied virtual SD card and states against the source with SHA-256 before launch. Export device and per-game preferences to a private fixture, mute audio and set an identical test window. Never commit the fixtures.
2. Run the HD pair with the title's copied replacement directory and custom textures enabled. For the control pair omit that directory and disable custom textures in the test profile. Keep the same ROM, game update and save. Begin these comparisons with an empty shader directory.
3. On a 2× display, capture the individual 890 × 980 point SORA window. Confirm the game identity, menu selection, screen order, settings log and replacement status before comparing. Keep all screenshots, ROM paths, logs and backups outside version control.
4. To reproduce the separate cache timing test, start with a fresh copy of the populated stock shader directory each time. Compare normal launch with the single-session fresh shader action. Check the original cache hashes again.

## Observations

Both games logged Metal, layout 0, no screen swap, Bicubic filtering and asynchronous texture loading. Per-game resolution was 4× for Fire Emblem Awakening and 8× for Devil Survivor Overclocked. The game-specific log matters because the global default can differ.

In Fire Emblem Awakening both paths accepted the existing Start and A bindings and opened a copied in-game save. The same unit-selection screen was reachable in all four cases. For the 1780 × 1960 captures, comparing rows [130,1958) from the top in premultiplied sRGB gave a mean absolute RGB channel difference of 0.95/255 with HD and 1.40/255 without HD across launch paths. Changing HD mode within Kairo gave 13.14/255. These are asynchronous frames with animated details. This scene shows a substantial pack effect and a much smaller launch-path difference.

SORA logged duplicate material assignments in both packs. Within the tested copies the 46 ignored pairs for Fire Emblem had different decoded pixels. The two pairs for Devil Survivor were identical after rendering in premultiplied sRGB. SORA ignores one assignment for each collision. A visual defect in a particular scene cannot be attributed to a collision without mapping that scene to the affected material. No texture was deleted or renamed.

The HD unit list uses round check marks, a different portrait crop and different text spacing. The lower-screen Weapon Levels caption is visible in both launch paths. We could not confirm a launcher-specific overlap.

Devil Survivor reached the same title-screen difficulty explanation in all four tests. The HD toggle visibly changed the logo edges and character artwork. Using the same measurement region, mean differences across launch paths were 0.59/255 with HD and 0.32/255 without HD. Across the Kairo HD toggle the difference was 5.61/255. This test did not demonstrate loading a previous Devil Survivor campaign. Recognizing save files is not proof of game progress.

## Fire Emblem startup

Times below are seconds from the start of the emulator log to the first guest service RegisterClient message. They are individual observations, not frame timings or full user-visible launch latency.

| Path | HD | Shader directory | Seconds |
| --- | --- | --- | ---: |
| Stock reference | On | 1,557 cached entries | 19.846 |
| Worker | On | 1,557 cached entries | 20.618 |
| Stock reference | Off | 1,557 cached entries | 1.719 |
| Worker | Off | 1,557 cached entries | 2.178 |
| Worker, fresh session | On | Redirected | 0.932 |
| Worker, normal launch repeated | On | 1,557 cached entries | 20.075 |

The populated cache and HD together reproduced a long initial black window on both paths. A fresh session created separate Metal archives and left all files in the cloned original shader directory SHA-256 identical. These tests support offering a one-launch diagnostic without deleting user caches. They do not establish corruption, a specific driver bug or a universal speedup.

No new launch-path-specific aspect ratio or missing-layer defect was evident in these menus. Single screenshots cannot rule out intermittent flicker or transient shader and transparency problems. Further checks require replaying the reported gameplay scenes on both installations.

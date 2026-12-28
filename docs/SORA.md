# SORA sessions in the unified library

## Launcher protocol

The installed Apple Silicon SORA 0.5.2 build 16 matches the original release
executable. The current development source for that build is Kocunu/sora.
The separate older checkout was a previous release. The new implementation
lives in [SORA PR 7](https://github.com/Kocunu/sora/pull/7). Its code commit
is 3b66b7c. The PR head 882efe4 adds documentation and a test path correction.
No installed application or existing adapter was replaced.

Read the integer SORALaunchProtocol from Info.plist before running a trusted
SORA executable. Version 1 accepts the following argument vectors.

| Command | Behavior |
| --- | --- |
| No arguments | Normal library and settings window |
| `--sora-info` | Read-only JSON, version, capabilities, formats, data directories and selected global configuration overrides |
| `--sora-rom ABSOLUTE_FILE` | Single game using the normal profile and preferences |
| Append `--sora-root ABSOLUTE_DIRECTORY` | Separate data root marked by a regular .sora-profile file, same device preferences |
| Append `--fresh-shaders` last | Temporary shader directory for this session |

The launcher must verify game identity, coordinate writers, make a verified
backup and close the original app before spawn. The new SORA takes an
exclusive .sora-session.lock in the selected data root even for normal
library launches. A previous release can ignore this lock. The launcher
needs to release its own lock before spawn and reacquire it after exit.
Read stdout continuously. The SORA_STARTED line is a core acknowledgment,
earlier than the first visible frame. Treat an absent token or abnormal exit
as requiring review. Request graceful termination through NSRunningApplication
and wait for process exit before inspecting saves.

## Compatibility and rollback

The previous bridge and the normal build differ in startup, profile routing,
settings domains, shader redirection, slot directories, library initialization,
application identity and packaging. See [the original comparison](SORA_COMPARISON.md).
The new code uses the normal SORA preferences directly. The renderer, shader
sources, keyboard and controller logic, file formats, serializer and state
compatibility checks are unchanged. The alternate data directory redirects the
core, load directories, captures, state paths, enhanced cache and recovery
views. It keeps slot annotations separate. This option shares device settings
and history. It cannot provide full process isolation.

An older installation has no launcher marker. Retain the previous adapters
until a compatible build has been reviewed and selected. Native adapter slots
under KairoStates stay separate. New upstream sessions use the selected SORA
root's states folder, so protect the entire original folder before changing
builds. An incompatible slot may be rejected or replaced by an autosave.
Do not declare state compatibility from version strings. The ordinary
in-game save remains the safer handoff between revisions. Switching to
another binary does not restore any working files. Do not copy states or
preferences to another machine automatically.

## Local validation

A Release build passed signature and bundle checks. The upstream offline
preflight covered the information query, invalid arguments, missing files,
missing profile marker, an aliased root, an unavailable session lock and a
normal library launch while locked. A differently identified QA copy opened
the normal library and rejected a second launch. Another QA copy ran actual
single-game sessions with isolated copies of the installed data and settings,
both default and explicit data roots. Both produced acknowledgments and
exited cleanly. The original executable still matched the stock build by
byte comparison. These tests do not authorize replacing an installed app.
The shipped older adapter and installed app are still available for rollback.

## Metal investigation

The earlier [adapter comparison](GRAPHICS.md) reproduced a black startup window
on both paths. The current experiment used a test-only instrumented build of
the new upstream code with separate preferences, a verified copy of the SD card,
the same game update, 4x internal resolution, Metal and HD textures.
The tested title had 122 title-specific cache files totaling 106,285,032
bytes in this sample. Its cache loader checks format and shader cache versions,
entry structure and a previous-load guard. The trace read 679 shader records
and 878 pipeline records. No rejected cache entry was established.

Times below are seconds after initiating spawn, measured with the monotonic
clock. The window was polled via CoreGraphics. SwapBuffers is the first
renderer swap, not guest CPU instruction timing. Metal presented callbacks
record delivery time. Window screenshots were sampled about four times per
second. Guest text, title and interactive preparation times are sampled
observations. Timed input through SORA's existing mapped key handlers skipped
the intro and loaded a copied in-game save. These are separate runs and
the system compiler cache was not reset.

| Milestone | Populated, first run | Fresh shader folder |
| --- | ---: | ---: |
| Spawn returned | 0.002 | 0.002 |
| Window visible | 0.696 | 0.696 |
| Core acknowledgment observed | 4.601 | 1.456 |
| First renderer swap | 23.478 | 1.610 |
| First Metal presentation callback | 23.614 | 1.647 |
| First observed guest text | 24.787 | 2.800 |
| Title | 29.791 | 8.046 |
| Interactive preparations | 38.236 | 19.418 |

The slow run spent 5 ms parsing entries and 128 ms opening the archive.
The worker barrier after shader submissions accounted for 16.971 s,
followed by 219 ms of pipeline work. Another sampled launch showed the
emulation thread waiting inside Metal::PipelineCache::LoadCache. Earlier
initialization also varied. A repeat with identical copied cache contents
and HD active reached the first present callback at 1.994 s. On that run
the shader phase took about 12 ms. A warm HD-off control reached the first
presentation callback at 2.282 s. The evidence supports a blocking shader
prewarm cost under some conditions. Neither disk corruption nor a specific
driver defect or texture pack was established as its cause.

| Unit menu sample | Intervals | Median ms | P95 ms | P99 ms |
| --- | ---: | ---: | ---: | ---: |
| Populated, first run | 368 | 16.667 | 16.712 | 24.977 |
| Fresh folder | 474 | 16.668 | 16.747 | 24.982 |
| Populated, repeated | 391 | 16.666 | 16.726 | 25.023 |

These are Metal callback intervals starting 19.6 s after the first renderer
swap. They do not measure display scanout. A 342 ms gap occurred outside that
sample during the fresh launch. Omitting all prewarm can trade startup delay
for runtime stalls. The new upstream option keeps cache redirection explicit
and temporary. The game remained playable with both modes. The short sampled
frame sequences showed the expected fades and pack differences. They cannot
exclude single-frame flicker. A reliable fix needs a repeatable scene and a
trace of which pipeline or texture was presented incorrectly. Private
screenshots, diagnostic instrumentation and game files stay outside Git.

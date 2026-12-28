# Performance

## Phase 1 comparison on M3 Max

All measurements here use Blood 0.0.25, a logged-in GUI and isolated temporary roots. The reference column comes from a fresh run of the archived Phase 0 release. Measurements vary with simultaneous development work and OS caches. A window is counted when WindowServer first reports it visible. The final image can take longer. CPU and RSS refer to the UI process after 2 seconds settling and 5 seconds sampling. Worker memory, separate Metal allocations and peak RSS are outside this probe.

| Test | 0.1.0-alpha.1 | 0.2.0-alpha.1 |
|---|---:|---:|
| Warm launch empty, median ms | 194.29 | 157.96 |
| RSS empty, MiB | 103.44 | 102.11 |
| Idle CPU empty, % of one core | 0.42 | 0.26 |
| Warm launch 3 titles, median ms | 163.71 | 181.53 |
| RSS 3 titles, MiB | 107.94 | 150.80 |
| Idle CPU 3 titles, % of one core | 0.14 | 0.45 |
| Worker load 100 / 1,000 / 10,000, median ms | 15.37 / 61.66 / 525.22 | 14.12 / 27.10 / 177.58 |
| Worker load with empty files present, median ms | 15.09 / 64.63 / 534.12 | 29.38 / 178.95 / 1,631.92 |
| In-memory search same counts, mean ms | 0.006 / 0.054 / 0.397 | 0.007 / 0.058 / 0.481 |
| Scan / local save round trip / thumbnails, median ms | 4.756 / 8.029 / 12.254 | 4.850 / 7.625 / 15.205 |

The three-title measurements use SQLite snapshots with paths to game files replaced and preferences cleared. The reference app opens at its default size and used the original icons. The new app requests 1280×800 and includes cached HD catalog art. No personal save data is copied. The worker comparison uses the same missing-file fixture on both builds. In Phase 1 an absent source, cache and catalog with no cloud configured bypasses extra artwork, storage and pack checks.

The additional local fixture puts zero-byte synthetic files at the same paths. That triggers storage inspection without actual ROMs, remote providers, pack contents or save history. The 10k run took 3,598.41 ms before skipping absent catalog and pack lookups. The remaining regression merits batching storage checks and loading details on selection before scaling beyond small libraries.

### Scroll probe

| Titles | Median / P95 / P99 / max, ms | Over 60 / 120 Hz budget, of 239 | Estimated missed slots 60 / 120 | Peak RSS MiB | CPU % |
|---:|---|---:|---:|---:|---:|
| 100 | 4.170 / 8.069 / 8.956 / 18.031 | 1 / 6 | 0 / 1 | 252.39 | 60.23 |
| 1,000 | 4.209 / 8.346 / 8.489 / 8.947 | 0 / 12 | 0 / 0 | 262.03 | 64.39 |
| 10,000 | 4.223 / 8.369 / 8.567 / 9.113 | 0 / 12 | 0 / 0 | 284.58 | 68.39 |

Each row is one run at 1280×800. Peak resident memory and approximate CPU across the whole run are obtained via wait4 for the launched application. Apple Silicon shares memory with the GPU. These figures cannot isolate texture allocations. 240 non-idle submissions are timed after requesting 24-point wheel input per loop. This benchmark uses a 1 ms polling timeout. Submission can run faster than panel refresh. The spread between runs and occasional stalls preclude claiming sustained 60/120 Hz.

Run a release build in a logged-in desktop session with the test window unobstructed. Each synthetic title references one of up to 128 distinct 600×900 PNG test patterns. The app records successive submission times during automatic scrolling. Frame intervals use nearest-rank percentiles. FPS is the reciprocal of the mean interval. Estimated skipped slots count rounded target refresh periods beyond the first in each interval. Use Instruments for presentation timing.

### Display-side check

A separate Xcode Animation Hitches run on 1,000 fixtures reported 243 distinct Kairo frame IDs from 1 through 243 in the displayed-surfaces table. No internal sequence numbers were missing. Over the last 240 displayed frames the median interval was 4.166 ms, P95 and P99 were both 8.332 ms and the maximum was 8.333 ms. Instruments marked twelve hitches totaling 83.32 ms across the run, including six in the last 240 frames. The hitch metric and the number of intervals exceeding a given budget are distinct. This trace exhibited a roughly 4.17 ms cadence. It cannot establish built-in ProMotion performance or count submissions discarded before a frame ID was assigned.

The optional trace mode requires Xcode and access to Instruments. It uses the current XML schemas, filters by launched PID and discards all temporary trace data on return. Do not publish raw traces, which can include unrelated system details.

```sh
scripts/build.sh --release
python3 tests/bench.py
python3 tests/bench.py --only local
clang -Wall -Wextra -Werror -fobjc-arc -framework AppKit tests/startup.m -o build/startup
build/startup "$PWD/build/Kairo.app/Contents/MacOS/Kairo"
python3 tests/frames.py --idle --library "$HOME/Library/Application Support/Kairo"
for games in 100 1000 10000; do python3 tests/frames.py --games "$games"; done
python3 tests/frames.py --games 1000 --trace
```

## Phase 0 development baseline

Measured on Apple Silicon M3 Max, macOS 26.7.4, Blood 0.0.25 during
development. App and worker samples used a development binary before save
history integration. Synthetic data stays in temporary Kairo test roots.
These are observations under concurrent development load, not release gates.

| Measurement | Result | Scope |
|---|---:|---|
| Warm launch | 187.66 ms | Median of five starts after one warm-up, 178.34–199.80 ms |
| App RSS | 107.17 MiB | Main process, empty library after 7 s |
| Idle CPU | 0.36% | Main process, 5 s after 2 s settling, 100% = one core |
| Recursive scan | 5.440 ms | 1,000 empty .3ds files, enumeration only |
| Local save round trip | 19.929 ms | 1 MiB synthetic save, pack, hash, publish, stage, restore to fresh directory |
| Thumbnail batch | 15.045 ms | 20 distinct 512×512 solid PNG paths decoded and drawn into 384×384 CPU buffers |

The startup probe polls WindowServer every 5 ms for an on-screen normal
window larger than 300×300 belonging to the newly launched process. This
measures time to visible window, excluding any later library or GPU work.
RSS and CPU come from proc_pid_rusage with Mach timebase conversion.
It terminates only its own test processes. The native microbenchmarks use
Clang -O3, one warm-up and the median of five trials. Disk caches are warm.
For a real provider transfer see [iCloud results](ICLOUD_SYNC.md).

| Synthetic games | Worker load median | Range | In-memory search mean |
|---:|---:|---:|---:|
| 100 | 22.09 ms | 21.48–22.58 | 0.002 ms |
| 1,000 | 113.83 ms | 113.18–115.06 | 0.018 ms |
| 10,000 | 1,031.34 ms | 1,011.85–1,035.52 | 0.190 ms |

Worker time includes process creation, SQLite, per-row cache availability
checks and complete output read through a pipe. Each trial verifies the
number of returned rows. Five measured trials follow one warm-up. Records
point to missing synthetic files with no artwork. Per-row filesystem probes
and preference queries warrant profiling at 10k. The search harness builds
a temporary release copy of the UI module with a dedicated entry point.
It times 50 calls to the actual select_rows function after one warm-up with
a mixed-case substring matching 11, 111 or 1,111 records, excluding UI
drawing and events.

### Reproduce

From the repository root with a logged-in GUI session for the startup test,
run the following. Substitute `scripts/build.sh --release` for the release
configuration. Use `--only library`, `--only search` or `--only native`
to isolate a benchmark in bench.py.

```sh
scripts/build.sh
python3 tests/bench.py
clang -Wall -Wextra -Werror -fobjc-arc -framework AppKit tests/startup.m -o build/startup
build/startup "$PWD/build/Kairo.app/Contents/MacOS/Kairo"
```

The thumbnail test excludes Metal presentation. The 60 FPS scrolling and
120 Hz ProMotion goals remain unverified. A hardware frame trace with real
covers, a large populated library and an active display is still required.

### Release measurements on the same host

After replacing per-game preference queries with one joined query, a release build on the same machine yielded the following observations. Development and release optimization differ, so the change cannot be attributed solely to the query.

| Games | Load median (range), ms | Search mean, ms |
|---:|---:|---:|
| 100 | 16.85 (15.25–18.66) | 0.002 |
| 1,000 | 63.99 (63.09–64.78) | 0.027 |
| 10,000 | 529.22 (520.21–550.09) | 0.255 |

The first visible window took 196.37 ms. The next five took 182.13, 193.13, 177.96, 184.05 and 176.00 ms, a median of 182.13 ms. RSS measured 103.64 MiB with 0.44% idle CPU. The scan median was 5.241 ms. A local save round trip took 10.209 ms and the CPU thumbnail batch took 13.702 ms. These are isolated samples of the alpha, not end-to-end rendering measurements.

## Unified Library • initial 0.3.0 build 4 comparison

Paired release binaries on the same M3 Max, with temporary synthetic data only. The GUI ran at 1280×800. The idle fixture contained 100 titles with generated covers. The first launch was excluded and the following five were timed until a visible window. The UI process then settled for two seconds before a five-second CPU sample. CPU is expressed relative to one core. Other development work ran on the machine. These single observations, especially idle CPU, can vary. The earlier three-title personal-library figures use a different fixture.

| Metric | 0.2.1 build 3 | Initial 0.3.0 build 4 |
|---|---:|---:|
| Warm launch median, ms | 170.37 | 167.70 |
| UI idle RSS, MiB | 180.47 | 180.67 |
| UI idle CPU | 1.74% | 0.26% |
| Missing sources, 100 / 1,000 / 10,000, ms | 12.35 / 28.30 / 178.69 | 15.59 / 36.48 / 236.76 |
| Present sources, 100 / 1,000 / 10,000, ms | 29.89 / 183.38 / 1,702.49 | 35.54 / 195.50 / 1,828.34 |

Worker rows show the median of five loads after warmup. The fixture creates zero-byte files for the present case. That includes filesystem probes and status inspection while avoiding game contents. A separate one-second macOS sample of the initial 0.3.0 worker loading 10,000 present files found KStorage in 623 of 807 main-thread samples. Of the 807 samples, 209 involved KStatus and 194 involved KSafePath. The extra work points to deferring per-game inspection until requested, while keeping all launch and write checks. The snapshot does not isolate a cause for the difference between builds.

| Build | Titles | Submission median / P95 / P99, ms | Above 60 / 120 Hz budget, of 239 | Peak UI RSS, MiB | CPU |
|---|---:|---:|---:|---:|---:|
| 0.2.1 | 100 | 4.246 / 8.430 / 9.455 | 0 / 19 | 264.03 | 57.82% |
| 0.3.0 | 100 | 4.184 / 8.380 / 9.195 | 0 / 16 | 251.44 | 57.23% |
| 0.2.1 | 1,000 | 4.221 / 8.322 / 8.466 | 0 / 9 | 255.83 | 61.29% |
| 0.3.0 | 1,000 | 4.250 / 8.375 / 8.529 | 0 / 18 | 253.80 | 62.68% |
| 0.2.1 | 10,000 | 4.209 / 8.369 / 8.572 | 0 / 16 | 283.83 | 69.15% |
| 0.3.0 | 10,000 | 4.362 / 8.509 / 9.436 | 0 / 14 | 279.48 | 66.36% |

Each scroll row covers one 240-submission run with synthetic wheel events. The intervals measure UI submissions. Actual display drops, compositor pacing, GPU allocation and long-session growth remain unmeasured by this probe.

Repeat from the project root for each binary with APP set to its executable.

```sh
python3 tests/frames.py --app "$APP" --games 100 --idle
for count in 100 1000 10000; do
    python3 tests/frames.py --app "$APP" --games "$count"
done
python3 tests/bench.py --app "$APP" --only library
python3 tests/bench.py --app "$APP" --only local
```

### Follow-up on deferred storage inspection

A second 0.3.0 build added a compact source hint for unselected 3DS entries in libraries above 80 games, when the cartridge cloud folder and pinned folder are absent. Explicit storage requests still perform full inspection. The same worker fixtures on this build yielded the following five-run medians and ranges in milliseconds.

| Entries | Files present | Sources missing |
|---:|---:|---:|
| 100 | 17.51 (16.95–20.25) | 16.83 (16.67–17.32) |
| 1,000 | 55.62 (55.38–57.27) | 57.78 (55.22–58.04) |
| 10,000 | 445.66 (440.78–450.19) | 445.35 (441.05–446.16) |

At 10,000 present files the worker took 75.6% less time than the first 0.3.0 build. Missing sources took 88.1% longer. The compact path also queried hints for absent files. This comparison does not isolate a cause for the regression. These measurements cover the default load only. The previous scroll and idle rows predate the change.

### Build 4 after removing repeated root lookups

A compact source hint needs only the supplied path. Skipping repeated application-directory resolution for this operation keeps the same lstat and provider checks. The final default worker measurement includes the local watch join, with no registered save trees in these synthetic fixtures. A registered tree adds audit work. None of the following times includes game startup or cover decoding.

| Entries | Empty files present, median ms | Files missing, median ms | Search mean ms |
| ---: | ---: | ---: | ---: |
| 100 | 16.82 | 13.66 | 0.014 |
| 1,000 | 36.44 | 31.88 | 0.121 |
| 10,000 | 228.41 | 222.04 | 0.630 |

The five-run ranges at 10,000 were 225.69–232.64 ms present and 216.84–228.22 ms missing. Run tests/bench.py with --only local, --only library and --only search separately.

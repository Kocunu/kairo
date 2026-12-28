# Performance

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

## Reproduce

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

## Release measurements on the same host

After replacing per-game preference queries with one joined query, a release build on the same machine yielded the following observations. Development and release optimization differ, so the change cannot be attributed solely to the query.

| Games | Load median (range), ms | Search mean, ms |
|---:|---:|---:|
| 100 | 16.85 (15.25–18.66) | 0.002 |
| 1,000 | 63.99 (63.09–64.78) | 0.027 |
| 10,000 | 529.22 (520.21–550.09) | 0.255 |

The first visible window took 196.37 ms. The next five took 182.13, 193.13, 177.96, 184.05 and 176.00 ms, a median of 182.13 ms. RSS measured 103.64 MiB with 0.44% idle CPU. The scan median was 5.241 ms. A local save round trip took 10.209 ms and the CPU thumbnail batch took 13.702 ms. These are isolated samples of the alpha, not end-to-end rendering measurements.

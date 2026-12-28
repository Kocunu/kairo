# Windows 11 x86-64 feasibility

## Unified Library 0.3.0

This is a source review. The earlier object-generation results below apply to earlier revisions. A Windows executable, a physical device transfer and a successful load in a Windows game remain unverified.

### Runtime boundaries

Keep the SQLite library, session tracking, absolute installation paths and launch configuration on each machine. Preserve the Blood request and response contract in `src/runtime.blood` when replacing the native adapter. Windows needs its own discovery, process ownership checks, file coordination and cloud availability reporting. Closing a launcher window is insufficient evidence that the game has stopped writing.

`native/nx.m` inspects macOS bundles and monitors the launcher and game host. Its supported first-account save identity includes the domain, bundle identifier, title ID, game and runtime versions and both executable digests. A different build can therefore produce a different identity. Never translate this identity into a Windows game by matching the display title. Register Windows installations separately. Keep macOS applications, shader caches and input preferences local.

### Save interchange gates

1. Verify the SHA-256 digest of the original UTF-8 JSON bytes before parsing the schema 1 record from `native/vault.m`. Re-encoding JSON can change its digest. Verify every referenced object and parent before selecting a head. Checksums detect corruption but provide no publisher authentication.
2. Preserve scope, installation digest, architecture, device, creation time in Unix seconds, parents and relative file manifest. Require documented compatibility and a successful isolated load on the destination before allowing cross-runtime or cross-architecture imports. An architecture field alone proves nothing about compatibility. Keep unknown formats and machine states separate.
3. Before materializing a tree on Windows, reject rooted paths, traversal, reserved device names, alternate streams, trailing dots or spaces, reparse points and names that collide on the destination volume. Reject the entire snapshot if any path is unsafe or unrepresentable.
4. Hydrate files through the Windows provider and verify a local staging tree outside the sync root. Preserve the outgoing tree. Test interrupted swaps, full disks, conflicting heads and offline edits with isolated data on real Windows storage. Report upload confirmation only when the provider supplies it.

## Toolchain decision, 2026-12-28

The official [latest release](https://github.com/anomalyco/blood/releases/latest) and GitHub release API both returned [v0.0.25](https://github.com/anomalyco/blood/releases/tag/v0.0.25) during this review. A Windows x86-64 compiler archive is among its assets. No newer released version was available to evaluate. The development branch has advanced, so stay on the tested pin. Future upgrades need a separate checkout and database compatibility, artwork, UI input, storage and benchmark gates before integration.

Upstream's [Windows bootstrap notes](https://github.com/anomalyco/blood/blob/v0.0.25/docs/windows-bootstrap.md) classify x86-64 Windows as experimental. They distinguish compiler bootstrap coverage from desktop UI coverage since the store rewrite. Use Clang 16+, lld-link, the Visual Studio C++ desktop workload, a Windows SDK and PowerShell 7. The default generated manifest on this Mac requests x86-64-v3. Check older CPUs explicitly with BLOOD_CPU=x86-64.

## What was measured

From an isolated archive of commit `30d0faf`, Blood generated 249 LLVM IR shards for x86_64-pc-windows-msvc. Apple Clang 21.0.0 translated all 249 to COFF objects with the AMD64 machine field. The generated native manifest included Blood's Win32 shell, Direct3D 12, DirectWrite, UI Automation and Wayland stubs. The desktop path uses [Blood UI's Windows target](https://github.com/anomalyco/blood/blob/v0.0.25/pkg/ui/package.blood). All four Kairo-specific FFI calls remained external, with only Darwin implementations in this project. The Windows SDK, linker and a Windows runtime were unavailable here. No linked Kairo.exe, Windows rendering or physical cross-device test is claimed.

An independent repeat with the Phase 1 working tree at the first UI review generated 250 IR shards. All 250 translated to AMD64 COFF objects. This test covers generated Blood code only. Windows platform dependencies still prevent linking.

Reproduce from a macOS checkout after scripts/bootstrap.sh with an independent temporary workspace. Keep generated IR and objects local.

```sh
export PATH="$PWD/.tools/blood/bin:$PATH"
probe="$(mktemp -d)"
git archive 30d0faf package.blood package.lock src native | tar -xf - -C "$probe"
cd "$probe"
blood pkg fetch
blood build kairo.main --emit-ir --target x86_64-pc-windows-msvc -o ir-win
mkdir obj
for src in ir-win/*.ll; do
  clang -target x86_64-pc-windows-msvc -c "$src" -o "obj/$(basename "$src" .ll).obj" || exit 1
done
file obj/*entry.obj
```

## Boundaries for a Windows host

Retain Blood's navigation, library, matching policy, version graph and SQLite schema. Define a platform service with the existing byte-slice request/read ABI, image output and theme query. Move path selection, path joining and validation into that service before shipping a Windows package. The current schema contains device-local paths. Import manifests on the target device and reselect emulator executables. Never transfer an open SQLite file.

| Area | Windows work and acceptance |
|---|---|
| Graphics | Build Direct3D 12 with the Windows SDK. Check typography, cursor focus, keyboard navigation, narrator and DPI transitions across two monitors. Replace SF Symbols with system-appropriate glyphs and image decoding with WIC. |
| Shell | Replace AppKit panels and Finder reveal with Windows shell equivalents. Use local app storage from Known Folders. Round-trip Unicode, whitespace, reserved names, long paths, UNC and case collisions. |
| Launch | Supply an explicit executable and appropriate argument quoting to [CreateProcessW](https://learn.microsoft.com/en-us/windows/win32/api/processthreadsapi/nf-processthreadsapi-createprocessw). Check [job objects](https://learn.microsoft.com/en-us/windows/win32/procthread/job-objects) for child ownership. Verify foreground activation and termination against the actual emulator. SORA's macOS bundle is unavailable on Windows. |
| Metadata | Use [WinHTTP](https://learn.microsoft.com/en-us/windows/win32/winhttp/about-winhttp) and Windows [credential storage](https://learn.microsoft.com/en-us/windows/win32/api/wincred/nf-wincred-credwritew). Re-enter secrets per device. |
| Save safety | Replace flock, exclusive rename, directory swap and APFS clone operations. Implement recoverable staging and journaled activation on a single volume. Block junction or symlink redirection. Preserve the old working directory across interruptions and never apply an architecture-bound state automatically. |
| CI | First compile a small real window and local SQLite test on a Windows runner. Then test the complete worker, recovery, command quoting, artwork and UI interaction on Windows 11 with hardware graphics. Keep the existing macOS job. |

## iCloud for Windows

Apple documents [downloaded, cloud-only and pinned states](https://support.apple.com/guide/icloud-windows/view-download-and-sharing-status-icw9b88b74a9/icloud) in File Explorer. These states can change independently of the Kairo cache. A folder choice belongs to the device. Rely on iCloud for Windows for Apple account management.

For supported sync roots, test [placeholder attributes](https://learn.microsoft.com/en-us/windows/win32/api/cfapi/nf-cfapi-cfgetplaceholderstatefromattributetag) and [hydration](https://learn.microsoft.com/en-us/windows/win32/api/cfapi/nf-cfapi-cfhydrateplaceholder) with the actual installed provider. [Pinning](https://learn.microsoft.com/en-us/windows/win32/api/cfapi/nf-cfapi-cfsetpinstate) represents user intent. It cannot confirm upload. If the provider cannot establish completion, show pending or unknown status and verify content only after staging into a separate local cache. Never remove originals during eviction.

Before enabling cross-device automation, test fresh download, offline edits on both machines, reconnection with reordered arrivals, interrupted copies, retained versions and explicit conflict resolution. Require both the source and destination devices to report the expected content digest. Use synthetic data in an explicitly selected test folder. This remains a Phase 2 validation gate.

# Emulator integration

## What SORA actually supports

The Apple Silicon SORA 0.5.2 (16) app targets Nintendo 3DS on macOS 26.
The inspected source was Kocunu/sora, commit
`b2fd66e3ddc244f4d52cb3b2ef6aafc2fd6f4cf1`. Its native target
`azahar_fuji_native` uses SwiftUI, AppKit, Objective-C++, the C++ Azahar
core and Metal. The build uses CMake and Ninja. This app's capabilities
differ from the other targets in that source tree.

* `src/azahar_fuji_mac/FujiLibraryScanner.mm` recognizes 3ds, 3dsx,
  app, axf, bcci, bcia, bcxi, cci, cia, cxi, elf, z3dsx, zcci, zcia
  and zcxi. Scanner visibility alone does not establish bootability.
  CIA packages include updates and DLC and can require installation.
* The stock bundle `com.kocunu.sora` declares document types. Its
  `Swift/AzaharFujiApp.swift` has no corresponding URL-to-game handler
  or ROM argument parsing. `Swift/GameSessionStore.swift` starts the
  engine on a Metal view, then can return to the library without exiting.
  Counting that process lifetime as gameplay would count idle time.
  To reproduce the missing integration without touching game files,
  inspect the stock target for `CommandLine.arguments`, `onOpenURL`
  and application file-open delegates and compare with its Info.plist.
* Stock storage is under `~/Library/Application Support/SORA`, with
  preferences in the `com.kocunu.sora` defaults domain. The Kairo build
  uses its own defaults domain and explicit data root. No keys, mods,
  settings, legacy saves or DLC are migrated automatically.

## Dedicated SORA build

The local SORA worktree `~/fun/sora-kairo` on `feat/kairo-launch`
contains the necessary changes. The stock installation remains separate.
The local commit is also preserved as the patch adapters/sora-kairo.patch.
No SORA executable is included. To reproduce it from a stock checkout,
run these commands from the Kairo project root with a clean target directory.

```sh
git clone https://github.com/Kocunu/sora.git ~/fun/sora-kairo
git -C ~/fun/sora-kairo switch -c feat/kairo-launch b2fd66e3ddc244f4d52cb3b2ef6aafc2fd6f4cf1
git -C ~/fun/sora-kairo submodule update --init --recursive
git -C ~/fun/sora-kairo am "$PWD/adapters/sora-kairo.patch"
```

With Xcode, Homebrew OpenSSL 4, CMake, Ninja, Python 3 and the
recursive source dependencies available, build in that worktree.

```sh
cd ~/fun/sora-kairo
OPENSSL_ROOT_DIR="$(brew --prefix openssl@4)" bash tools/sora/build.sh
plutil -extract CFBundleIdentifier raw build/bundle/SORA.app/Contents/Info.plist
```

Expect `com.kocunu.sora.kairo`. Use a separate, local, writable root per
game. For a manual smoke test set ROM to an absolute, authorized local
cartridge path, then run

```sh
ROOT="$(mktemp -d "$TMPDIR/Kairo-Sora.XXXXXX")"
build/bundle/SORA.app/Contents/MacOS/SORA --kairo-rom "$ROM" --kairo-root "$ROOT"
```

The dedicated build requires those two ordered flag/value pairs.
It exits with 64 for malformed arguments and 75 for a busy or unavailable
session lock. It takes an exclusive flock on `.sora-session.lock`.
The engine emits `KAIRO_STARTED` on stdout after startGame returns.
A process launch alone cannot prove successful emulation. The app closes
after returning from the game, and normal quit joins the emulation thread.
A crash can leave an incomplete working save. Preserve pre-session versions.
This contract assumes a single owning process. Adapters using launch stubs,
helpers or persistent library windows need separate session monitoring.

## Storage mapping

Read `src/core/file_sys/archive_source_sd_savedata.cpp` together with
`FujiBridge.mm`. Each zero component below is 32 ASCII zeroes. Hi and lo
are lower-case eight-digit halves of the 64-bit title ID.

```text
sdmc/Nintendo 3DS/<zero>/<zero>/title/<hi>/<lo>/data/
  00000001/
  00000001.metadata
load/textures/<16 uppercase hex title ID>/
load/mods/<16 uppercase hex mod ID>/
states/<16 uppercase hex title ID>.<slot>.cst
```

Preserve the complete data directory, including format metadata.
Extdata has a distinct ID and path. NAND, extdata, installed content,
shader caches and texture packs are outside a regular save snapshot.
States depend on title, build, renderer and CPU configuration. Keep them
local. Do not copy states between ARM64 and x86-64 by default.

Kairo's read-only cartridge parser in `native/rom.m` accepts a raw NCCH
header or the first NCSD partition. It reads the NCCH program ID and can
decode the original 48 × 48 RGB565 tiled icon from the ExeFS SMDH entry.
This is the game's embedded icon, not box art. It does not decrypt games.
A header match is insufficient to guarantee a valid executable or a
complete ROM. Use the content hash as the library ID because revisions
and modifications may share one title ID.

## Local verification

The isolated SORA commit is `d5537e91fec9ae01c184577be4f6df9a182fe50f`.
The arm64 bundle passed strict deep signature verification. Launching
an authorized cartridge in a new test directory produced the engine
marker. A targeted NSRunningApplication terminate request reached normal
kernel and audio shutdown and exit code 0. The equivalent interactive
command is ⌘Q in SORA. That short launch produced no in-game save.
Malformed paths returned 64 and an externally held session lock returned
75. Four local cartridges yielded three distinct title IDs and four
decodable original icons. The synthetic parser test covers truncation,
raw NCCH, NCSD, RGB565 decoding and preservation of existing artwork.

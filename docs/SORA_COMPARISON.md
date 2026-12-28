# SORA bridge audit · Kairo 0.2.1

## Which SORA?

All three macOS arm64 bundles examined identify as 0.5.2 (16).
The installed executable matched the local public project's build-edge executable
byte-for-byte (SHA-256 `61e60c5b322d77a9e70bcfd13477875f5e179aed5f958fbff44abadc5b39e60c`).
The separate older checkout at revision `6cbd14364` is not that binary.

| Bundle | Embedded revision | Defaults domain | Data |
| --- | --- | --- | --- |
| /Applications/SORA.app | b3eeafbd | com.kocunu.sora | Application Support/SORA |
| sora-kairo/build/bundle/SORA.app | d5537e91 | com.kocunu.sora.kairo | Kairo/Sessions/<game-id> |
| sora-kairo/build/bundle/SORA-021.app | 33fb500 | com.kocunu.sora.kairo.native | SORA except slots |

The adapter tree started at `b2fd66e`, differing from the installed revision in three
documentation files only. Commits `d5537e9` and `66e52ae` introduced single-ROM launch
and explicit texture activation. CMake captures Git revision at configure time.
A re-applied patch can have a different revision. Never infer state compatibility
from the marketing version. The original and isolated bundles remain in place.

## Rendering and preferences

Both inspected CMake caches use Release, C++ -O3 -DNDEBUG, Swift -O -wmo,
Metal, Vulkan and software support, Qt off, LTO off, built-in keyblob off,
system OpenSSL, SDK 27.3 and macOS 26.0 deployment. The runtime native renderer
is Metal. The core, shader sources and renderer tree are identical at these
revisions. Identical source is insufficient evidence of identical pixels.

The previous adapter used different defaults, SDMC and shader roots. Explicit
texture activation was a separate launch path. Copying a subset of preferences
once could not track subsequent edits, deleted bindings or game-specific
overrides. The native adapter reads the installed persistent defaults on every
launch before creating SwiftUI objects or initializing the bridge. It replaces
its own launch domain with settings from the fuji., Sora, sora. and SORA window
namespaces, excluding library, history, undo and slot bookkeeping. It skips
the Qt migration prompt and library refresh. This is a one-way snapshot.
Change permanent settings in SORA, quit it, then launch through Kairo. Do not
open stock SORA while playing in Kairo. The adapter checks for stock SORA
and locks the profile, but unmodified SORA does not participate in this lock.

Examples include resolutionFactor, layoutOption, swapScreen, SoraTextureFilter,
sora.post.*, fuji.controls.keyboard.*, controller settings and fuji.pergame.*.
An explicit texture disable is respected. Merely finding files below
load/textures or load/mods does not prove they are active. Normally the
adapter uses the same shaders/metal/pipeline cache. KAIRO_FRESH_SHADERS=1
redirects FileUtil::ShaderDir for this process to Library/Caches/Kairo/<UUID>
before engine startup. This diagnostic leaves the original files untouched.
New files can remain there until cache cleanup. Settings and shaders stay local.

## Save boundaries

SDMC, NAND, installed content and recovery folders belong to the selected SORA
profile. Native gameplay can update in-game saves there. The launcher must
complete its preflight and backup first. Do not invoke the adapter directly
on real data. The adapter rejects absent profile directories, another launch
lock, missing fixture preferences and ambiguous test roots.

Stock savestates are a distinct case. src/core/savestate.cpp checks the program
ID, Common::g_scm_rev or an explicit predecessor list, and in native builds
rejects revision mismatches before validating StateIdentity. The latter covers
the original ROM path hash, size, mtime, game and update version, renderer,
CPU settings, audio and payload integrity. The installed b3eeafbd revision
is absent from the bridge's predecessor list. An identical serializer does
not authorize loading a state. Use the original build and original game path
for such slots. Where supported, save in-game there before switching.

Periodic autosave can write slot 13. Manual saves target slots 1–10 and undo
can write slots 11–12 during a restore. Both Swift and FileUtil use KairoStates/
for the native adapter. Stock states/ is not used for those writes. Symlinks,
hardlinked files and subdirectories in KairoStates fail preflight. Pins, names
and notes use com.kocunu.sora.kairo.slots separate from the launch snapshot.
No header spoofing, new compatibility allowlist or automatic slot conversion.
Rebuilding from another Git revision can invalidate the adapter's own slots.

## Build and verification

Follow EMULATORS.md to build the isolated bundle first. With its two patches
already committed and a clean adapter worktree, run from the Kairo checkout.

```sh
git -C ~/fun/sora-kairo switch -c feat/native-profile
git -C ~/fun/sora-kairo am "$PWD/adapters/sora-profiles.patch"
cd ~/fun/sora-kairo
OPENSSL_ROOT_DIR="$(brew --prefix openssl@4)" bash tools/sora/build.sh
plutil -extract KairoProfileProtocol raw build/bundle/SORA-021.app/Contents/Info.plist
```

The native bundle requires protocol 1 and KAIRO_NATIVE_PROFILE=1, followed
by --kairo-rom and --kairo-root absolute arguments. With KAIRO_TEST_ROOT
only its SORA/ child and SORA.plist fixture via KAIRO_SORA_PREFS are accepted.
The dedicated adapter defaults domain can still be managed by the host
preferences daemon even when HOME is overridden. Run GUI probes sequentially.
Tests use the launch domain for transient slot metadata.

The long-term fix belongs upstream. Add a validated single-game entry point
to SORA with an explicit existing-profile mode, startup acknowledgment and a
shared lock also taken during normal launches. Keep stock library startup
unchanged when absent. Build both paths from the same commit and coordinate
state migration through SORA's existing validation. The installed app lacks
that protocol. This bridge remains a separate binary until upstream supports it.

# Runtime profiles

The worker resolves game identity before launch. The UI selects an installation and sends intent. A Blood SaveProfile has a runtime, version, profile, active local folder and optional portable scope. Unsupported actions stay unavailable. The adapters use fixed worker verbs and independent native functions rather than permitting user-supplied shell commands.

| Runtime | Launch and detection | Save handling |
| --- | --- | --- |
| [SORA](SORA.md) | Re-read the selected installation and current profile. Validate title and handshake | Existing in-game tree uses the vault. Isolated sessions retain the previous graph. State slots stay separate |
| [NXNative](NXNATIVE.md) | Scan, explicit import, resolve again, check lock, launch installed executable, read session events | Verified account tree only. Review interrupted launches before retry |
| mGBA | Resolve local application and cartridge | Dedicated session save directory |
| Native or custom | Trust a local executable and explicit argument list | Register only a separate game save folder. Unknown paths remain unmanaged |

Changing a title, region label or cover cannot grant save compatibility. Unknown layouts have no automatic import. A new runtime requires a trustworthy identity, process completion signal, capability checks, test fixture and verified local ownership rules before enabling any save exchange. Use [the save protocol](SAVE_MANAGEMENT.md) and [portability checklist](WINDOWS.md).

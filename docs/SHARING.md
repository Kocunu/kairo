# Portable library values

Library sharing is explicit per installation key and per category. It is separate from the save vault. The worker accepts only title text, a favorite bit, total seconds, or one cover, hero or logo. No scan writes a manifest. Never use a display title to derive installation identity. No executable, application bundle, profile, config, shader, key, game program, or personal path belongs in this protocol.

## Worker interface

KShare accepts seven UTF-8 fields separated by tabs through the synchronous worker request. It returns a copied string and holds no caller buffers. The caller serializes access with the existing worker lock.

| Field | Allowed value |
|---|---|
| Service | share |
| Action | peek, push or accept |
| Folder | User-selected absolute directory disjoint from local application data |
| Game | Lowercase 64-character portable digest |
| Device | Opaque local device token |
| Category | title, favorite, seconds, cover, hero or logo |
| Argument | Empty for peek, the local value for push, the exact previewed value for accept |

A push returns an observed German status or error. A peek returns status and value separated by a tab, an empty reply if the remote category is absent, or a single error field. Its artwork value is a verified local file under Artwork/Shared. Reading a preview never changes a game record or acknowledges a remote edit. The worker must request explicit confirmation before applying a preview. Accept checks the exact value again and acknowledges that category. It returns an empty reply on success and a single error field otherwise. Apply nothing on failure.

A play time is an absolute total. An explicit replacement does not add two device totals. Preserve independently recorded session rows. This protocol does not merge simultaneous play. A favorite is exactly 0 or 1. Titles reject control characters and both slash directions, including in otherwise valid titles. The title and visible pixels are data the user chooses to share. Review them before sharing. Only managed local artwork is eligible. Kairo decodes a bounded bitmap and encodes a clean PNG to avoid copying source metadata or unrelated trailing data.

## Transport and conflicts

Within Games/&lt;key&gt;/Library/&lt;category&gt;, image payloads reside in Images and records in Records. File names use the SHA-256 digest of the bytes. A record contains schema 1, the key, category, device token, creation time, parent digest or a dash, and the value or image digest. Payloads are published before manifests through coordinated exclusive writes. The local Sharing directory contains staged files and an acknowledged cursor per configured path and category. Active images stay local. The shared directory never contains a database or absolute artwork path.

A different unseen remote value blocks publication. If the same category diverges concurrently, both records survive. Multiple tips, missing ancestry, digest mismatches, and provider conflicts halt automatic adoption. Explicit selection between divergent tips is still unavailable. Older records are retained, with a conservative limit of 4,096 records per key and category. Integrity checks detect accidental damage. They do not authenticate a malicious writer. Use a trusted folder.

The status comes from the actual provider. For images the provider must confirm both payload and record before a single upload confirmation is returned. A local folder reports local storage. Offline or inaccessible folders can require a retry. There is no background polling of shared folders or automatic publication queue.

## Synthetic regression test

```sh
mkdir -p build
clang -fobjc-arc -Wall -Wextra -Werror native/{archive,cloud,share}.m tests/share.m -framework AppKit -framework ImageIO -o build/test-share
build/test-share
```

The test uses temporary directories on one Mac. It exercises explicit acknowledgment, stale previews, concurrent tips, missing ancestors, deduplication, disjoint categories, synthetic image sharing, metadata stripping, local path rejection and corrupt records. It makes no claim of a physical cross-device test.

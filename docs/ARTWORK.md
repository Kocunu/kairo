# Artwork and local cache

The macOS catalog worker downloads candidate art from [GameTDB](https://www.gametdb.com/) and official [Nintendo Europe](https://www.nintendo.com/en-gb/) product records. Optional [SteamGridDB](https://www.steamgriddb.com/api/v2) requests include 600 × 900 and 660 × 930 portrait panels, heroes and transparent logos. See [provider setup and limits](METADATA.md). These are requested dimensions, not guaranteed results. No game art, provider database, screenshots or tokens belong in git, build artifacts or public issue attachments.

## Local policy

- Keep provider files under the application support root in Catalog/&lt;title-id&gt;. A local JSON index maps categories to opaque URL-derived filenames. The names are cache keys, not content-integrity proofs. Entries are written atomically. The source index GameTDB-3ds.xml is common to all titles.
- Receive at most 18 MiB per image. Accept only a single frame, bounded backing dimensions, at most 32 megapixels and successful ImageIO thumbnail decode. Cache paths must be regular files. Reject path traversal and symbolic links in variant listings. Nonexistent files disappear from available variants.
- A cache hit for metadata never triggers an HTTP call. Explicit refresh reuses existing image URLs and may discover new variants. Updates at an unchanged URL and old GameTDB index records can remain stale. Automatic disk eviction of art is not implemented. User-selected art is stored separately so catalog updates cannot silently replace it.
- Box scans retain their original proportions. A 3DS box is wider than tall. Do not flatten the logo or stretch the cartridge icon to portrait shape. If only a 48 × 48 embedded icon is available, show it at limited scale. Rendering and GPU retention are described in [UI design](UI_DESIGN.md).

## Mac verification

A local three-title run matched all three verified program IDs and product codes without an API token or filename guessing. Each returned a 768 × 680 front box scan, an official hero, alternate covers and three screenshots. Two heroes measured 2000 × 1000 and the third 1000 × 500. The requested 1920 × 1080 height and 600 × 900 portrait dimensions were not met uniformly. No artwork was resampled to claim a larger original. Logos, additional heroes and portrait grids from the optional authenticated source remain unverified.

Build the local-only test and run the offline suite from the checkout.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Wextra -Werror -framework AppKit -framework Security -framework ImageIO native/catalog.m tests/catalog.m -o build/test-catalog
build/test-catalog
```

For a live private test, set TITLE_ID to the 16 hex digits of an authorized local cartridge and ROM to its absolute path. Use a fresh local test root. This command can print local paths, so keep its output out of public logs.

```sh
testroot="$(mktemp -d "$TMPDIR/Kairo-Test.XXXXXX")"
build/test-catalog --fetch "$testroot" "$TITLE_ID" "$ROM"
```

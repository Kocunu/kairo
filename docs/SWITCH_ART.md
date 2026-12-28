# Switch catalog and artwork

Discovery uses local app information. An explicit import can query the German [Nintendo Europe product index](https://search.nintendo-europe.com/de/select). This is a public storefront endpoint without an API stability commitment. Nintendo sees the requested application ID, image URLs and IP address. Kairo sends no filenames, local title, save data, credentials or program files. Use the images locally and never include the cache in source control or distributed builds.

## Matching policy

The worker calls KSwitchArt with the operation, title ID and an unused local title field. It accepts a 16-digit hex ID in the 01 or 04 namespace and queries the lowercase application_id_s field. Uppercase queries returned zero hits during validation. An entry must be unique, agree exactly with the requested ID and resolve to Nintendo's German Switch or Switch 2 product category. A title alone cannot resolve an edition. The catalog locale identifies the storefront, not the cartridge's region. A catalog match provides no evidence of save compatibility.

The worker provides a single tab-separated row containing title, square artwork, hero, empty logo, provider, genre, date, summary, catalog platform, publisher and locale. A missing result leaves local data usable. Manual artwork is stored outside this cache. Treat metadata suggestions as defaults on first import. Preserve user edits when refreshing.

## Cache

Entries live under `Catalog/Switch/<lowercase-id>/` inside the local application support root. The info operation reads local records only. Fetch uses the same bounded NSURLSession and ImageIO validation as the 3DS provider. It tries the original image, then the catalog preview. A missing wide image can be recovered from the official wish-list banner's source name. Unavailable originals are never upscaled into purported HD sources. An atomic record update preserves working artwork when a refresh fails. Assets can remain stale when the URL is unchanged. No logo is inferred from a DLC logo or another edition.

## Verification

A local five-ID query matched three Switch records and two Switch 2 records. All returned German metadata, square artwork and hero images. Two square images measured 500 by 500 pixels, two measured 1000 by 1000 and one measured 1080 by 1080. Three heroes measured 1920 by 1080 and two measured 2000 by 1000. These are native image dimensions. No official portrait art or transparent game logo was verified.

Offline tests mock both the index and image transport. They verify the exact request, word and field boundaries, title ID mismatch, ambiguity, platform mismatch, invalid IDs, rejected image origins, offline reuse and symlink rejection.

```sh
mkdir -p build
clang -fobjc-arc -Wall -Wextra -Werror -framework Foundation \
    native/switchart.m tests/switchart.m -o build/test-switchart
build/test-switchart
```

For a live private check with a public product ID, use an isolated test directory. Keep the output private because it contains local cache paths.

```sh
clang -fobjc-arc -Wall -Wextra -Werror -DKAIRO_LIVE_CATALOG \
    -framework AppKit -framework Security -framework ImageIO \
    native/catalog.m native/switchart.m tests/switchart.m -o build/check-switchart
folder="$(mktemp -d "$TMPDIR/Kairo-Test-XXXXXXXX")"
build/check-switchart "$folder" "$TITLE_ID"
```

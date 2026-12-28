# Metadata providers

## Discovery and matching

`src/library.blood` owns user edits, the SQLite record and the decision to use an automatic suggestion. The worker calls the macOS adapter in `native/catalog.m`. Search results never update titles of existing games. Initial imports use the matched title when available. Without a result the filename remains editable.

1. For a raw NCCH or an NCSD cartridge, read the 512-byte header of the first program partition. Compare its program ID with the imported title ID before accepting the four-character CTR-P product suffix. A missing, unsupported or inconsistent header causes no provider request.
2. Resolve the product code against the [GameTDB English 3DS database](https://www.gametdb.com/3dstdb.zip?LANG=EN). This is a bulk metadata download, cached under Catalog. A fixed process invocation streams only the 3dstdb.xml member through macOS unzip into a 24 MiB bounded buffer. The adapter does not extract arbitrary archive paths or parse DTDs. It matches literal product IDs and reads a limited set of descriptive fields. The compact parser does not handle every XML entity or schema variation.
3. For alternative regional artwork, try the matching US or European product suffix. Require equal alphanumeric titles before using another region. Enrich from the [Nintendo Europe product index](https://search.nintendo-europe.com/de/select?q=product_code_ss%3ACTRPAFEP&fq=type%3AGAME&rows=10&wt=json) only for a unique matching product. A non-European cartridge requires a confirmed local catalog title in addition to the European product match. No automatic fuzzy title match occurs.
4. German blurbs and supported player counts come from Nintendo Europe. The publisher and year use the original region where available. Imported artwork may show a different region or box rating. The player-count label is not a full mode taxonomy. Region-suffix inference can be incomplete. No critical or user score is fabricated.

A cached record is keyed by title ID. The first lookup also stores the product code, and refresh rejects a different code. Modified versions sharing that ID still share downloaded metadata. Artwork selection and title edits belong to separate content IDs. If duplicates exist in an API response the provider does not guess. Ambiguous-match selection and cross-platform matching are not implemented.

## Native bridge

`KCatalog(root, tid, op, value)` uses Foundation objects only for the duration of a call. Worker operations are serialized. The bridge converts a single TSV result to UTF-8 bytes for Blood. Provider strings are stripped of control characters. Newline-separated variant lists contain local paths only. No credential appears in the protocol.

| Operation | Input | Result |
|---|---|---|
| info | title ID | Local tab-separated title, year, developer, publisher, genre, short description, region, cover, hero, logo, attribution, first screenshot and player-count label, or empty on miss |
| fetch | title ID and absolute local cartridge path | Populate on miss, local cache on hit |
| refresh | same as fetch | Recheck providers and attempt optional SteamGridDB search |
| covers, heroes, logos, screens | title ID | Cached variants as paths |
| selected | title ID and managed Artwork copy | First cached variant with identical contents, or empty on a miss. Local worker only. |
| credentials | main thread only | A secure AppKit sheet for changing or deleting a SteamGridDB key, returning German status |

## Provider contracts and privacy

- GameTDB describes individual downloads and supported clients in its [FAQ](https://www.gametdb.com/Main/FAQ). Nintendo's public web product index and game pages have no contractual API stability. Changes to markup or rights can affect availability. GameTDB and the Nintendo catalog assets remain subject to their respective terms. No provider data is bundled or republished.
- [SteamGridDB API v2](https://www.steamgriddb.com/api/v2) documents bearer authentication, autocomplete and grids, heroes and logos by game ID. See [the provider's OpenAPI schema](https://www.steamgriddb.com/static/openapi.yml). The optional API key can be generated in [preferences](https://www.steamgriddb.com/profile/preferences). Store it as a device-only, unlocked Keychain item. A changed ad hoc signature may require the user to approve access again. Explicit refresh tries an exact normalized title match using only the public catalog title, then requests static, non-adult, non-humorous images with flashing content filtered. Three variants per category are requested. No live authenticated test has been made.
- [IGDB](https://api-docs.igdb.com/) requires a Twitch application, client ID and OAuth token and documents four requests per second and eight concurrent requests. Its developer agreement must be checked before distribution. A desktop app must not distribute a shared client secret. No IGDB credentials are collected by this build.
- [ScreenScraper API v2](https://www.screenscraper.fr/webapi2.php) requires developer identification, a developer password and software name. It mandates per-account minute and day quota handling. URL query credentials would require redaction everywhere. This provider was evaluated, not enabled.

Network requests use ephemeral NSURLSession, OS TLS validation, fixed HTTPS origins, no cookies, no redirects and bounded response sizes. No ROM bytes, local filenames, library database, save data or personal paths leave the machine. Providers do see the requested product codes, artwork resources and network address. When configured, SteamGridDB receives the public catalog title and its own authorization header only. Requests are serial with at least 180 ms of spacing and 550 ms for token-authenticated queries. HTTP 401, 403, 429 and transport failures suppress further requests to that origin for the current worker. A future worker may retry. A persistent Retry-After schedule and background queue are future improvements.

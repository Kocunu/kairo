# Kairo 0.3.0 · Build 4 · engineering preview

PR #27 merged after both hosted checks passed. Unified Library is on feat/unified-library in #44. The separate SORA protocol is in Kocunu/sora#7. Leave installed SORA untouched.

- Built locally with Blood 0.0.25. Compiler check, 6 Blood tests, 39 Python cases and 11 native fixtures passed. Lint still reports five warnings. See docs/TESTING.md.
- Verified additive migration on a copy, confirmed installation import, five runtime launches and two repeat launches with isolated restore. One host failed on exit. Shader timings and limits are in docs/SORA.md.
- Verified opt-in library exchange locally and profile checkpoint transport using a synthetic iCloud Drive tree on one Mac. No automatic import or personal cloud migration.
- Hosted macOS runners have had capacity failures. Keep this preview under review pending green checks. See docs/KNOWN_ISSUES.md for remaining work including device pairs, transfer queue, packs and extended settings.

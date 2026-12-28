# Kairo engineering

- Keep launch and save policy in Blood. Read docs/RUNTIMES.md and docs/SAVE_MANAGEMENT.md before changing an adapter. Test with synthetic trees or verified copies. Never launch a real installation from CI.
- Preserve installation, edition, account, profile and version boundaries. Never include a game binary, private path, provider cache or local evidence in a commit. Exercise an interrupted session and stale cloud branch for changes in recovery policy.

- Read docs/ARCHITECTURE.md and docs/KNOWN_ISSUES.md first. Check upstream API examples at the pinned Blood tag. After bootstrap the compiler's skill is under .tools/blood/toolchains/v0.0.25/share/skill/SKILL.md.
- Keep domain rules and UI in Blood. Restrict macOS dependencies to native adapters and packaging. Specify buffer lifetime, encoding and thread ownership for FFI changes.
- Work on feature branches with small conventional commits. Separate file ownership during parallel work. Serialize Blood commands per checkout to avoid competing store owners.
- Run scripts/build.sh --release, .tools/blood/bin/blood check and scripts/test.sh before merging. Review lint output. Use KAIRO_TEST_ROOT with a fresh absolute local folder for manual fixture tests.
- Never commit personal settings, credentials, cartridges, artwork, screenshots, BIOS or saves. Never edit stock emulator data. Live provider tests must use an isolated Kairo-Test folder and synthetic data.
- Never delete originals, silently resolve divergent heads, advance a head on failed publication to local history, or equate directory writes with upload confirmation.

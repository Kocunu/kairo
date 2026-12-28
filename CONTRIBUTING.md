# Contributing

Start with an issue and a short feature branch off main. Explain how to reproduce the change, list tests and note any data format or compatibility risks in the pull request. Use Conventional Commits. Review staged paths and content for private data before every push. The source repository is public. Recheck patches, build logs and example data for accidental disclosures. No binary release or project license has been approved.

Read [AGENTS.md](AGENTS.md) for the build and safety checks. Use only disposable test roots and synthetic fixtures for regressions. For changes to save handling include a failed-write case, byte-level recovery checks and concurrent writer behavior. For UI changes verify keyboard use, both appearances and at least two window sizes.

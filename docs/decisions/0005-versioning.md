# 0005. Versioning and changelog

- Status: accepted
- Date: 2026-11-29
- Decided by: Ian

## Decision

- Semantic Versioning, starting at 0.1.0. The version lives in the `VERSION` file.
- `CHANGELOG.md` in Keep a Changelog format. Every change adds a line under Unreleased.
- A git tag `vX.Y.Z` marks a release. The Docker image carries the version, commit and build date.
- The app shows the version and commit in the sidebar, and has About and Changelog pages.

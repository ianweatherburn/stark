# 0005. Versioning and changelog

- Status: accepted
- Date: 2026-11-29
- Decided by: Ian

## Decision

- Semantic Versioning, starting at 0.1.0. The version lives in the `VERSION` file.
- `CHANGELOG.md` in Keep a Changelog format. Every change adds a line under Unreleased.
- A git tag `vX.Y.Z` marks a release. The Docker image carries the version, commit and build date.
- The app shows the version and build number in the sidebar, and has About and Changelog pages.

## When each number changes

Agreed with Ian on 2026-11-29.

- **Build number** (`STARK_BUILD_NUMBER`): the count of commits, stamped by `scripts/deploy.sh` and
  CI. It goes up with every pushed commit and identifies the exact code running. It is not a
  release.
- **Version** (`VERSION`, `X.Y.Z`): changes only when a release is cut. A release is a finished,
  tested batch merged to `main`, tagged `vX.Y.Z`, with its changelog lines moved out of Unreleased.
  - Patch (0.1.0 → 0.1.1): bug fixes only, nothing new.
  - Minor (0.1.x → 0.2.0): new features. Before 1.0, also any change that needs action on update
    (a new required setting, for example), called out in the changelog.
  - Major (0.x → 1.0.0): the roadmap's features complete for Plex and Silo, proven stable
    in use. After 1.0, major goes up only for changes that can break an existing install.
- Each pull request states its proposed version, and bumps `VERSION` and the changelog in the same
  PR, so the version changes when Ian merges it.

---
name: release
description: How SkySlip releases and hotfixes work. Use when a release, a version bump, merging `dev` into `main`, or a fix that must ship before the rest of `dev` (a hotfix) comes up.
---

# Releasing

- Releasing is merging `dev` into `main`, and I decide when.
- Before the release PR into `main`, run `scripts/whats-new.sh stamp` on `dev`.
- Every merge to `main` that touches more than Markdown and `docs/` publishes a release.
- Merge `dev` into `main` with a merge commit, not a squash, so the two don't drift apart and the release still sees each PR's commit message.
- The version bump comes from the commits since the last tag: `[minor]` or `[major]` in a PR's title bumps it further. More in `DEVELOPMENT.md#releases`.

## Hotfixes

A fix that must ship before the rest of `dev` branches from `main` and goes to `main`. Then merge `main` back into `dev`.

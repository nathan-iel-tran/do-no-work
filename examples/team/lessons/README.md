# Lessons

The nightly librarian owns this directory. It reads the `## Lessons` sections of the PRs merged since its last good run (at most 14 days back) and writes one file per lesson here; a run that fails puts this directory back as it was. Do not edit lesson files by hand while the librarian runs; commit your own changes first.

## File format

`lessons/<slug>.md` with frontmatter:

```
---
title: Short imperative title
repos: [example-owner/app]
sources:
  - https://github.com/example-owner/app/pull/1
created: 2026-01-01
last_verified: 2026-01-01
---

One to five lines stating the reusable fact and when it applies.
```

Optional frontmatter for a lesson that may no longer hold:

```
stale: true
stale_reason: Superseded by a newer lesson, or last_verified is older than stale_after_days.
```

## Rules

- A new lesson that says the same thing as an existing one is merged into it: add the PR to `sources` and bump `last_verified`.
- A lesson is marked `stale: true` when a newer lesson contradicts it or `last_verified` is older than `stale_after_days`.
- Lessons are never deleted.
- Every file carries `last_verified`.

## Why

The interactive chief read a stale local clone of a target repo (31 commits behind) and planned an issue against old code. It cannot `git fetch`, so a local checkout is never a reliable source.

## What Changes

- `chief.md` tells the chief to read code and docs from GitHub's default branch with `gh api`, `gh search code` and `gh pr list`.
- `team-chief-context` adds a `default branch heads` section: the head SHA of each in-scope repo, so the chief can cite what it read.
- `team-chief-write-guard` allows `gh api` GET reads of `repos/<owner>/<repo>/...` and `gh search code`, and still denies any other method, field, `--input`, other header, other host and graphql.

## Impact

- Touches a guard hook's allowlist (`team-chief-write-guard`, via `team_knowledge_bash_ok`); tests cover each allowed read and each denied write form.
- A local path the chief cites still works; only the source of truth changes.

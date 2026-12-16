## Approach
A receipt is a fact written by bash, not a claim written by a model. `bin/dnw-verify` is a small runner around a per-repo verify skill that already follows the pstack convention; it adds the three things the skills deliberately leave out: a fixed order, a timeout and a record that outlives cleanup. The engineer runs the repo's verify scripts through it, in a fixed order with a timeout. Nothing here asks a model to judge a result: exit codes decide.

## Discovery
The convention is pstack's `create-verification-skill`, mapped to Claude Code by its adapter (`.cursor/skills/` becomes `.claude/skills/`): a skill is a directory `.claude/skills/verify-<app>/` holding `SKILL.md` (without it the skill never registers) and `scripts/`. The three fleet skills use the same entry point names, so those are the contract:

| Step | Script under `scripts/` | Required |
|---|---|---|
| `launch` | `launch.sh` | yes |
| `doctor` | `doctor.sh` | yes |
| `drive` | `drive.sh` and every `drive-*.sh`, in name order | at least one |
| `cleanup` | `cleanup.sh` | yes |

`env.sh`, `shot.sh` and the rest are the skill's own helpers and are never run directly. One skill is used as found. With several, `--skill <name>` (the directory name, or `<name>` without the `verify-` prefix) picks one and no choice is made silently: without it the run exits 2 listing the candidates. The repo root is `git rev-parse --show-toplevel` of the current directory, and every script runs with that as its working directory.

## Exit codes
| Code | Meaning |
|---|---|
| 0 | Every step passed; a receipt with `result` `pass` was written. With `--check`: a skill exists |
| 1 | A step failed, timed out or is missing; a receipt with `result` `fail` was written. With `--check`: no skill |
| 2 | Usage or environment error (no `--feature`, not a git repo, several skills and no `--skill`, receipt not writable) |
| 3 | No verify skill: stderr says `no verify skill`, no receipt is written, nothing ran |

## Step order and outcomes
`launch`, then `doctor` only if launch passed, then every drive script only if doctor passed, then evidence collection, then `cleanup`. Cleanup always runs when its script exists, because a failed launch can leave a server behind (pstack: clean after every failed iteration). Each step ends as one of:

| status | exit | when |
|---|---|---|
| `ok` | 0 | the script exited 0 |
| `failed` | its code | any other exit, including 126 for a script that is not executable |
| `timeout` | 124 | the script was still running after `--timeout` seconds (default 600); it and its descendants are killed |
| `missing` | null | the entry point does not exist; the run is failed and the step is named in the receipt |
| `not-run` | null | an earlier step failed; the reason is in the step's `reason` field |

A `missing` or `not-run` step is a failed run. The runner never reports a step it did not run as passed, and never drops one from the receipt.

## Evidence
The three skills write their proof to `.verify-evidence/<run>/` (gitignored), keep it through cleanup and keep their state under `.verify-evidence/.state/`. The runner treats `.verify-evidence/` as the evidence root. Telling this run's files from earlier ones by name is wrong: a fixed name such as `shot.png` that an earlier run left, or that this run overwrote, looks old. So before `launch` it moves every top-level, non-dot entry (never `.state/`, which holds pids and, for some skills, keys) into `.claude/team/verify/<timestamp>/leftover/` (a rename inside the repo, nothing deleted), and after the drive steps everything in the root is this run's. That is copied, name by name through a `for` over the glob (never a word-split list), into `.claude/team/verify/<timestamp>/evidence/` before `cleanup`, so a cleanup that deletes the skill's evidence cannot take the receipt's evidence with it. The captured output of every step goes to `.claude/team/verify/<timestamp>/<step>.log`. `leftover/` is not listed under `evidence` in the receipt; its top-level names are listed under `leftover`.

No evidence is a failure, not a pass: a receipt is proof that the app ran, so an `evidence` step with nothing to copy is recorded `none` (null exit, reason `no evidence from this run`) and fails the run. The pstack convention has no flag for a skill that produces no evidence and says only that proof lives "in a location the skill names"; this runner reads `.verify-evidence/`, so a skill that writes elsewhere fails until it also writes under `.verify-evidence/`.

## Receipt
`.claude/team/verify/<timestamp>.json` (UTC, `YYYYmmddTHHMMSSZ`, with `-2`, `-3` appended when a run in the same second already holds the name), one object. Paths are relative to the repo root, so a pasted receipt holds no home directory:

```json
{
  "feature": "export keeps column order",
  "commit": "3f9c2e1a...",
  "dirty": false,
  "skill": ".claude/skills/verify-app",
  "started": "2026-12-16T05:10:00Z",
  "ended": "2026-12-16T05:10:41Z",
  "steps": [
    {"name": "launch", "script": ".claude/skills/verify-app/scripts/launch.sh", "status": "ok", "exit": 0, "seconds": 12, "log": ".claude/team/verify/20261216T051000Z/launch.log"},
    {"name": "drive-main", "script": ".claude/skills/verify-app/scripts/drive-main.sh", "status": "failed", "exit": 1, "seconds": 20, "log": ".claude/team/verify/20261216T051000Z/drive-main.log"}
  ],
  "evidence": [".claude/team/verify/20261216T051000Z/evidence/20261216-051012/main-390.png"],
  "leftover": [],
  "overall_exit": 1,
  "result": "fail"
}
```

`commit` is `git rev-parse HEAD` and `dirty` is true when `git status --porcelain` is not empty, so a receipt taken over uncommitted changes says so. The engineer runs the runner after its last commit. `feature` is the `--feature` text with control characters turned into spaces.

The runner appends `.claude/team/verify/` to the repo's `info/exclude` when `git check-ignore` does not already ignore it. In a dispatcher worktree `.claude/team/` is already excluded, so it changes nothing there.

## Interruption
On `INT`, `TERM` or `HUP` the runner runs the skill's `cleanup` once and exits 130, 143 or 129. No receipt is written for an interrupted run, because no overall result exists.

## Allowlist
`DEFAULT_TOOLS` in `bin/team-dispatch` gains `Bash(dnw-verify:*)` and nothing else. In particular there is no rule for `.claude/skills/...` or any `launch.sh`, so the engineer does not call a skill script by name, and its instructions say to use the runner. This is not containment. The engineer can write or edit verify scripts (it has `Write` and `Edit`) and run them through `dnw-verify`, as it can already run anything it writes through `make`, `npm` or `./tests/*`; the grant is the same trust and `dnw-verify` is not a sandbox. The runner adds a fixed order, a timeout and a record, nothing more. The test asserts the default list holds exactly one `dnw-` entry and none naming a skill path.

## Coverage
Question: does repo R carry a verify skill on its default branch. One lookup path, used by `team-status` and the chief hook, in `bin/team-lib.sh` appended after the existing functions (`team_verify_probe` for one repo, `team_verify_report` for the whole scope):

1. `gh api repos/<R>/contents/.claude/skills`. HTTP 404 means `no`. Any other failure means `unknown` with the first line of the error. A 200 answer that is a single object (a file named `skills`) means `no`; an answer that is not JSON is `unknown`.
2. For each directory entry named `verify-*`, `gh api repos/<R>/contents/.claude/skills/<name>/SKILL.md`. 200 is `yes`; 404 tries the next candidate; anything else is `unknown`. No candidate left is `no`.

The file body is never read (only the status of the answer), so the contents-API class guard in `tests/review_pin_bump_test.sh` is untouched. Nothing is guessed: `unknown` is a result, it is printed as such, and `team-status --coverage` exits 1 when any repo is `unknown`.

The repos checked are the in-scope ones: each `allow_repos` entry, with `owner/*` expanded by `gh repo list <owner> --no-archived --source --limit 1000` (1000 results count as a failed listing), then filtered by `team_repo_allowed` so deny, engine and config repos never appear. With `allow_topic` set the list comes from `team_scope_repos` (feat-39) instead, and an owner whose topic search failed becomes an `unknown` line. Both paths only call the scope functions; none of them is changed.

Probes run in parallel batches of 10 (each is independent and bounded), the same way for both callers. Every `gh` call goes through `team_gh_timed` with `TEAM_VERIFY_GH_TIMEOUT` seconds (default 30; the chief hook sets its 4 second limit), and a timeout is `unknown`.

`team-status --coverage` prints, after the usual sections:

```
verify coverage  4 repos: 2 with, 1 without, 1 unknown
  without  o/api
  unknown  o/web  HTTP 502
  with     o/app
```

It needs the team config, calls `gh` read-only and never `claude`; without `--coverage` the command still reads local state only. `--coverage` with `--json` is a usage error.

The chief hook adds `=== verify coverage ===` after the board, listing repos without a skill and repos that are `unknown`, each line indented and clipped, with the sentence that they are candidate issues and the chief decides. The section is skipped with a one-line note when the board lookup already failed, so a dead `gh` costs one timeout, not two. The hook files no issue itself.

## Tests
`tests/verify_test.sh` builds a throwaway git repo with a fake verify skill (four scripts of a few lines, behaviour switched by files in the repo): receipt content, evidence kept when the fake cleanup deletes the skill's own evidence, a failing doctor and a failing drive, a timeout that kills the sleeping child, a missing cleanup, no skill, `--check`, several skills, a feature text with quotes, a dirty tree, the interrupt path and a clean `git status` afterwards. `tests/team_dispatch_test.sh` asserts the default allowlist. `tests/team_status_test.sh`, `tests/team_hooks_test.sh` and `tests/team_agents_test.sh` cover coverage and the agent texts with fake `gh`. No test touches the network or the real home.

## Approach
The engineer's run already has a record, a worktree, a claim on the issue and a dispatcher that wakes every few minutes. Shipping is more states on that record, advanced by the same tick. Every gate decision (may this merge, did the deploy finish, did the check pass, roll back or not) is bash over `gh` answers, files and validated JSON, so it is testable with the fake `gh` and `claude` the suites already use. Two kinds of model call can happen after the PR exists, both through plumbing that already exists: the **verifier** pass (an agent that did not write the change runs it the way a user would, before merge on a local run and after deploy on the live target), launched like the reviewer pass; and **fix attempts**, at most 3 per issue: two resumes of the original engineer's own session, then one fresh fix agent.

The rule behind the verifier is the shipping playbook's: the author cannot verify its own work. Green CI, an approving review bot and the engineer's own `dnw-verify` receipt (feat-41) and proof gate (feat-48) say the code builds and the author's checks pass. They are not a verdict that the change does what the issue asked when someone uses it.

## Config
In the owner's private `config.json`, validated strictly by `team_config_load` like every other key. Absent: nothing ships, behaviour is exactly today's.

```json
"ship": {
  "review_label": "REVIEWED",
  "review_actors": ["github-actions[bot]"],
  "verifier_minutes": 30,
  "deploy_start_minutes": 15,
  "deploy_minutes": 60,
  "verify_seconds": 600,
  "rollback_minutes": 30,
  "repos": {
    "example-owner/app": {
      "merge": true,
      "deploy": {"kind": "workflow", "workflow": "deploy.yml"},
      "verify": {"target": "https://app.example.com", "skill": "verify-app", "session": "/srv/team-sessions/app.json"},
      "rollback": {"run": ["gh", "workflow", "run", "deploy.yml", "-R", "{repo}", "-f", "ref={last_good_sha}"], "workflow": "deploy.yml"}
    },
    "example-owner/bot": {
      "merge": true,
      "deploy": {"kind": "release", "bump": "patch", "workflow": "deploy.yml"},
      "verify": {"target": "https://bot.example.com/health"}
    },
    "example-owner/lib": {"merge": true}
  }
}
```

| Key | Rule |
|---|---|
| `repos.<owner/repo>` | must be a valid slug; an entry for a repo out of scope (`team_repo_allowed`) is ignored and logged, never an error, so scope stays the one switch |
| `merge` | boolean, default `false`. `false`: the record stops at `pr` as today and the owner merges; shipping continues from `merged` once they do (when `deploy` is set). The pre-merge verifier runs only where `merge` is `true` |
| `deploy.kind` | `workflow` (wait for `deploy.workflow`'s run on the merge commit), `release` (create a release, then wait for `deploy.workflow` when set), `dnw-apply` (valid only for `engine_repo`). Anything else is a config error |
| `deploy.bump` | `release` only: `patch` (default) or `minor`; the latest release tag must be `vX.Y.Z` |
| `verify` | required when `deploy` is set. `target`: an `https://` or `http://` URL (for `dnw-apply`: absent, the check is `dnw-doctor`). `skill`: optional, as `dnw-verify --skill`, used by both verifier modes. `session`: optional absolute path of a test-account browser storage-state file, mode 0600, outside the state run directories, worktrees and repos (see Live browser and authentication) |
| `rollback.run` | optional argv array, first word `gh`, no shell. Placeholders `{repo}`, `{last_good_sha}`, `{last_good_tag}` only, each substituted from a validated value (slug, 40-hex SHA, `vX.Y.Z`); an unknown placeholder is a config error |
| `rollback.workflow` | optional: wait for that workflow's newest run started after the rollback command, bounded by `rollback_minutes` |

An entry with `merge` and no `deploy` is a repo where merged is done (a library). The finish line is then `merged`, the engineer writes `Closes #<n>` as today and GitHub closes the issue. The pre-merge verifier still runs there.

Why the private config and not the repo: a key in the target repo could be added by the engineer's own PR. feat-48's `.claude/team.json` validation already rejects unknown keys, so a `ship` key there fails the run instead of being read.

Existing grants: the owner's config gets entries for the bot repo (`release` with its deploy workflow, the grant it already has) and for the engine repo (`dnw-apply`); see The engine repo for how the latter works.

## State machine
One record per issue, `$TEAM_STATE_DIR/runs/<key>.json`, as today. `status` gains four values; everything shipping needs sits under a `ship` object in the same record, written atomically (temp file and rename) like every other record write.

```
running -> pr --(gates green, verifier PASS / PASS+NOTES)--> merged --> deploying --> verifying --> verified (issue closed)
            |   \                                               \           |   \             |
            |    pre-merge failure (red CI, review finding,       no deploy: |    deploy fail/ | live verifier FAIL
            |    proof gate, verifier FAIL, conflict)             verified   |    timeout:     v
            |         |                                           at merge   |    blocked     rollback (if declared)
            |         v                                                                        |
            |    fix attempt (attempts < 3) <---------------------------------------------------+
            |      1-2: resume the original engineer's session
            |      3:   fresh fix agent (diff + failure + result notes)
            |      -> new head -> every gate again
            |    attempts = 3 and still failing: needs-human, DM (after a merge: rollback, hold)
            |    verifier NO-WAY-TO-RUN: needs-human, owner merges
            \-- PR closed: failed
```
| status | meaning | advanced by |
|---|---|---|
| `pr` | PR open: waiting on the verifier, review, CI or the owner | verifier launch and reap, merge gate |
| `merged` | merge commit known, deploy not yet seen | deploy step |
| `deploying` | deploy started (workflow run id or release tag recorded) | polls `gh run view` each tick |
| `verifying` | live verifier pass running, pid recorded | reaped like an engineer run |
| `verified` | terminal: issue commented and closed, `claimed:eng` removed | none |

`ship` holds: `pr` (current), `prs` (all, in order), `gated_head` (the head feat-48's gate passed), `pre` (the pre-merge verifier: `head`, `verdict`, `comment_id`, `notes`, `at`, `pid`), `attempts` (0 to 3, the fix attempts used for the issue), `attempt_log` (one entry per attempt: number, `agent` `original` or `fresh`, trigger, head before, started), `session_id` (the original engineer's Claude session, from its JSON result), `merge_sha`, `merged_at`, `merged_by` (`dispatcher` or the login), `deploy` (`kind`, `run_id` or `tag`, `url`, `started`, `ended`, `result`, `superseded_by`), `last_good_sha` and `last_good_tag` (taken once, before the first deploy of the issue, never overwritten by the fix), `live` (the live verifier: `verdict`, `receipt`, `at`, `pid`, `tail`), `rollback` (`result`, `at`, `url` or `none declared`), `hold` (true while the repo must not ship anything else), `waiting` (why a `pr` is not merging yet).

A fix attempt uses the existing engineer statuses (`running`, `handoff`, `question`, `answered`) with `ship.attempts` already incremented; `runs` keeps counting, `questions` keeps its count, `role` is unchanged (feat-50).

### Tick order
1. Reap finished engineer runs and verifier passes (existing reap, extended to verifier pids).
2. Advance ship records in age order, one step each: verifier launch, merge gate, deploy poll, live verifier launch. Bounded by the existing tick lock; each `gh` call goes through `run_bounded`.
3. Resume handoffs, answers and fix attempts (fix attempts rank with handoffs, before new claims).
4. Claim new issues.

Verifier passes are model runs, so they count against `concurrency` with engineer runs, and rank before new claims: finishing a PR beats starting one. Step 2 makes at most one `gh pr view` per `pr` record in a ship repo and one `gh run view` per `deploying` record per tick. Records in repos without an entry are not polled.

### Per-repo ship lock and hold
A repo has at most one record in `merged`, `deploying`, `verifying`, or a fix attempt started after its PR merged (any engineer status). While one exists, no other PR in that repo is merged by the dispatcher; it stays `pr` with `waiting: <repo> shipping #n`. Pre-merge verifier passes are not blocked by the lock; only the merge is. Reason: the live check must judge one change, rollback must undo one change, and after a rollback the default branch still holds the bad change, so any later deploy would ship it again.

When the last fix attempt after a merge fails, the record is `blocked` with `ship.hold` true. The hold lasts while that issue is open and labelled `needs-human`; the owner releases it by fixing and closing the issue, or by removing `needs-human`. No new command. A hand merge by the owner during a hold is the owner's choice; the repo's own deploy path runs and the dispatcher does not track it.

## The verifier
A pass launched through the same plumbing as the existing reviewer pass (`review_pr`: fresh headless `claude -p`, its own run directory, fenced inputs, one bounded process, no tools beyond its list), with its own agent card, `claude/agents/verifier.md`. It is not a new top-level component, timer or command; the dispatcher runs it as a step of the engineer's record. It cannot be the engineer: different agent, fresh context, it never sees the engineer's transcript or `HANDOFF.md`, and it runs in a checkout the dispatcher made, not the engineer's worktree.

**Decision (owner, 18 Dec 2026): the verifier is its own agent card, not a role.** `claude/agents/verifier.md` is a separate card because the reviewer card has no `Bash` and cannot run anything, and widening the reviewer would give every review pass commands it does not need. It reuses the reviewer's launch path (`review_pr` plumbing) instead of adding a component. It is not in feat-50's `roles` registry and is never routed by a `role:` label: it never builds, it only judges a change someone else built.

### What it gets
- A checkout made by the dispatcher from its clone cache: the PR head (pre-merge) or the deployed commit (live), detached, under `$TEAM_STATE_DIR/verifier/<key>/head/`; pre-merge also the parent (the merge base with the default branch) under `.../parent/` when the skill can run twice.
- As fenced untrusted data in the run directory: the approved issue text, the PR body's `## Proof` (the engineer's claim, labelled as a claim to test, not a result), the diff stat and diff (capped), the verify skill's `SKILL.md`.
- Fixed prompt text: the mode, the absolute paths, the one command shape it may run, and the verdict schema.

### What it may do
- Tools: `Read`, `Grep`, `Glob`, and `Bash` limited to `dnw-verify` (local or `--live` mode as the mode allows) and `dnw-drive` (local base URLs only pre-merge, as feat-44 enforces; in live mode exactly the configured target, see Live browser and authentication). No `Edit`, no `Write`, no `gh`, no `git push`, no MCP servers (`--strict-mcp-config` with none). The UI case drives the page in a headless browser through `dnw-drive` and the skill's control scripts and takes screenshots; a CLI repo's skill runs the commands; an API repo's skill hits the endpoints. The verifier chooses what to exercise from the issue's acceptance; the skill decides how to start and drive the app.
- `--permission-mode dontAsk`, the feat-48 per-run deny list, the Claude Code Bash sandbox with the feat-48 engineer sandbox settings (credential paths in `denyRead`, writes only under the verifier checkout and its scratch), started under `env -i` with the gate's allowlist minus anything that authenticates (`GH_TOKEN`, `SSH_AUTH_SOCK` never; `CLAUDE_*` only for its own login), and a scratch `HOME` for the processes it starts. No sandbox: the pass does not run, `NO-WAY-TO-RUN` with reason `no sandbox`, unless `allow_unsandboxed_checks`.
- Parent versus head: when the skill runs locally, the verifier runs the same drive on the parent and on the head and compares (screenshots side by side, outputs diffed). A change whose head behaves like its parent where the issue says it should differ is a FAIL.

### What it returns
One JSON object as the envelope's `structured_output` (the chief answer pattern, feat-45): `{"verdict": "PASS"|"PASS+NOTES"|"FAIL"|"NO-WAY-TO-RUN", "summary": "...", "notes": ["..."], "exercised": ["..."], "receipts": ["..."]}`, bounded sizes, exactly these keys. The script, not the model, then decides:
- Any receipt the verifier names must exist under its checkout's `.claude/team/verify/`, and the script reads its exit. A `PASS` or `PASS+NOTES` with no receipt, or with a receipt whose exit is not 0, becomes `FAIL` (`verdict not backed by a receipt`). The model can lower a verdict, never raise one.
- No verify skill at the checked-out commit (`dnw-verify --check` exit 1, run by the script before any model call) gives `NO-WAY-TO-RUN` without a model call.
- A malformed reply, timeout (`verifier_minutes`) or crash is `NO-WAY-TO-RUN` with the reason, never a pass.

The dispatcher posts one PR comment headed `## team verify` with the verdict, summary, notes, what was exercised and the receipt summaries (evidence stays on the host; paths only), passed through the token redaction and the mention neutraliser, and records the comment id and the verdict in `ship.pre` together with the head it judged. The merge gate reads the verdict from the record, never from a GitHub comment, so a lookalike comment by anyone moves nothing.

### Pre-merge
Runs once per PR head after the run is finalised as `pr` (Lessons check, feat-48 proof gate and feat-50 screenshot gate passed). A head that changes (a push, a fix attempt) needs a new verdict from a new verifier pass; GitHub's `update-branch` commit (parents exactly the judged head and a default-branch commit) keeps the verdict, since it adds only reviewed code.
- `PASS`, `PASS+NOTES`: the merge gate may merge. Notes stay in the PR comment and the final `## team shipped` comment.
- `FAIL`: a pre-merge failure. The verifier's report goes to the next fix attempt (see Fix attempts).
- `NO-WAY-TO-RUN`: the PR needs the owner: the issue gets `needs-human` and a comment saying why (no verify skill, no sandbox, malformed reply), and the merge gate waits for the owner to merge by hand; shipping continues from `merged` if they do. For "no verify skill", the chief hook already lists the repo under verify coverage; the chief may propose a verify-skill issue and files it only when the owner agrees (existing rule).

### Live
After the deploy, the same agent card runs in live mode against `verify.target`, from a checkout of the deployed commit. Its Bash is `dnw-verify --live <target>` and `dnw-drive` in live mode (see Live browser and authentication), with the target fixed by the dispatcher (the allow rules are built from the config value). The verifier reads the live receipt and evidence and judges whether they show the change working for a user, not only that the service answers. The same script rules apply: no receipt or a non-zero receipt is `FAIL`; no `live.sh` or no skill is `NO-WAY-TO-RUN`.

`dnw-verify --live <target> [--skill <name>]` is a new mode of the runner: it runs only `scripts/live.sh` and `scripts/live-*.sh` of the skill, in name order, each bounded by `--timeout` (`verify_seconds`), with `DNW_VERIFY_TARGET` and `DNW_VERIFY_MODE=live` in the environment; `launch.sh`, `doctor.sh`, the drives and `cleanup.sh` never run, because they start and change a local app. A skill without `live.sh` exits 4 `no live check` and writes no receipt. The receipt carries `mode: live` and `target`. `live.sh` is the repo's check of the deployed feature, reviewed like any code; it may call `dnw-drive` in live mode for pages. For `dnw-apply`, live mode is `dnw-doctor` exit 0 and no model pass.

### Live browser and authentication
Owner decision (18 Dec 2026).
- **One non-local origin.** `dnw-drive` keeps feat-44's local-only rule everywhere except one case: in live mode (`DNW_DRIVE_MODE=live`, set only by the dispatcher in the live verifier's environment) it may open exactly the origin of the configured `verify.target` for that repo (`DNW_DRIVE_LIVE_TARGET`), and nothing else non-local. A base URL with another origin exits 2 `refusing non-local base URL`, and a top-level navigation off that origin is aborted as `off-origin`, as today. The verifier cannot set these variables: a command starting with `NAME=value` matches no allow rule under `dontAsk`, and `export` and shells are not allowed.
- **The dispatcher holds the session.** A repo whose live pages need a login declares `verify.session`: the path of a browser storage-state file for a test account, which the owner creates and refreshes. The file must be a regular file of mode 0600 owned by the owner, outside `$TEAM_STATE_DIR/runs`, every worktree, every verifier checkout and the repo; the config check refuses anything else. Its path is in the `denyRead` list and the `Read(...)` deny rules of every engineer, fix agent and verifier run, so none of them can read it.
- **Injected per run, never handed over.** For a live verifier pass with a session, the dispatcher starts a headless browser outside the agent's sandbox, loads the storage state into a fresh context restricted to the target origin, and passes only its local DevTools endpoint (`DNW_DRIVE_CDP`, a loopback address with a per-run token) in the verifier's environment. `dnw-drive` in live mode attaches to that browser and never reads a session file; the session file path never appears in the verifier's environment, prompt, arguments or run directory. The dispatcher closes the browser and deletes the context when the pass ends. In live mode `dnw-drive` refuses JavaScript scenario modules and has no command that exports cookies or storage, so the verifier sees what the test account sees on the page and nothing of the credential. Session cookies should be `HttpOnly`; the docs say so.
- **Read-only without authentication.** With no `verify.session`, live mode is read-only: `dnw-drive` aborts every request to the target origin whose method is not `GET`, `HEAD` or `OPTIONS` and records it as a `blocked-write` problem, which fails the step. With a session, requests act as the test account, which exists so that live checks can use the app; the owner chooses what that account may do.
- **Expired session.** When the browser lands on a page the skill marks as the login page, or the dispatcher cannot load the state, the verdict is `NO-WAY-TO-RUN` with `live session missing or expired`, never `FAIL`, so a stale test login never rolls back a good deploy. The owner refreshes the file.

Live results: `PASS` or `PASS+NOTES` is `verified`. `FAIL` is a live failure (next section). `NO-WAY-TO-RUN` is `blocked live verify unavailable: <why>`, no rollback, `needs-human`, DM: a setup gap, not a regression.

`verified`: one issue comment headed `## team shipped` (PRs, merge SHA, deploy URL, both verdicts and their notes), `gh issue close --reason completed`, `claimed:eng` removed, one `daily_log` line when configured, the verifier checkouts removed. A failed close is logged and retried next tick; the record is `verified` either way.

## Merge gate
`team_merge_verdict` in `bin/team-lib.sh` takes the JSON of one `gh pr view <n> -R <repo> --json state,isDraft,headRefOid,mergeStateStatus,labels,statusCheckRollup,closingIssuesReferences`, the label events and the record, and prints one of `merge`, `wait <why>`, `update-branch`, `blocked <why>`, `merged`, `closed`. It applies the rule `gate-self-merge.sh` applies to interactive merges, with the same check grouping (latest run per check name; `FAILURE`, `CANCELLED`, `TIMED_OUT`, `STARTUP_FAILURE`, `ERROR`, `ACTION_REQUIRED` fail; anything not completed is pending; zero checks is not green), plus five team rules:

1. `REVIEWED` counts only when its most recent `labeled` event is by a login in `ship.review_actors`. The dispatcher never applies it.
2. The verifier verdict in the record must be `PASS` or `PASS+NOTES` for the current head (or its `update-branch` child). Missing or running: `wait verifier`. `NO-WAY-TO-RUN`: `wait owner`.
3. `needs-human` on the PR or the issue: `wait owner`, logged once per head. The owner merges; the next tick sees `merged` and goes on.
4. The head must be `ship.gated_head` (the proof gate passed it; every fix attempt gets a new gated head), or a commit whose parents are exactly `gated_head` and a commit on the default branch (what `gh pr update-branch` makes). Anything else (a push after the gate) is `blocked head changed after proof gate`.
5. `mergeStateStatus` `BEHIND` gives `update-branch` once per gated head; `DIRTY` (conflict) is a pre-merge failure.

A test runs `gate-self-merge.sh` and `team_merge_verdict` over the same `gh pr view` fixtures and requires the same allow or refuse for every fixture where the team rules are satisfied, so the shared rule cannot drift. The hook itself is not edited.

`merge` runs `gh pr merge <n> -R <repo> --squash --delete-branch --match-head-commit <head>`. Failure leaves the record `pr` and logs; the second consecutive failure on the same head is `blocked`. Failing checks (including a `claude-review` finding, which is a red check) are a pre-merge failure: the PR stays open and the failure goes to the next fix attempt.

Autonomy dial: before any merge, release or deploy wait, the dispatcher reads `~/.claude/autonomy-level` (the file the guard hooks read). `less`, or a file that exists and cannot be read, means no merge and no release: records wait with `waiting: autonomy less`. Verifier passes, and rollback after a failed live check, still run: the first changes nothing, and stopping the second leaves a known-bad version live.

Engineer closing line: on a repo whose entry has `deploy`, the dispatcher's prompt tells the engineer to write `Refs #<n>`; elsewhere `Closes #<n>`. At finalisation of a `pr` result on a deploy repo, a PR whose `closingIssuesReferences` includes the issue fails the run with `PR closes the issue before it is live` (same class of contract check as Lessons). If the issue is closed anyway (the owner edited the body), shipping continues and a live failure reopens it.

## Deploy
| kind | start | done when | not done |
|---|---|---|---|
| `workflow` | nothing: the merge triggers it | a run of `deploy.workflow` with `headSha` = merge SHA concludes `success`; or it was `cancelled` and a later run on a descendant of the merge SHA concluded `success` (record `superseded_by`) | no run within `deploy_start_minutes`: `blocked deploy did not start`. `failure` or other conclusion: `blocked deploy failed <url>`. Over `deploy_minutes`: `blocked deploy timeout` |
| `release` | read the latest release tag (must be `vX.Y.Z`, record it as `last_good_tag`), bump it, `gh release create <tag> -R <repo> --target <merge sha> --generate-notes` | with `deploy.workflow`: as `workflow`, matched on the release's commit; without: the release exists | as above; a tag that is not semver or already exists: `blocked` |
| `dnw-apply` | engine repo only; see The engine repo | `dnw-apply` exit 0 on the merge commit | guard files changed: waits for the owner. Non-zero: `blocked dnw-apply failed` |

`last_good_sha` is the `headSha` of the newest successful run of the deploy workflow before the merge (or the commit of `last_good_tag`), read before the deploy starts. If it cannot be read, rollback is not possible and the record says so; the deploy still goes ahead because the merge already triggered it.

A failed deploy is not rolled back and not handed to the engineer: the previous version is normally still live, and the failure is usually the pipeline, which the engineer cannot see or touch. The owner gets `needs-human`, a comment with the run URL and a DM.

## The engine repo
Owner decision (18 Dec 2026): the engine repo (this repo, `engine_repo`) is a ship repo. Its entry is `{"merge": true, "deploy": {"kind": "dnw-apply"}}`.

- **Scope.** `team_repo_allowed` denies `engine_repo` outright today. With a ship entry for `engine_repo` whose `deploy.kind` is `dnw-apply`, that one denial is lifted: the engine repo is in scope when `allow_repos` (and `allow_topic`, when set) would admit it like any other repo. `deny_repos` and the private config repo stay absolute. Without that entry the engine repo stays out, exactly as today. The rule is one function, so the dispatcher, the librarian, the chief hook and `team-status` agree. feat-39 (unarchived) also modifies the scope requirement; when both are archived, this exception is folded into that requirement.
- **Merge.** The same gate as every ship repo: green checks on the final head, the review label from a review actor, a verifier pass for that head, and a PR labelled `needs-human` (claude-review's T2 paths, which include skills and guard hooks) waits for the owner. Pre-merge failures go to fix attempts.
- **Install.** After the merge the dispatcher fetches and asks `dnw-apply --dry-run` whether the step from the recorded applied commit to the merge commit changes any file on dnw-apply's own guard list (guard hooks, deny rules, the team files). The list stays in `dnw-apply`; the dispatcher never keeps a copy.
  - No guard file changed: the dispatcher runs `dnw-apply` on its host. Exit 0 is deployed. The live check is `dnw-doctor` exit 0 (no model pass). `dnw-apply`'s own audit line and DM behaviour are unchanged; it simply has nothing to alert on.
  - A guard file changed: the merge stands, the install does not happen. The record stays `deploying` with `waiting: owner dnw-apply`, the issue gets `needs-human` and a comment naming the changed guard files, and the owner gets a DM. The owner runs `dnw-apply` by hand, which keeps today's audit log entry and guard-change DM. On a later tick, when `dnw-apply`'s recorded applied commit is the merge commit or a descendant of it, the dispatcher runs the `dnw-doctor` check and finishes the record as usual. `needs-human` added for this wait is removed by the dispatcher when the install is seen.
  - `dnw-apply --dry-run` failing (dirty checkout, not on the default branch, cannot fast-forward) is `blocked dnw-apply failed` with its message.
- **No rollback is declared** for the engine repo, so a failed `dnw-doctor` DMs that the version is still installed and goes to the next fix attempt, as for any repo without rollback.
- **Why this is safe enough.** An engineer change to the dispatcher, the deny list or a guard hook can be merged by the dispatcher only after review, checks and an independent verifier, and still never runs on the host until the owner installs it by hand. What installs unattended is everything outside the guard list: skills, commands, docs and scripts that do not bound an agent.

## Live failure: rollback first
On a live `FAIL`:
1. **Rollback.** With `rollback.run`: substitute the placeholders, run the argv with no shell through `run_bounded`, then wait for `rollback.workflow` when set, bounded by `rollback_minutes`. The target is `last_good_*`, taken before the first deploy, so every later rollback also returns to the last verified version, never to a fix attempt's version. Without `rollback`: nothing runs and the DM says the failing version is still live. A failed rollback is `blocked rollback failed`, `needs-human`, DM, no fix attempt.
2. **Tell.** One issue comment headed `## team verify failed`: the verdict summary, steps, exit codes and a tail of at most 40 lines and 3000 bytes, redacted and neutralised. Reopen the issue if it was closed.
3. **Fix attempt**, as for a pre-merge failure, with `ship.md` (fixed facts the dispatcher writes: merged PR, merge SHA, deploy URL, rollback result) beside the failure file. The merged PR cannot take more commits, so the first attempt after a merge starts a new branch from the fetched `origin/HEAD` (which holds the merged change) and opens a new PR that says `Refs #<n>`; later attempts push to that PR's branch.

## Fix attempts
Owner decision (18 Dec 2026). One path for every failure of a change that has a PR, before or after merge, with one counter per issue.

**Triggers.** Before merge: a red check on the head (CI or a `claude-review` finding), a feat-48 proof gate failure, a role proof gate failure (feat-50 screenshots), a failed Lessons or closing-line check, a merge conflict, and a verifier `FAIL`. After merge: a live verifier `FAIL`, after the rollback. Not triggers (they go to the owner): `NO-WAY-TO-RUN`, a deploy that did not start or failed, a failed rollback, a head moved by someone else, a PR closed unmerged, an issue edited since approval.

**Counter.** `ship.attempts` lives in the run record and is incremented, with an `attempt_log` entry, in the same atomic record write that marks the attempt started, before the process is launched. So a dispatcher restart, a crash or a second tick can neither lose an attempt nor start one twice; a record read with `attempts` 3 never launches another. The cap is 3 per issue across pre- and post-merge failures.

**Attempts 1 and 2: the original engineer.** The dispatcher resumes the original engineer's own Claude session: `claude -p --resume <session_id>` in its original worktree, with the same agent, role, tools, settings and sandbox as its first run, and fixed prompt text that names the failure file and says what to do (pre-merge: fix on the PR's branch and push to the same PR; post-merge: as in Live failure). `session_id` is read from the engineer's JSON result line at finalisation and kept in the record. The failure output (failing check names and a bounded tail of the failed job log, the review finding, the proof gate's `checks.log` tail, the verifier report, the conflicting base) goes to `failure.md` in the run directory between per-run fence lines; it never appears in the prompt or an argument. The kept approved issue text is checked as on every resume (edited since: `blocked`). The original is **gone** when its worktree or run directory is missing, there is no `session_id`, or `--resume` exits without a result because the session cannot be found; then its unused attempts are skipped and the next attempt is the fresh agent. A launch that never started a session does not count as an attempt.

**Attempt 3: one fresh fix agent.** A new `claude -p` process with no `--resume`, the record's role agent (`eng` or a feat-50 role) and its normal tools and settings, in a new worktree checked out at the current PR branch (or, after a merge with no fix PR yet, a new branch from `origin/HEAD`). Its input, all fenced as untrusted data: the approved issue text, the PR diff against the default branch (capped), the failure output, and the original engineer's result notes (its result file and the PR body's `## Proof` and `## Lessons`). It does not get the original transcript, `HANDOFF.md` or `answer.md`, so it is not anchored on the first approach. It pushes to the same PR branch (or opens the post-merge fix PR) and writes a normal result file.

**Every attempt goes through every gate again.** The new head passes finalisation, the proof gate (new `gated_head`), CI and `claude-review` on the new head, and a new verifier pass, then the merge gate, deploy and live verifier as before. The verifier is never the agent that wrote the fix: it is a different agent card, started fresh for each head, in its own checkout, and the dispatcher never launches a verifier with a fix attempt's session or worktree.

**Exhausted.** A failure with `attempts` 3: before merge, `blocked fix attempts exhausted` with `needs-human`, an issue comment listing the three attempts and their triggers, the PR left open, and a DM. After a merge, the rollback of step 1 has already run; then the same, plus `ship.hold`.

**Why resume the author at all, and why stop at a fresh agent.** The original session holds the most context for a fix, so two tries there are cheapest. Two failures in a row suggest the approach itself is wrong; a fresh agent with only the diff, the failure and the notes gets one look without that anchor. After that a person decides. This replaces feat-48's rule that a proof gate failure always goes to a person, for repos with a ship entry that has `merge` `true` only; elsewhere feat-48's rule stands.

Questions and handoffs during a fix attempt work as today and do not use an attempt. The repo's ship lock stays held through attempts after a merge.

## Worktree cleanup
`--gc` today removes the worktree of a merged PR. A ship record needs its worktree until the issue is `verified` or handed to a person, so `--gc` skips records in `merged`, `deploying`, `verifying`, any record with a fix attempt in progress or a pre-merge PR still open, and records with `ship.hold`. It removes verifier checkouts of terminal records.

## Status
`team-status` lists ship records after live engineer runs and open questions, in stage order (`verifying`, `deploying`, `merged`, `pr` in ship repos), each on one line with the stage and the fields that matter: `deploying  o/app#12  runs=1 attempt=1/3 pr=<url> deploy=<run url>`. A `pr` line shows the verifier verdict (`verifier=PASS+NOTES`) and `ship.waiting` (`waiting: verifier`, `waiting: review`, `waiting: checks`, `waiting: owner`, `waiting: o/app shipping #9`, `waiting: autonomy less`), written by the tick, so status still calls neither `gh` nor `claude`. Every ship record shows `attempt=<n>/3` once an attempt has been used, and a fix attempt's engineer line shows `fix=original` or `fix=fresh`. `verified` records are listed with the last 10 finished. A held repo gets a `hold  o/app  #12 needs-human` line. `--json` carries the `ship` object unchanged, which is the data contract for `team-watch`.

## Security model
- **Who gains what.** The engineer gains nothing: its deny list, allowlist and `dontAsk` mode are unchanged; it still cannot merge, label, release or run `gh api`. The verifier is a new agent card with less than the engineer: read tools and two runner commands, no edits, no `gh`, no credentials, no MCP. Every action with an effect outside the host (merge, release, rollback, comments, close) is taken by the dispatcher's bash under the owner's `gh` login, only for repos the owner listed.
- **Authority from the owner only.** Merge, deploy kind, verify target and rollback come from the private config. Nothing a PR, issue, comment or repo file says changes them. A repo cannot add a ship key (feat-48 strict `team.json`).
- **Independence.** The verifier is a different agent in a fresh process and checkout. Its verdict is recorded by the dispatcher from the validated `structured_output` and can only be lowered by the script (receipt check), never raised; GitHub comments are never read back as verdicts.
- **Merge rule.** Same rule as the interactive merge gate (parity test), plus: review label from a review actor, a verifier PASS for this head, head bound to the commit the proof gate passed, `--match-head-commit` so a push between the check and the merge makes the merge fail, never merge `needs-human`, never merge red, branch protection required (feat-48 refuses to run in an unprotected repo, and GitHub enforces it at merge).
- **No credentials beyond `gh` in the dispatcher.** Deploy means waiting on the repo's own workflow or creating a release; rollback is a `gh` argv from the owner's config, run without a shell with validated substitutions. Nothing touches SSH keys, cloud credentials or deploy secrets; those stay in the repo's CI.
- **Read-only where it can be enforced.** Both verifier modes run reviewed scripts from the checked-out commit in a sandbox with no credentials and writes confined to the checkout, so nothing that needs the owner's authentication can be changed. Pre-merge runs a local app the skill starts; live mode cannot start anything. Without a session, `dnw-drive` blocks every non-read request to the live origin; a plain request in a reviewed `live.sh` could still write anonymously, which review guards. With a session, the verifier acts as a test account through a browser the dispatcher started; it never holds the session file or the credential.
- **Untrusted input and output.** Issue text, PR body, diff and skill text reach the verifier fenced as data. Its report reaches the engineer fenced as data, and public comments are redacted, neutralised and bounded. Nothing of it reaches a prompt or an argument.
- **Autonomy dial.** `less` stops merges and releases; verifier passes and rollback still run.
- **Alerting.** `bin/dnw-verify` and `claude/agents/verifier.md` join the `dnw-apply` alert list.

## Composition with in-flight changes
- **feat-48** (proof gate, sandbox, protection): the proof gate stays first and checks the engineer's claim with declared checks; the verifier runs only after it passes and is not a replacement. The merge gate requires `checks.status` `pass` and uses `checks.head` as `gated_head`. Both verifier modes reuse the engineer sandbox settings, the gate's environment allowlist and `allow_unsandboxed_checks`. A gate failure in a repo with a ship entry that merges is a fix-attempt trigger; elsewhere it still goes to a person.
- **feat-50** (roles): `role` in the record is kept for every fix attempt, the fresh agent included, so a designer fixes its own UI; the screenshot gate applies to every new head. The verifier is not a role: it is not routed by a `role:` label and never builds.
- **feat-51** (security auditor): its issues are never `ready`, so never shipped.
- **feat-52** (mechanic): ship and verifier failures use fixed reason prefixes (`fix attempts exhausted`, `deploy did not start`, `deploy failed`, `deploy timeout`, `live verify unavailable`, `rollback failed`, `head changed after proof gate`), so `team-mechanic repair` can cluster them.
- **feat-45/feat-37** (questions): a fix attempt is one more resume kind next to handoff and answer (the original's attempts use `--resume` of its session); `answer.md` is removed before it as before any non-answer run. The verifier's `structured_output` contract copies the chief answer's.
- **feat-41/feat-44** (receipts, drive engine): the verifier drives through `dnw-verify` and `dnw-drive`; `dnw-drive` keeps its local-only rule except the one configured live origin in dispatcher-set live mode, and live mode turns off JavaScript scenario modules.
- **feat-49** (chief no-ask): the scout files under the same `## Assumptions` rule; a verify-skill issue still needs the owner's yes.

## Chief scout
A section in `claude/agents/chief.md`, used only when the owner asks ("scout o/app", "what should we build in o/app"):
1. Read from the default branch through `gh` (never a local clone): `PLAN.md` `## Outcome` and `## Signals`, `TODO.md`, open issues and PRs, `openspec/changes/`, recent merged PRs. Rank candidates by how much they move the outcome, not by TODO order. Name one belief the repo rests on and check it against whatever signal data the chief can read.
2. Research with `WebFetch` on the candidate problems where the chief can name a source; say when it could not check.
3. Depth bar for each pick: what a field-leading practitioner would do, the rawest material, the real instrument, and what other than a model would prove it right (a check the verifier can run). State the target as a number.
4. File at most 3 issues, each with `## Assumptions`, the depth answers and an acceptance the verifier can exercise, apply `ready` (feat-49), tell the owner the picks in about four lines.
No script, no timer, no new tool; the chief's Bash guard is unchanged.

## Autobuild retirement plan
| autobuild step | team equivalent after this change | gap |
|---|---|---|
| Preconditions (OpenSpec, dial, live target known) | ship entry in config; dial read by dispatcher; repo rules in eng | none |
| 1 Scout, research, depth, pick 3 | chief scout on request | chief has `WebFetch`, no web search; signals behind an MCP are not reachable |
| 2 Worktrees, ID assignment | dispatcher worktrees | changelog IDs: concurrent engineers in one repo can pick the same `type-N` (open question) |
| 3 Build in parallel | `eng` runs up to `concurrency` | none |
| 4 Review, outside judge | claude-review CI (or reviewer comment), proof gate, independent verifier | repos without CI review never get `REVIEWED`, so never auto-merge |
| 4 Merge, rebase next PR | merge gate; one `gh pr update-branch`; conflicts go to a person | conflicting PRs are not combined automatically |
| 5 Verify live | deploy + live verifier | repos need a verify skill with `live.sh` |
| 5 Log | `daily_log` line at `verified`; lessons via librarian | memory notes per repo |

Steps: (1) land this change after feat-48; (2) the owner adds `ship` entries for two repos with verify skills that have `live.sh`; (3) run until at least five issues across those repos reach `verified` with no hand step, recording each hand step that was needed as an issue; (4) a later change (`docs-N-retire-autobuild`, a needs-human PR because it touches a skill) removes `claude/skills/autobuild/`, its README section and diagram, points the trigger phrases at the chief, and closes the unarchived `autobuild-outcome-depth` change.

## Failure modes
| Failure | Result |
|---|---|
| `gh` error or timeout on any ship poll | record unchanged, error logged, tick exits 1; never read as "merged" or "green" |
| Verifier reply malformed, timeout, crash | `NO-WAY-TO-RUN` with the reason; owner merges |
| Verifier says PASS without a passing receipt | `FAIL` (`verdict not backed by a receipt`) |
| Pre-merge failure (red CI, review finding, proof gate, verifier FAIL, conflict) | next fix attempt: original session twice, then one fresh agent; then `blocked fix attempts exhausted`, `needs-human`, DM |
| No verify skill | `NO-WAY-TO-RUN`, `needs-human`, owner merges; chief may propose a skill issue |
| PR closed without merge | `failed PR closed unmerged`, `needs-human` |
| Merge refused by GitHub | record stays `pr`; second refusal on one head is `blocked` |
| Head moved after the gate | `blocked head changed after proof gate` |
| Deploy never starts, fails, or times out | `blocked`, no rollback, no fix attempt, DM |
| Deploy cancelled but superseded by a later successful run | deployed; live verifier against the deployed commit |
| Live verify not available (no skill, no `live.sh`, no sandbox) | `blocked live verify unavailable`, no rollback, DM |
| Live FAIL, rollback declared | roll back to `last_good`, next fix attempt |
| Live FAIL, no rollback | DM "still live", next fix attempt |
| Rollback fails | `blocked rollback failed`, DM, no fix |
| Engine merge changes a guard file | merged, not installed; `waiting: owner dnw-apply`, `needs-human`, DM; finishes after the owner's `dnw-apply` |
| Original session gone (no worktree, run directory or session) | its remaining attempts skipped; fresh fix agent next |
| Dispatcher restarts mid-attempt | counter already written; the attempt is reaped or timed out, never relaunched |
| Fix attempt: issue edited since approval | `blocked`, as every resume |
| Fix attempt asks a question or hands off | normal flow, no attempt used; lock held after a merge |
| Live failure with 3 attempts used | rollback, `blocked fix attempts exhausted`, hold, DM |
| Dispatcher host down mid-deploy | next tick polls the recorded run id; nothing is redone |
| Two PRs in one repo ready at once | both verified pre-merge; oldest merges, the other waits for the lock |

## Tests
New suites with their own fixture and fake `gh` (run list, run view, release create, pr view, pr merge, update-branch, pr comment, issue close), fake `claude` (verifier envelopes: each verdict, prose, extra key, timeout), fake `dnw-verify` and fake `bwrap`: `tests/team_ship_config_test.sh`, `tests/team_ship_verifier_test.sh`, `tests/team_ship_merge_test.sh`, `tests/team_ship_deploy_test.sh`, `tests/team_ship_live_test.sh`, `tests/team_ship_fix_test.sh`, `tests/team_ship_attempts_test.sh`, `tests/team_ship_gc_test.sh`, `tests/dnw_verify_live_test.sh`; extensions to `tests/team_status_test.sh`, `tests/team_agents_test.sh` and `tests/dnw_apply_test.sh`. No suite touches the network or the real home; `tests/team_dispatch_test.sh` is not edited.

## Open questions
Settled: the verifier is its own agent card (see The verifier). Settled: `dnw-drive` may open exactly the configured live target, and pages behind a login use a test-account session the dispatcher injects (see Live browser and authentication). Settled: the engine repo ships through `dnw-apply`, guard-file changes wait for the owner's install (see The engine repo). Settled: every pre-merge failure and every live failure goes to fix attempts, 2 by the original session and 1 fresh agent, capped at 3 per issue (see Fix attempts). Still open:
1. The engine repo has no verify skill today, so every engine PR's verifier pass is `NO-WAY-TO-RUN` and waits for the owner until one exists (for example a skill that installs into a throwaway home and runs `dnw-doctor` and the suite).

Known limits (documented non-goals, see the proposal): changelog ID collisions between concurrent engineers in one repo, repos without CI review never auto-merging, release bumps limited to patch or minor, and screenshots listed by host path instead of uploaded.

# Catalogue

Everything in this repo, one line each. Click a name for its card: what it does, when it runs, how to disable it, and its source.

- Behaviour is taken from the code, not from the README.
- Paths are relative to the repo root.
- Installed paths assume `install.sh`: hooks, commands, agents and skills go to `~/.claude/`; `bin/` goes to `~/.local/bin/`.

| Page | Covers |
|---|---|
| [hooks.md](hooks.md) | 23 hooks (22 in `claude/hooks/`, 1 in a skill), plus helper scripts |
| [commands.md](commands.md) | 7 slash commands |
| [skills.md](skills.md) | 9 skills and 15 agents |
| [scripts.md](scripts.md) | 42 `bin/` entries (40 commands and 2 libraries), repo scripts, installers |
| [config.md](config.md) | CI workflows, settings example, templates |
| [install.md](install.md) | Install steps and the personal overlay |
| [team.md](team.md) | The software team: roles, labels, setup, security model |
| [operations.md](operations.md) | PR format, changelog, review rollout, secrets, tests |

## Hooks

| Hook | Purpose |
|---|---|
| [`autonomy-gate`](hooks.md#autonomy-gate) | Deny push/merge to `main`, merges by GraphQL or REST, git hook bypasses and dial writes; ask before hook writes |
| [`gate-self-merge`](hooks.md#gate-self-merge) | Allow a merge only with green checks and a `REVIEWED` that CI applied for this head or an independent review backs |
| [action guard](hooks.md#action-guard) | `guard/gh` and `guard/pre-push`: refuse an unreviewed merge and a push to `main` from the real arguments and refs, not the command text |
| [`block-secrets`](hooks.md#block-secrets) | Deny a literal credential in any tool input |
| [`openspec-autonomy`](hooks.md#openspec-autonomy) | Skip prompts for reversible commands in OpenSpec repos |
| [`protect-lint-config`](hooks.md#protect-lint-config) | Ask before lint, format or type-check config changes |
| [`worktree-guard`](hooks.md#worktree-guard) | Ask before editing or rewriting a primary checkout; deny worktree agents from a stale or off-branch base |
| [`rules-gate`](hooks.md#rules-gate) | Enforce one-file markdown rules from `rules.d/`: deny or warn on a matching command or edit |
| [`autonomy-toggle`](hooks.md#autonomy-toggle) | Flip the dial on "go less" and "go full" |
| [`claude-notify`](hooks.md#claude-notify) | Discord DM when a session needs you |
| [`session-context`](hooks.md#session-context) | Inject last daily-log entry, active todos, HANDOFF |
| [`compact-reinject`](hooks.md#compact-reinject) | Re-inject rules digest and HANDOFF after compaction |
| [`auto-ff-pull`](hooks.md#auto-ff-pull) | Fast-forward a clean checkout that is only behind |
| [`precommit-install`](hooks.md#precommit-install) | Install missing pre-commit git hooks in trusted repos |
| [`go-check`](hooks.md#go-check) | gofmt, vet and lint on the edited Go package |
| [`edit-accumulator`](hooks.md#edit-accumulator) | Record the files edited this session for `stop-gate` |
| [`stop-gate`](hooks.md#stop-gate) | Refuse to stop while the fast check fails or edited files have new tsc or ruff errors |
| [`post-pr-create`](hooks.md#post-pr-create) | Tell the session how the new PR gets reviewed |
| [`review-handback`](hooks.md#review-handback) | Refuse a malformed reviewer report up to twice, showing the line to write |
| [`flip-todo-on-merge`](hooks.md#flip-todo-on-merge) | Tick the matching TODO.md line after a merge |
| [`team-chief-context`](hooks.md#team-chief-context) | Load the team config, chief notes and issue board into a `chief` session, and create any missing team label in scope repos |
| [`team-mechanic-write-guard`](hooks.md#team-mechanic-write-guard) | Deny a mechanic write outside its role's own files, new tests and docs (build) or `bin/`, agents, docs, tests (repair), and any Bash but `openspec validate` |
| [`team-chief-write-guard`](hooks.md#team-chief-write-guard) | Deny a chief edit outside `knowledge.write_paths` and any Bash command off its short list |
| [`team-chief-after-write`](hooks.md#team-chief-after-write) | Run `knowledge.after_write` after a chief edit and surface a failure |
| [`team-context-budget`](hooks.md#team-context-budget) | Tell an unattended engineer to hand off at the context budget |

Helpers with no card of their own: [`push-guard`](hooks.md#autonomy-gate) is the command parser the guard hooks share, [`guard-log`](hooks.md#decision-log) writes the decision log and `stop-typecheck`, called by `stop-gate`, runs the edited-file check for [`stop-gate`](hooks.md#stop-gate).

## Slash commands

| Command | Purpose |
|---|---|
| [`/log`](commands.md#log) | End-of-session sync of logs, plans and handoff |
| [`/prune`](commands.md#prune) | Shrink startup context |
| [`/test`](commands.md#test) | Detect the stack and run its tests |
| [`/review-pr`](commands.md#review-pr) | Review a PR, print a severity table |
| [`/deploy`](commands.md#deploy) | Tag a release, watch it, health-check |
| [`/hc`](commands.md#hc) | Home server health check over SSH |
| [`/rollback`](commands.md#rollback) | Put a service back on its `:previous` image |

## Skills and agents

| Name | Purpose |
|---|---|
| [`autobuild`](skills.md#autobuild) | Hands-off feature loop for OpenSpec repos |
| [`backlog`](skills.md#backlog) | Cross-repo TODO and issue rollup |
| [`call`](skills.md#call) | Call recording to local transcript and notes |
| [`floor`](skills.md#floor) | Measures a lane (time, big-O, CPU, memory, disk, network, tokens, money), writes a floor ledger and hands the ranked fixes to sonnet builders |
| [`hookify`](skills.md#hookify) | Turn a correction into a `rules.d` rule file plus a test case |
| [`land`](skills.md#land) | Land one PR: final-head green and review check, merge tiers (auto, or ask the owner), separate label and pinned merge, wait, `dnw-apply` |
| [`research`](skills.md#research) | Port, migration or feature research that ends in a validated OpenSpec change |
| [`tighten`](skills.md#tighten) | Post-PR or single-file cleanup that fixes what it reviews |
| [`wanderlog`](skills.md#wanderlog) | Wanderlog trip API CLI |
| [`reviewer`](skills.md#reviewer) | Read-only review subagent, ends with a verdict |
| [`implementer`](skills.md#implementer) | Implements one task in a worktree, has a reviewer pass the diff before its first push, waits for CI and hands back once; never labels or merges |
| [`investigator`](skills.md#investigator) | Measures a lane or question, ranks what to fix, hands each fix to a foreground `implementer` batch and hands back once; never edits, labels or merges |
| [`general-purpose`](skills.md#general-purpose) | Replaces the built-in of that name with one that drops MCP tools, skills and nested agents, so a catch-all spawn starts with a small context; remove the file to get the built-in back |
| [`Explore`](skills.md#explore) | Replaces the built-in of that name with a read-only search agent on Haiku and no `CLAUDE.md`; remove the file to get the built-in back |
| [`ui-designer`](skills.md#ui-designer) | Interactive designer: sizes the job, builds UI from the repo's design files and `DESIGN.md` decisions, browser-checked at 390x844 then 1440x900 |
| [`design-reviewer`](skills.md#design-reviewer) | Reviews a running page for UX and UI against the repo's design files, never edits it, ends with a verdict |
| [`chief`](skills.md#chief) | Software team chief of staff: files issues, marks them `ready`, looks up and updates your notes |
| [`chief-answer`](skills.md#chief-answer) | Headless pass that answers or escalates one engineer question |
| [`designer`](skills.md#designer) | Headless frontend engineer for `role:design` issues: design files first, browser-verified, screenshots in the PR |
| [`eng`](skills.md#eng) | Headless engineer: one issue per run, ends with a PR |
| [`librarian`](skills.md#librarian) | Nightly curator of lessons from merged PRs |
| [`miner`](skills.md#miner) | Weekly clusterer of repeated corrections into draft issues |
| [`mechanic`](skills.md#mechanic) | Headless builder of new engineer roles and repairer of failing bots, run by `team-mechanic` |
| [`security`](skills.md#security) | Weekly read-only reviewer of one repo clone, JSON findings |

## CLI scripts (bin/)

| Script | Purpose |
|---|---|
| [`pstack-budget-statusline`](scripts.md#pstack-budget-statusline) | Plan usage in the statusline; picks a model budget tier |
| [`safe-worktree-remove`](scripts.md#safe-worktree-remove) | Remove a worktree only when nothing uses it, or sweep every worktree whose PR is merged |
| [`repo-bootstrap`](scripts.md#repo-bootstrap) | Fleet GitHub defaults, or the CI review only |
| [`review-rollout`](scripts.md#review-rollout) | Enable the CI review on many repos |
| [`review-pin-bump`](scripts.md#review-pin-bump) | Bump the claude-review pin in fleet callers by PR |
| [`dnw-doctor`](scripts.md#dnw-doctor) | Read-only drift check of the live install |
| [`dnw-guard-stats`](scripts.md#dnw-guard-stats) | Count guard deny/ask decisions by hook and rule |
| [`dnw-apply`](scripts.md#dnw-apply) | Install merged main; alert on guard changes |
| [`review-pass`](scripts.md#review-pass) | Post an independent reviewer PASS, naming the head and the reviewer id, as a head-bound commit status |
| [`review-save`](scripts.md#review-save) | Copy a PR's reviewer reports from the reviewer's own transcript into `~/.claude/verdicts`, unchanged |
| [`ci-wait`](scripts.md#ci-wait) | Block until a PR's checks finish |
| [`pr-wait-merged`](scripts.md#pr-wait-merged) | Wait until a queued PR is merged, or report it dequeued |
| [`pr-size`](scripts.md#pr-size) | Count a PR's changed lines against the 500-line code and 1000-line test limits |
| [`pr-preflight`](scripts.md#pr-preflight) | Run the builder's pre-push checks: OpenSpec change, strict validation, changelog fragment, exec bits and README entry |
| [`pr-proof`](scripts.md#pr-proof) | Run a test command and print the PR Proof block from its real counts and the head SHA |
| [`pr-push`](scripts.md#pr-push) | Restamp the PR body's Proof block with the local head, then push |
| [`token-ledger`](scripts.md#token-ledger) | Read-only $ per role, cache hit rate, expired-cache rebuild cost and $ per merged PR from local transcripts |
| [`fleet`](scripts.md#fleet) | Open PRs across many repos |
| [`fleet-digest`](scripts.md#fleet-digest) | Daily digest of merges with reverts and holds, plus a weekly random spot-check |
| [`callrec`](scripts.md#callrec) | OBS call recording from WSL |
| [`transcribe`](scripts.md#transcribe) | Local Parakeet transcription |
| [`pasteimg`](scripts.md#pasteimg) | Windows clipboard image to a WSL path |
| [`chrome-devtools-mcp-gated`](scripts.md#chrome-devtools-mcp-gated) | Chrome MCP only in UI repos |
| [`dnw-verify`](scripts.md#dnw-verify) | Run a repo's verify skill and write a receipt with kept evidence |
| [`dnw-drive`](scripts.md#dnw-drive) | Drive a real Chromium against a local app; runtime built once outside the repo by `dnw-drive setup` |
| [`team-dispatch`](scripts.md#team-dispatch) | Claim trusted `ready` issues and start headless engineers |
| [`team-librarian`](scripts.md#team-librarian) | Nightly lessons from merged PRs into the private config repo |
| [`team-miner`](scripts.md#team-miner) | Weekly repeated corrections into draft `correction` issues |
| [`team-lander`](scripts.md#team-lander) | Scheduled merge of the team repos' PRs that `land.sh` prints READY for, under its own token |
| [`team-mechanic`](scripts.md#team-mechanic) | Build a new engineer role or repair failing runs, as a PR the owner merges |
| [`team-security`](scripts.md#team-security) | Weekly read-only security audit of the fleet, public-safe reporting |
| [`team-status`](scripts.md#team-status) | Zero-token view of team runs (`--scope-json` for the scope as JSON) |
| [`team-schedule`](scripts.md#team-schedule) | Print, install or remove the dispatcher, librarian and miner timers; `next` prints the next runs as JSON |
| [`team-knowledge`](scripts.md#team-knowledge) | Look up the owner's notes for the chief: search MCP, else grep |
| [`team-lib.sh`](scripts.md#team-libsh) | Shared library the team scripts and hooks source, including `team_read_trusted` (a repo file from GitHub by sha) `team_git_trusted` (hardened host git) and `team_git_seed` (own clone per run) and `team_out_copy` (no-follow, size-capped copy-out) |
| [`team-authority.sh`](scripts.md#team-libsh) | Authority code `team-lib.sh` sources: deny rules, branch-protection check and engineer App token; owner-merge only |
| [`engraph-*` helpers](scripts.md#engraph--helpers) | enqueue, reindex-drain, relink, refresh, nightly-index, mcp-watchdog, mcp-proxy |

## Repo scripts (scripts/)

| Script | Purpose |
|---|---|
| [`claude-review-verdict.sh`](scripts.md#claude-review-verdictsh) | Review outcome in code: tier, ledger, policy, then `REVIEWED` or `needs-human` |
| [`claude-review-inputs.sh`](scripts.md#claude-review-inputssh) | Fenced PR title, body and commit messages for the reviewer |
| [`claude-review-baked-claude.sh`](scripts.md#claude-review-baked-claudesh) | The runner's baked Claude Code, when it matches the action's version and the release checksum |
| [`claude-review-collect.sh`](scripts.md#claude-review-collectsh) | Redacted findings and execution facts from the model job, never the raw log |
| [`claude-review-show.sh`](scripts.md#claude-review-showsh) | The reviewer's only command: the PR diff for changed file paths |
| [`claude-review-second-input.sh`](scripts.md#claude-review-second-inputsh) | One second-check batch's chunk ids, checked against the plan digest |
| [`claude-review-second-check.sh`](scripts.md#claude-review-second-checksh) | The second check's outcome in code: shadow comment, or `REVIEWED` or `needs-human` in enforce mode |
| [`public-safety-check.sh`](scripts.md#public-safety-checksh) | Fail on personal data in tracked files |
| [`changelog.sh`](scripts.md#changelogsh-and-changelogd) | Changelog fragments |
| [`comment-check.sh`](scripts.md#comment-checksh) | The CI comment rule, run on the pushed commit as a pre-push hook |
| [`claude-review-jq-compile.sh`](scripts.md#claude-review-jq-compilesh) | Compile every claude-review jq file and fail on a compile error, so jq 1.7.1 on the runner images keeps working |
| [`ci-push-dedupe.sh`](scripts.md#ci-push-dedupesh) | Let a push to `main` skip the tests its merge group already passed on the same commit |
| [`ci-plan.sh`](scripts.md#ci-plansh) | Plan how many macOS shards a pull request or merge group needs: none, one scoped part or two full parts; a push uses two |
| [`ci-tree-dedupe.sh`](scripts.md#ci-tree-dedupesh) | Let a merge group skip the tests when a pull request run already passed the same git tree with the full suite |
| [`ci-touched-suites.sh`](scripts.md#ci-touched-suitessh) | Pick the test suites the macOS leg of a pull request or merge group runs; a push runs them all |
| [`review-eval`](scripts.md#review-eval) | Replay and score `claude-review` on the fleet's reverted and fixed PRs, and attack its sandbox with synthetic fixtures |
| [`install.sh`](scripts.md#installsh) | macOS, Linux, WSL installer |
| [`install.ps1`](scripts.md#installps1) | Windows installer |
| [Personal overlay](install.md#personal-overlay) | Private versions of repo files |

## CI workflows

| Workflow | Purpose |
|---|---|
| [`ci`](config.md#ci) | Tests, checks and installs on every PR |
| [`pr-size`](config.md#pr-size) | Fails a PR over 500 code or 1000 test changed lines unless it carries `large-pr` |
| [`claude-review`](config.md#claude-review) | Reusable Claude review; a coded policy applies `REVIEWED` or `needs-human` |
| [`review-policy.json`](config.md#review-policyjson) | Optional per-repo risk tiers and size cap, read from the base branch |
| [`review`](config.md#review) | This repo's caller of `claude-review` |
| [`dependabot`](config.md#dependabot) | Monthly grouped updates for the SHA-pinned actions |
| [`claude-review-caller.yml`](config.md#claude-review-calleryml-example) | Caller template for other repos |

## Settings and templates

| File | Purpose |
|---|---|
| [`settings.example.json`](config.md#settingsexamplejson) | Hook wiring, permissions, statusline, sandbox |
| [`CLAUDE.md.example`](config.md#claudemdexample) | Global instructions template |
| [`$TEAM_CONFIG_DIR/config.json`](config.md#team_config_dirconfigjson) | Software team settings; template in `examples/team/` |
| [`.worktreeinclude.example`](config.md#worktreeincludeexample) | Copy gitignored files into new worktrees |
| [`skills-upstream.txt`](config.md#skills-upstreamtxt) | Third-party skills and plugin list |
| [Other files](config.md#other-files) | pre-commit, `home/`, diagrams, research notes |

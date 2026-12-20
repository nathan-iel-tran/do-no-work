# Software team

A small team of Claude roles that turns labelled GitHub issues into PRs while you are away. Tokens are spent only when there is an issue to build or a conversation to have: the decision to run is bash, `gh` and `jq`. [Back to the README](../README.md).

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/software-team-dark.svg">
  <img alt="Software team: you and the chief file issues in scope repos and add ready; a dispatcher on a 10-minute timer starts a headless eng per issue, which runs dnw-verify and opens a PR with Proof and Lessons for claude-review and merge. A run can instead ask a question, hand off at about 60 percent context, or end blocked or failed. A nightly librarian files the lessons in the private config repo and notes it in the daily log the chief loads at session start." src="diagrams/software-team.svg">
</picture>

- [Roles](#roles)
- [Labels](#labels)
- [Set it up](#set-it-up)
- [Choose the repos](#choose-the-repos)
- [Day to day](#day-to-day)
- [Knowledge](#knowledge)
- [Verify receipts](#verify-receipts)
- [Mechanic](#mechanic)
- [Checks and permissions](#checks-and-permissions)
- [Security model](#security-model)
- [Move to another host](#move-to-another-host)
- [Files](#files)

---

## Roles

| Role | Started by | Does | Idle cost |
|---|---|---|---|
| `chief` | You: `claude --agent chief` | Talks with you, reads repos from GitHub's default branch (never a local clone), files issues, marks buildable ones `ready`, groups cross-repo work under an `epic`, looks up and updates your notes. Writes no code | none |
| `chief-answer` | `team-dispatch`, when an engineer asks a question | One bounded pass with no tools that answers the question from your `chief.md`, the repo's rules and lessons, or escalates it to you | none |
| `eng` | [`team-dispatch`](scripts.md#team-dispatch) | One issue, one headless run in its own worktree, ends with a PR with a `## Proof` (a verify receipt when the repo has a verify skill) and a `## Lessons` section | none |
| `designer` | `team-dispatch`, for an issue with a trusted `role:design` label | Like `eng`, for frontend work: reads the repo's design files, uses `impeccable`, verifies in a headless browser at 390px then desktop, and opens a PR whose `## Proof` embeds before and after screenshots | none |
| `reviewer` | `team-dispatch`, only in repos with no CI review | One review comment on the new PR | none |
| `librarian` | Nightly timer ([`team-librarian`](scripts.md#team-librarian)) | Files the lessons from yesterday's merged PRs under `lessons/` in your private config repo | none |
| `mechanic` | [`team-mechanic`](scripts.md#team-mechanic), by hand or on the chief's proposal | `build`: drafts a new engineer role (agent file, registry example, OpenSpec change, tests); `repair`: diagnoses repeated run failures and fixes the engine with a failing test first. Always a PR only you merge, or a report and a DM | none |
| `miner` | By hand or a weekly timer you add ([`team-miner`](scripts.md#team-miner)) | Groups the week's corrections into classes. No tools; the script files the draft issues | none |
| `security` | By hand or a weekly timer you add ([`team-security`](scripts.md#team-security)) | Reads one repo clone with Read, Grep and Glob and returns findings as JSON. The script reports them | none |

Agent cards: [`chief`, `chief-answer`, `designer`, `eng`, `librarian`, `miner`, `mechanic`, `security`](skills.md#agents).

## Labels

| Label | Meaning | Who sets it |
|---|---|---|
| `ready` | Buildable now. The dispatcher takes the oldest first | You or the chief, as an actor listed in `label_actors` |
| `claimed:eng` | An engineer owns the issue | The dispatcher |
| `needs-human` | A run failed or is blocked; the dispatcher commented why | The dispatcher (or the chief, when it cannot answer a question) |
| `question` | An engineer asked a question the chief of staff escalated to you and is parked; the `team question` comment holds it and the chief's reason | The dispatcher; the chief removes it when you have answered |
| `role:<name>` | Run this issue with a configured [engineer role](#engineer-roles), for example `role:design`. Counts only when a `label_actors` login applied it | You or the chief, next to `ready` |
| `epic` | A parent issue with child issues; never dispatched | You or the chief |

The chief's SessionStart hook creates any of these five labels that a repo in scope lacks (once a day per repo, existing labels untouched), so the chief never has to ask you to create one. The colours and descriptions live in `team_label_spec` in `bin/team-lib.sh`; `team-dispatch` uses the same table.

The dispatcher removes `ready` when it claims an issue and never adds it back. To retry a `needs-human` issue, fix the cause, remove `needs-human` and add `ready` again. An issue labelled both `ready` and `question` is not dispatched until `question` is gone.

## Engineer roles

`eng` is the default engineer. A role is another agent file with its own tools and, optionally, its own MCP servers, chosen per issue by a `role:<name>` label. Define roles in `config.json` under `roles`:

```json
"roles": {
  "design": {
    "agent": "designer",
    "label": "role:design",
    "allowed_tools": ["Read", "Edit", "Write", "Glob", "Grep", "Skill", "mcp__chrome-devtools", "Bash(git:*)"],
    "mcp_servers": { "chrome-devtools": { "command": "npx", "args": ["-y", "chrome-devtools-mcp@1.16.0", "--headless", "--isolated"] } },
    "proof": "screenshots"
  }
}
```

- `agent` is a file in `claude/agents` (installed to `~/.claude/agents`), `label` must be `role:<name>`, `allowed_tools` defaults to `eng_allowed_tools` when omitted (an empty array is rejected), `mcp_servers` becomes `--mcp-config` plus `--strict-mcp-config` (the run sees only those servers), and `proof: "screenshots"` makes the dispatcher refuse a PR whose `## Proof` section holds no image: what counts as proof is an image GitHub renders in the Proof section (the dispatcher asks GitHub's markdown renderer, so images in code, comments or link titles do not count). The run is `blocked` and the issue gets `needs-human`; if the render call fails it is blocked with "could not render the PR body to check proof" and the next tick retries.
- An MCP server that carries GitHub write tools (merge, label, issue edit) is not covered by the deny list, which only blocks the `gh` commands; whether to give a role such a server is your call.
- The config is checked on every command. A role cannot grant `gh pr merge`, `gh pr edit`, `gh issue edit`, `gh label`, `gh api`, bare `Bash`, a Bash rule with a wildcard anywhere but one trailing `:*` or ` *`, or anything else the per-run deny list blocks (one list, `DENY_RULES` in `bin/team-lib.sh`), and the deny list still applies to every role.
- An issue with exactly one trusted role label runs that role. Two role labels or a label for a role you have not configured: no run, `needs-human` with the reason. A role label from anyone outside `label_actors` is ignored. The role is kept in the run record, so a resume uses the same agent, and `team-status` shows `role=<name>` on each run of a non-default role so the chief can report which bot is on what.
- The chief adds `role:design` beside `ready` on frontend or visual work. The dispatcher creates the label in a repo the first time it routes to it; create it yourself first (`gh label create role:design -R owner/repo`) if the chief should label before any run.

### The designer host setup

A headless `claude -p` run loads the same user-level skills, user plugins and settings as an interactive session, and the dispatcher's `--settings` file adds to them. So the designer gets its skills from the host's user config. Install on the machine that runs the timers:

1. The `impeccable` skill, the Emil Kowalski motion skills and `ui-ux-pro-max`, in `~/.claude/skills` (or as plugins enabled in `~/.claude/settings.json`). Never run `impeccable hooks on`.
2. Node with `npx`, and Chrome or Chromium. `chrome-devtools-mcp` runs headless from the role's `mcp_servers`; if it cannot find the browser, add `"--executable-path", "/path/to/chrome"` to its `args`.
3. Run `claude -p --agent designer` once by hand in a throwaway repo to check the skills and the browser load, then `team-dispatch --dry-run`.

`dontAsk` denies any tool not in `allowed_tools`, so a skill or MCP server a role should use must be listed there (`Skill`, `mcp__chrome-devtools`). The designer ends `blocked` when the browser tools are missing.

## Set it up

1. **Private config.** Copy [`examples/team/`](../examples/team) to a directory outside this repo, ideally a private git repo, and edit it:

   ```bash
   mkdir -p ~/.config/do-no-work && cp -R examples/team ~/.config/do-no-work/team
   $EDITOR ~/.config/do-no-work/team/config.json
   ```

   Every command reads `$TEAM_CONFIG_DIR` (default `${XDG_CONFIG_HOME:-$HOME/.config}/do-no-work/team`). Keys: [`config.json`](config.md#team_config_dirconfigjson). `chief.md` holds your own chief instructions; `lessons/` is the librarian's.
2. **Repo scope.** Set `allow_repos` to `owner/*` for each owner and `allow_topic` to `claude-team`, then opt repos in from GitHub: [Choose the repos](#choose-the-repos). Leave `allow_topic` out to scope by `allow_repos` alone.
3. **`label_actors`.** The GitHub logins whose `ready` label the dispatcher trusts. Put only yourself (and any bot you run on purpose). A `ready` label from anyone else is ignored.
4. **Durable auth.** Unattended runs need a long-lived token. Run `claude setup-token` by hand on the host, and expose the result as `CLAUDE_CODE_OAUTH_TOKEN` in the login-shell environment the timers use (they run `bash -lc`). Never put it in `config.json` or a repo. `gh` needs its own login on the same host.
5. **Wire the chief hook.** Merge the `SessionStart` entry for `team-chief-context.sh` from [`claude/settings.example.json`](../claude/settings.example.json) into `~/.claude/settings.json`. The context-budget hook is wired by the dispatcher per run, so it needs no entry.
6. **Check by hand.** `team-dispatch --dry-run` lists what would run and changes nothing. `team-dispatch --once owner/repo#12` runs one issue, still actor-checked.
7. **Schedule it.** `team-schedule print` shows the units; `team-schedule install` writes and enables them. On Linux with systemd run `loginctl enable-linger "$USER"` once (the script prints the hint but never runs it) so timers survive logout.

`scheduler` is `auto`, `systemd`, `launchd` or `cron`. `cron` only prints the two lines to add yourself.

## Choose the repos

A repo is in scope when `allow_repos` allows it, no `deny_repos` entry matches, and, with `allow_topic` set, it carries that GitHub topic and is not archived. `engine_repo` and the private config repo are never in scope.

Opt a repo in or out from GitHub (you need admin on it):

```bash
gh repo edit example-owner/app --add-topic claude-team
gh repo edit example-owner/app --remove-topic claude-team
```

- `team-status` ends with the repos in scope right now. The chief hook shows the same list at session start.
- **Why a topic.** Only a repo admin can set topics, so the topic says the repo's owner agreed. It can only narrow `allow_repos`, never widen it, and an issue still needs a `ready` label from a `label_actors` login before anything runs.
- **Opting out takes a few minutes.** The topic is read from GitHub search, which lags a changed topic. To stop a repo at once, add it to `deny_repos` or take `ready` off its issues.
- **Fails closed.** Each tick makes one search per owner in `owners`. If it fails (API error, timeout, malformed answer, or 1000 or more topic repos for one owner), no repo of that owner is in scope for that run, the reason is logged and the dispatcher tick exits 1. It never falls back to every repo.
- The search runs as the host's `gh` login, so a repo that login cannot see is out of scope. Forks are not searched.
- A handed-off run in a repo that lost the topic is not resumed until the topic is back, like a repo added to `deny_repos`.

## Day to day

- Talk to the chief, then `/clear` when a thread is done. The hook rebuilds its state from GitHub and your files.
- `team-status` shows running runs, handoffs, blocked and failed runs, the last 10 PRs, the last librarian night and, with `allow_topic` set, the repos in scope. It reads local files and makes one read-only `gh` search for the scope, never `claude` (`--json`, `--all`; `--json` skips the scope). `--coverage` adds [verify coverage](#verify-receipts) with more read-only `gh` lookups.
- **Questions.** An engineer that is genuinely blocked on a decision it cannot make from the repo, the issue or the epic ends its run with one question. You are not asked first: the dispatcher hands the question to the chief of staff (`chief_answers`, default true), a headless `chief-answer` pass with no tools that reads your `chief.md`, the repo's `CLAUDE.md`, its lessons, your memory index, the approved issue text and the engineer's `HANDOFF.md` as data. It answers what those settle, and the dispatcher posts `## team answer (chief)`, keeps `claimed:eng` and resumes the engineer in the same worktree, usually in the same tick, with the answer as fenced untrusted data beside `HANDOFF.md`. It escalates product, design, scope and client decisions, money, credentials, production deploys, guard hooks and review workflows, deleting data, work beyond the issue and anything it is unsure of, and so does the script for any reply that is not exactly the expected JSON, a failure or a timeout (`chief_answer_seconds`). The "When to apply ready" rules in your `chief.md` apply to it too. An escalation is the old flow: a `team question` comment ending `Chief of staff escalated this to you: <reason>`, `claimed:eng` swapped for `question`, the worktree kept. The interactive chief lists it at session start and puts it to you; answer in the thread, then relabel `ready` (the chief can do this for you). The next tick resumes the same worktree with the issue text approved at the first claim (an edit since gives `needs-human`) and the comments of `label_actors` authors written after the question. An issue gets two question rounds, chief answers and your answers together; a third goes to `needs-human`. `team-status` shows per run how many questions the chief answered and escalated and a seven day count. Set `chief_answers` to `false` to be asked every time. Questions and chief answers are public comments: keep secrets out of them.
- **Run directory.** Every file an engineer reads or writes (issue, answer, result, PR body, `HANDOFF.md`, budget marker) lives in `<team state dir>/runs/<key>.io/`, passed to `claude` with `--add-dir` and named in the prompt by absolute path. Claude Code protects `.claude/` in the project from writes in `dontAsk` mode, so nothing is placed there and nothing can reach a commit. The generated `--settings` file (deny list, budget hook) sits beside it as `runs/<key>.settings`, outside that tree, so the engineer cannot edit it. A run that failed with `no result file` before fix-43, or a pre-fix record in `handoff` or `question`, is re-run.
- A run that reaches 60% of the context window (`handoff_ratio`) commits, writes `HANDOFF.md` in the run directory and stops. The next tick resumes it in the same worktree before any new issue.
- `team-dispatch --gc` removes worktrees of closed issues and merged or closed PRs, through `safe-worktree-remove`.
- Lessons: every engineer PR ends with `## Lessons`. The librarian files the previous day's into `lessons/`, flags any not verified for `stale_after_days`, commits once and pushes. It never deletes a lesson.

## Knowledge

The chief can look things up in your notes and record what you tell it. Nothing is on until you add a `knowledge` block to the private `config.json`; [every key](config.md#team_config_dirconfigjson) is optional.

```json
"knowledge": {
  "read_paths": ["~/notes"],
  "write_paths": ["~/notes/inbox"],
  "staging_file": "~/notes/inbox/staged.md",
  "search_mcp": "notes-search",
  "after_write": "~/bin/notes-after-write"
}
```

- **No asking by default.** When a target or acceptance is unclear the chief picks the most reasonable default from the repo's patterns, your notes and `team-knowledge search`, lists each choice under `## Assumptions` in the issue body, applies `ready` and tells you the assumptions in one line. It asks first only when it cannot tell the repo from the config, or when your own `chief.md` says that class of issue needs you. The default covers only issues the chief writes itself. An issue someone else wrote still gets `ready` only after you say yes, a verify-skill issue is filed only when you agree, an escalated engineer question is yours to answer, and `ready` never goes on an `epic`.
- **Look up.** Before it asks you anything findable, the chief runs [`team-knowledge search`](scripts.md#team-knowledge). With `search_mcp` set that is your search MCP server (found by name in `~/.claude.json`, called over HTTP, so no MCP tool has to be exposed to the chief and nothing is added to `settings.json`); if it is unset, down or slow, the answer is a grep over `read_paths`, and its first line says which one answered and why. The session context says plainly whether the server answers.
- **Update.** The chief has `Edit` and `Write`, limited in code, not in prose, to `write_paths`, the `staging_file` and a scratch directory (`<state dir>/chief-scratch`, where it drafts issue bodies) by the [`team-chief-write-guard`](hooks.md#team-chief-write-guard) hook. The hook is wired in `chief.md`'s own frontmatter, so installing the agent installs the guard; the grant and the guard travel in one file, and an empty `write_paths` leaves the chief nowhere to write but the scratch directory.
- **Bash.** The same hook limits the chief's `Bash` to one plain `gh`, read-only `git`, `team-status` or `team-knowledge` command: no pipes, redirects, `;`, `&&`, expansions or other programs, and a `gh --body-file` only from the scratch directory, a write path or the staging file. So the file guard cannot be walked around with `echo >`, `sed -i`, `ln` or `gh ... --body-file ~/.ssh/key`. After each edit [`team-chief-after-write`](hooks.md#team-chief-after-write) runs `after_write` and the chief sees a failure.
- **Staged memory.** A fact whose source is email, a web page, an issue or PR comment or other untrusted text goes only to the `staging_file`, as an entry with source and date; a fact you state yourself may go straight to notes. The guard enforces where the chief can write; which fact goes where is the chief's rule, since no hook can see a fact's source. A later change will have the librarian promote staged entries with a `last_verified` date.
- **Lessons.** The session context also carries a bounded, fenced list of the librarian's current lessons (non-stale first, newest verified first), or says that none exist.
- **Limits.** The hook cannot stop the chief pasting text it has read into an issue with `--body`, and Claude Code lets a call through when a hook times out (30 seconds here, for a script that makes no network call). `read_paths` guides lookups and does not restrict `Read`. Keep the `after_write` script outside `write_paths`, or a note edit could rewrite what runs next. Notes stay in your private files; never put a secret in them.
- **Check it.** In a `claude --agent chief` session ask it to write a file outside `write_paths`: the hook reply names the rule. `team-knowledge status` shows what the chief sees.

## Verify receipts

Verification is the loop: an engineer that cannot run the app can only claim its PR works. [`dnw-verify`](scripts.md#dnw-verify) is how an engineer proves it.

- **Skill.** A repo opts in by carrying a verify skill: `.claude/skills/verify-<app>/` with a `SKILL.md` and `scripts/launch.sh`, `doctor.sh`, one or more `drive*.sh` and `cleanup.sh`, as pstack's `create-verification-skill` generates them. The skill writes its proof under `.verify-evidence/`; a run that leaves nothing there fails. This repo does not generate or maintain skills.
- **Receipt.** Before it writes the result `pr`, and after its last commit, the engineer runs `dnw-verify --check`. With a skill it runs `dnw-verify --feature "<summary>"`: the runner moves earlier evidence aside, launches the app, runs the doctor and the drives, copies what is in `.verify-evidence/` out before cleanup runs, cleans up, and writes `.claude/team/verify/<timestamp>.json` with the feature, the commit, each step's exit code, the evidence paths and the overall exit. The engineer pastes the printed summary and the evidence paths under the PR's `## Proof`. A failure is fixed or ends the run `blocked`; a repo with no skill gets a `## Proof` that says so.
- **Failures are loud.** A step that is missing, fails, times out or did not run fails the run, and so does a run with no evidence; nothing is skipped silently.
- **Not a sandbox.** The default `--allowedTools` list holds `Bash(dnw-verify:*)` and no rule that names a skill script, but the engineer can still author or edit verify scripts and run them through `dnw-verify`. That is the same trust the allowlist already gives `make`, `npm` and `./tests/*`: code in the repo it is building. `dnw-verify` is not a sandbox: it is a runner and a record.
- **Coverage.** `team-status --coverage` lists each in-scope repo as `with`, `without` or `unknown` verify skill (one `gh api` contents lookup per repo; an API error is `unknown`, never a guess). The chief hook shows the repos without one under `verify coverage` as candidate issues; the chief mentions them to you and files one only when you agree.
- **Limits.** A receipt proves what the repo's own verify scripts prove, and the engineer's PR can edit them. A review rule that requires a receipt on behaviour changes is a separate follow-up.

## Checks and permissions

An engineer runs with `--permission-mode dontAsk` and an explicit `--allowedTools` list: a command that is not on the list is denied at once and the run never waits on a prompt. A repo whose checks need `pnpm`, `cargo`, `docker compose` or `golangci-lint` declares them, so the engineer can run exactly those and the dispatcher knows what "done" means.

- **Declare.** Commit `.claude/team.json` to the repo's default branch (examples for [Go](../examples/team/team-json/go.json), [Node](../examples/team/team-json/node.json) and [Python](../examples/team/team-json/python.json)):

  ```json
  {
    "checks": [
      {"name": "test", "run": "go test ./..."},
      {"name": "lint", "run": "golangci-lint run", "timeout": 600}
    ],
    "allow": ["Bash(docker compose:*)"]
  }
  ```

  `checks` are the repo's definition of done: up to 12, each a name (`a-z`, digits, `_`, `-`) and a one-line command, with an optional `timeout` in seconds (1 to 3600, default 900). `allow` is up to 40 extra `Bash(...)` rules. `env` is up to 20 environment variable names the engineer should receive from the dispatcher's environment (see Environment below).
- **What the engineer gets.** The default list, plus your `allow` rules, plus one rule per command of every check, derived from its first words (`go test ./...` gives `Bash(go test:*)`, `golangci-lint run` gives `Bash(golangci-lint run:*)`, `cd web && npm test` gives `Bash(npm test:*)` and nothing for the `cd`). With `eng_allowed_tools` set, that list replaces the default one and the repo's rules are added to it. When the repo has a `.pre-commit-config.yaml` the dispatcher runs `pre-commit install` in the new worktree (a missing `pre-commit` or a failed install fails the run before any model call) and allows `Bash(pre-commit:*)`.
- **Read from GitHub, never from local state.** The engineer has `git` and can run arbitrary code, so every ref, `git replace` object, git config entry and state file it can reach is treated as hostile. At the start of each run and resume the dispatcher asks GitHub for the default branch and its head sha (`gh api repos/<repo>` and `repos/<repo>/commits/heads/<branch>`, a qualified ref so a tag of the same name is never read), fetches that sha by the URL `gh repo view` reports, checks the commit it fetched is the one it asked for, reads `.claude/team.json` and `.pre-commit-config.yaml` with `gh api repos/<repo>/contents/<path>?ref=<sha>`, and bases new worktrees on that sha. A 404 for the file means no file; any other error fails the run with the reason. The fetch needs git to authenticate to the URL `gh repo view` gives, so run `gh auth setup-git` once on the host; without it the fetch fails with a reason instead of prompting. Before each use the dispatcher also refuses a clone whose local git config holds any key outside a short allowlist (the `core` keys git writes itself, `remote.origin.url`, the default `remote.origin.fetch`, `branch.*.remote` and `branch.*.merge`), any include, a non-empty `objects/info/alternates` or an `info/grafts` file. The same check runs again immediately before the fetch and before `git worktree add`, and before gc removes a worktree, which is then left alone with a logged reason. A fork remote (`remote.upstream.*`) and `extensions.relativeWorktrees` are refused too. This narrows planting; a second engineer working at the same moment can still write to the shared clone between a check and the next git command, which `feat-56` group 3 (own clone per run, PR #109) closes. An engineer that edits the file, moves `origin/HEAD`, runs `git replace`, repoints `origin` or edits the state directory widens nothing. A change reaches the next run once a person merges it.
- **Strict, an allowlist.** An invalid file fails the run with `invalid .claude/team.json: <problem>` in the `needs-human` comment, and is never ignored. Unknown keys, over-long or multi-line commands, a check named `comments`, a `*` anywhere but at the very end of a rule (`:*` or a space and `*`: `Bash(c*:*)` and `Bash(bash tests/*)` are refused), and a rule that overlaps a deny rule are refused. Every command of a check, and every `allow` rule, must start with one of these, and anything else is refused:
  - a script path from the repo root (`scripts/check.sh`, `./check.sh`: no `..`, no leading `/`) that is a regular file on the default branch, run directly;
  - `bash`, `sh`, `zsh`, `dash`, `python`, `python3`, `node`, `ruby` or `perl` followed by such a script path, with no word after it that starts with `-` or `+` (never `-c`, `-e`, `-m`, `--eval` or `+x`);
  - `pytest`, `ruff`, `mypy`, `black`, `flake8`, `isort`, `pyright`, `eslint`, `tsc`, `jest`, `vitest`, `shellcheck`, `golangci-lint`, `gofmt`, `openspec` (any arguments), `prettier --check`;
  - `go` (`test`, `build`, `vet`, `fmt`), `cargo` (`test`, `build`, `check`, `clippy`, `fmt`, `doc`), `npm`, `pnpm` and `yarn` (`test`, `ci`, `install`, `run <script>`), `make <target>` (a plain target; no `-f`, `--eval`, `-E` or variable assignment), `uv run` followed by one of the runners above;
  - `cd <directory>` inside the repo, in a check only. A script path after a `cd` is refused (it would be checked from the repo root but run from the directory `cd` entered): run the script before the `cd` or let it change directory itself.
  Chains are split on `&&`, `||`, `;`, `|` and `&`, and every part must pass. A check that cannot be turned into a rule (`$(...)`, backticks, subshells, a variable assignment in front) is refused: move it into a script and declare the script. The cost: no `python -m pytest`, `bash -c`, `npx`, `pnpm lint` (write `pnpm run lint`), `uv sync`, `env X=1 make test`, `time`, `tee`, `echo` or `find` in a check or rule. Add the script to the repo instead, or name the tool. Extending the list is a change to `bin/team-lib.sh`. No file means the default list, and the run says `no declared checks`.
- **Environment.** The engineer starts under `env -i` with an allowlist, not the dispatcher's whole environment: `PATH`, the locale variables, `TERM`, `TMPDIR`, `TZ`, `USER`, `LOGNAME`, `SHELL`, the real `HOME`, `CLAUDE_*` (the OAuth token from `claude setup-token` is one), `ANTHROPIC_API_KEY`, `ANTHROPIC_BASE_URL`, `DNW_*`, `XDG_*`, `TEAM_CONFIG_DIR` and `TEAM_STATE_DIR`. `AWS_*`, `NPM_TOKEN`, `SSH_AUTH_SOCK`, `GH_TOKEN` and the rest do not reach it. The engineer's `gh` must therefore authenticate from its own config file under `HOME` (`gh auth login`); a host that uses `GH_TOKEN` or an `ssh` git remote lists the name in the config key `eng_env` (exact names, or a prefix with a trailing `*`; the owner's config is trusted). A repo adds a name through `env` in `.claude/team.json`, validated: no name with `TOKEN`, `SECRET`, `KEY`, `PASSWORD`, `PASSWD` or `CREDENTIAL`, none starting `AWS_`, `SSH_`, `GH_`, `GITHUB_`, `ANTHROPIC_`, `CLAUDE`, `GIT_`, `LD_`, `DYLD_`, `BASH_` or `NPM_CONFIG_`, and not `HOME`, `PATH` or the other shell variables. The pattern over-matches (`MONKEY` is refused); ask the owner for `eng_env` instead. A repo only names a variable: its value comes from the dispatcher's environment, and a name the dispatcher does not have stays unset. This hides secrets held in variables. It is not isolation: the engineer runs as you and can still read `~/.config`, `~/.ssh` and `~/.claude` by path.
- **Hooks always run.** Your user-level hooks (autonomy dial, push guard, merge gate, secrets) load in every engineer run: the dispatcher never passes `--bare` or `--setting-sources`, and `--settings` adds the per-run file on top of the user file instead of replacing it ([Claude Code settings](https://code.claude.com/docs/en/settings#settings-precedence)). Git hooks run on every commit, `--no-verify` is forbidden in the prompt, and the per-run deny list is defence in depth: it blocks `git replace` and every git global option as a class (`Bash(git -*)`: `-C`, `-c`, `-P`, `--no-pager`, `--git-dir`, `--literal-pathspecs`...), so none can sit in front of `push` or `commit`; `--no-verify` and any abbreviation git accepts (`--no-v*`) in any git command, and `-n` in a `git commit`; and for `git push` any `refs/heads/` or `heads/` ref, `main` or `master` as a word or after `:` or `+`, `--force` and `-f`, and the abbreviations of `--mirror`, `--branches` and `--all`. The patterns use the mid-pattern `*` that [Claude Code's rule syntax](https://code.claude.com/docs/en/permissions#wildcard-patterns) allows, and deny rules apply to every part of a compound command. The docs say a Bash rule is not a security boundary, and a list of strings loses to the next spelling (a short flag cluster such as `git commit -an`, quoting, a script that pushes): the control for the default branch is GitHub, see the next bullet, and the proof gate's pre-commit re-run catches a skipped hook. It also blocks `git config` and `git -c`, because a planted `core.fsmonitor`, `core.hooksPath`, `core.sshCommand`, a repointed `remote.origin.url`, `pushurl` or `fetch`, filter, `textconv`, credential helper or `include` entry in a repo's git config makes a later `git status` or `git fetch` run a program. Every git call the dispatcher makes on a clone or worktree overrides the first three on the command line and runs with `GIT_NO_REPLACE_OBJECTS=1`, and before every run, resume and proof gate it refuses a clone whose local git config holds any of those entries, a remote `pushurl` or another remote's `url`, with the entries named (only the clone's own `remote.origin.url` and default fetch refspec are expected, and neither is used). Nothing is recorded in the state directory: a baseline file would be one more thing the engineer can rewrite. A file left by an earlier version at `gitcfg/<owner>__<repo>` is ignored and can be deleted.
- **The default branch must be protected.** Before it starts or resumes a run in a repo the dispatcher asks GitHub (`gh api repos/<repo>/rules/branches/<default>`, then `repos/<repo>/branches/<default>/protection` when the rulesets leave a gap) whether the default branch is protected against direct pushes (a `pull_request` or `update` rule, or required reviews; push restrictions alone do not count, because an owner can list themselves), force pushes (`non_fast_forward`, or force pushes disallowed) and deletion (`deletion`, or deletions disallowed). Classic branch protection counts only when it applies to administrators, because the dispatcher runs as you. Anything missing, or an API error, fails the run with the missing protections named and `needs-human`: a repo that is not protected is not dispatched to. Ruleset bypass lists are not readable this way and are not checked: keep yourself off them. The check runs at start and at resume only. An engineer runs with your `gh` credentials, so one that can reach the GitHub API by another route could remove a ruleset mid-run and push; nothing re-checks until the next resume (re-checking at finalise is a TODO). The deny list above does not replace this, and the check names the repo's real default branch, not just `main` or `master`.
- **Why `dontAsk` and not `auto`.** Auto mode drops broad allow rules such as package-manager runs, asks a classifier model about each command (so a command can pass today and be blocked tomorrow), pauses after repeated blocks and needs a supported model ([Permission modes](https://code.claude.com/docs/en/permission-modes)). `bypassPermissions` switches the deny list off. Neither is used.
- **Denied commands are visible.** The dispatcher reads `permission_denials` from the run's JSON result and keeps the denied tool and command (never file content) in the run record. `team-status` shows `denied=N` and a `denied` line per run. When a run ends `blocked` or `failed` with denials, the `needs-human` comment names the denied commands and the exact rules to add to the `allow` array of `.claude/team.json`. Open a PR on the repo with them. The dispatcher never adds a rule itself.
- **Not a sandbox.** `allow` rules and check commands run code from the repo being built, the trust `make`, `npm` and `go` already have. The file is reviewed in the repo's own PR flow, which is the control.

## Correction miner

A correction that happens twice should become a check that fails on the real past instance. [`team-miner`](scripts.md#team-miner) finds the second occurrence for you, weekly, and files it as a draft for `/correct`.

1. **Collect, no model.** Over the last 7 days: turns in your Claude Code transcripts where you corrected or redirected an agent, and rejected tool calls (each with transcript file and line); your PR review comments and `claude-review` blocking findings in allowed repos; reverted PRs and PRs fixed within 14 days (`review-eval mine`); repeated `blocked` and `failed` run reasons.
2. **Cluster, one headless run.** `claude -p --agent miner` gets the collected text on stdin as fenced untrusted data, with no tools, and replies with one JSON object of classes. The script validates the schema; an invalid reply fails the run and files nothing.
3. **File drafts.** A class with at least 2 distinct source events (not 2 lines of one session or comment) becomes one issue in the relevant repo (or `engine_repo` when it is cross-cutting) labelled `correction` and `draft`, never `ready`. The body is built by the script: the correction, the real instances, the proposed fix level (architecture, types, lint, test, prose) and a concrete check. A class that matches an open `correction` issue gets a comment with the new instances instead. One-offs are dropped and logged.
4. **You decide.** Read the draft, run pstack `/correct` on it, and label it `ready` yourself. The miner feeds `/correct` and `/reflect`; it does not replace them.

Privacy: issues quote the minimal excerpt only and cite transcripts by file name and line, never by path. A class with any private instance (transcripts, private repos) never goes to a public repo, and a draft bound for one (the engine repo is public) runs through `scripts/public-safety-check.sh` first; on either it goes to the private config repo's issues, or, when that repo is not listed as private, is kept under `$TEAM_STATE_DIR/miner/withheld/` and logged. Nothing personal is filed publicly.

Run `team-miner --dry-run` to see the candidate counts and trust numbers without a model call. Settings live in the optional [`miner.json`](config.md#minerjson).

## Mechanic

The `mechanic` builds bots and repairs them. Both modes run `claude -p --agent mechanic` in a fresh worktree of the engine repo, are checked as code, and end in a PR only you merge: guard-level work is never self-merged. The script labels the PR `needs-human` itself when it opens it (and fails the run if it cannot), so the review and merge automation skips it, and the body says only you merge it.

**Build.** [`team-mechanic build [--detach] '<description>'`](scripts.md#team-mechanic) drafts `claude/agents/<role>.md` modelled on `eng.md`, a `roles` registry example under `examples/team/roles/`, an OpenSpec change and tests, with the fewest tools that work and a `## Grants` section in the PR body justifying each one. The script checks that the draft only adds the role's own files (`claude/agents/<role>.md`, `examples/team/roles/<role>.json`, `openspec/changes/feat-<role>-role/`) and new files under `tests/` and `docs/`, that the registry entry passes the same role checks `config.json` gets (the [engineer roles](#engineer-roles) rules, one definition in `bin/team-lib.sh`), that it brings no `mcp_servers` and no tool beyond `eng`'s (the agent file's `tools:` included; add those by hand after review), that the OpenSpec change validates and that the full suite passes. A description asking for merge, label, issue or PR edits, `gh api`, force-push, guard hooks or settings is refused with the reason and no worktree, run or PR.

**Repair.** `team-mechanic repair [--detach] [--recent | <run key>]` groups the recent `failed` and `blocked` runs by reason; a reason seen in two or more runs is a class, and the largest is repaired (a named run is repaired even alone). The mechanic reads the run records, the tail of their logs and the dispatcher journal (skipped when `journalctl` is absent) as fenced untrusted data, writes a root-cause note, and then:
- the cause is in the engine's code or agent files: a failing test first, then the fix, then a PR. The script commits the test alone, runs it on the parent commit to see it fail and on the fix to see it pass, and runs the suite; every model-written test runs in a sandbox with no network, no credentials, no host services (`/run` is empty on Linux; on macOS `(deny default)` with no `mach-lookup`, so `launchctl`, `open` and `osascript` do nothing) and writes only inside the worktree and a private temp dir, except its `.git` file, which stays read-only; a fix that edits `claude/agents/mechanic.md`, `bin/team-mechanic` or `bin/team-lib.sh` is reported as an outside cause instead of a PR; before every host `git` call the script checks that the gitfile and git config are unchanged and refuses the run otherwise. Without a sandbox none runs and the PR body says so.
- the cause is outside the repo (your config, a missing tool, credentials, host state), or needs a guard hook, `.github/` or a settings file: no PR; the diagnosis goes to `$TEAM_STATE_DIR/mechanic/reports/` and you get a DM.

The [`team-mechanic-write-guard`](hooks.md#team-mechanic-write-guard) hook enforces the write scope: build may write `claude/agents/<role>.md`, `examples/team/roles/<role>.json`, `openspec/changes/feat-<role>-role/` and new files under `tests/` and `docs/`; repair `bin/`, `claude/agents/`, `docs/`, `tests/`, `openspec/changes/`, `changelog.d/` and `TODO.md`. Neither can write `claude/hooks/`, `.github/`, settings files or your private config, and Bash is limited to `openspec validate`; the script runs the tests.

**The chief.** When you ask for a new kind of bot, or the same work keeps needing a role that does not exist, the chief proposes it and, on your yes, runs `team-mechanic build --detach '<description>'`; when runs keep failing it may propose `team-mechanic repair --detach`. These two forms are the only ones its Bash guard allows. They start in the background and return at once; you get a DM with the PR link or the failure. One run at a time: `$TEAM_STATE_DIR/mechanic/lock/` holds the pid, and the leftovers of a killed run are never reused (the next run exits 3 and says how to clean up). Nothing runs the mechanic on its own.

## Security auditor

Reviews are per PR; nothing looks at a whole repo. [`team-security`](scripts.md#team-security) is a weekly, read-only audit of every in-scope repo (same scope as the dispatcher and miner: allow and deny lists, the `claude-team` topic, never the engine or the private config repo). Run it by hand or from a timer you add.

1. **Clone, read-only.** A shallow clone of the default branch into a scratch directory; the head SHA is recorded. Anything the repo names `.gitleaksignore` or `.semgrepignore` is neutralised by type (a file, symlink or FIFO is removed, a directory is renamed to `<name>.dir`, or `<name>.dir.N` for the first free N, and still scanned with findings reported under its original path) and listed under `notes` in the run record, so a repo cannot stop or mute its own audit.
2. **Scanners, no tokens.** `gitleaks` on the tree and on bounded history, `osv-scanner` on lockfiles, `semgrep` only with a local ruleset in `security.semgrep_rules` (never `--config auto`, which fetches rules). A scanner that is not installed is listed as `not installed` in the run report, the record and `team-status`; it never fails the run. An installed scanner that errors does.
3. **One fenced model pass.** `claude -p --agent security` with only Read, Grep and Glob, no shell, no network, strict MCP, `dontAsk`, cwd at the clone. The repo is untrusted data; its `.claude`, `CLAUDE.md` and `.mcp.json` are renamed first so they are read as data and never loaded. The pass runs on a scratch copy with no `.git` or symlinks, loading no settings source at all (`--setting-sources ""`: the owner's user settings, which allow bare Read, never merge in; the agent comes from `--agents`, built from the installed `security.md`), with only the settings file the script writes (hooks disabled, `blockReadsOutsideWorkingDirectories`, a deny list for the home directory and system paths) and `dontAsk` refusing anything not allowed, so a scanned repo cannot run code or make the model read host files outside the copy. The scanners run on the clone after its `.gitleaksignore` and `.semgrepignore` files are deleted (semgrep also runs with `--disable-nosem --no-git-ignore`, osv-scanner and gitleaks with trusted configs), so a repo cannot mute them. The reply is one JSON object of findings (`id`, `severity`, `cwe`, `file`, `line`, `title`, `evidence`, `fix_level`, `fix`) that the script validates strictly; a malformed reply is a reported error for that repo, never silently dropped.
4. **Dedupe.** Each finding gets a fingerprint (repo, rule or CWE, file, normalised title) and is reported once, against `$TEAM_STATE_DIR/security/ledger.json` and the open `security` issues.
5. **Report, by visibility.** A **public** repo never gets an issue, comment or advisory: findings go to `security/<date>.md` in the private config repo (path from `security.report_dir`; you commit it) and you get a one-line DM with counts only. If the config repo is not listed private they stay in `$TEAM_STATE_DIR/security/withheld/` and the DM says so. A **private** repo gets one issue per finding class (repo and CWE) labelled `security`, never `ready`, quoting the evidence and the fix level. High or critical always DMs.

Secret values are never quoted anywhere (gitleaks runs with `--redact`). You decide what to fix and label it `ready` yourself. Install the scanners you want: `gitleaks`, `osv-scanner`, `semgrep`. `team-status` shows the last run, findings by severity and the scanners missing; `team-security --dry-run` lists what would be audited. `team-security [--detach] <owner/repo>` audits one repo; the chief runs `team-security --detach <owner/repo>` when you ask for a security check, tells you it started and later reads the `security` line of `team-status`, never relaying finding details for a public repo.

## Security model

Anyone can open an issue or add text to one in a public repo, so label presence is never trusted.

- **Label actor.** Before every dispatch the dispatcher reads the issue's events and requires that the most recent `ready` label was applied by a login in `label_actors`. No event, another actor or an API error skips the issue.
- **Approval is bound to the text.** An issue whose body was edited, or whose title was renamed, at or after that `ready` label is skipped, so an author cannot swap the text after you approved it. An edit time the dispatcher cannot read also skips it. Label `ready` again to approve the new text. The engineer receives the text that was checked, not a later copy. A handed-off run resumes from that same kept text; if the issue was edited in the meantime, the resume is skipped, the issue gets `needs-human` and a comment says why, and a fresh `ready` from an allowed actor starts it over.
- **Untrusted text.** Issue text and PR diffs reach a model only as a file between per-run random fence lines, with a fixed preamble saying it is data. The prompt itself never carries issue text. A body that contains the fence fails the run.
- **Chief answers.** The pass has no tools and no MCP servers; it can read nothing but its input and change nothing. The dispatcher acts only on the envelope's `structured_output` when it is exactly `{"decision","answer","reason"}`, with a bounded, non-empty answer (the envelope's `result` text is never read), so text in an issue or question that tells it to approve or answer changes nothing. Questions about credentials, production, deleting data, guard hooks, review workflows and money are escalated before the model runs. The answer reaches the engineer from the dispatcher's own record (the posted comment's id is kept beside it), never from a read of GitHub, so no comment, whatever its header or author, can pose as a chief answer. The bot and you share one `gh` login, which is why an author check could not tell them apart. The answer and the escalation reason are public comments and the pass sees your private notes. The dispatcher puts a zero width space after every `@` mention, `#n` reference, `://`, `www.`, markdown link and `<` in the posted comment, so nothing pings, cross-links, closes or fetches; the engineer receives the answer unchanged, as fenced data, so code it copies stays exact. On a repo that is not private (or whose visibility it cannot read) it escalates instead of posting an answer that copies 40 characters, or a whole line, of `chief.md` or your memory index. A paraphrase passes, so turn `chief_answers` off if your notes must never be paraphrased on a public repo. If the answer is posted but the dispatcher cannot record it, the run goes to `needs-human` and the comment names the posted URL.
- **Answers.** Only a comment by a `label_actors` author after the question reaches the engineer, only after a `label_actors` author applied `ready`, and only inside fence lines as data. The question comment is found by its recorded id, so a lookalike `team question` comment from anyone else moves nothing. The question text is posted from a file as plain text and never reaches a shell. A resume after a question reuses the issue text approved at the first claim, so an edit made while the issue waited never reaches the engineer; the answer comment is the only way to add to it.
- **No label or merge power.** The engineer's settings deny `gh pr merge`, `gh issue edit`, `gh pr edit`, `gh label`, `gh api` and force pushes, and runs under `--permission-mode dontAsk` with an explicit tool allowlist. A denied tool ends the run as `blocked` instead of hanging. Engineers cannot edit labels or merge; only the dispatcher and you can.
- **Trusted reads.** The `CLAUDE.md` given to the chief-answer pass is read from GitHub at the default branch's sha by `team_read_trusted`, never from the local clone, so an engineer that moves `origin/HEAD` or adds a `refs/replace` object in the shared clone cannot change it. A GitHub error escalates the question instead of falling back to the clone. `team_git_trusted` (hardened git with a local-config allowlist) and `team_git_seed` (a fresh clone per run from the host cache) and `team_out_copy` (a size-capped, no-follow copy of one `/out` file) are in `team-lib.sh` for the next groups; no run uses them yet.
- **Protected default branch.** The deny list is defence in depth, not the boundary. A repo is dispatched to only when GitHub itself blocks direct pushes, force pushes and deletion on its default branch (rulesets or branch protection that applies to administrators), checked at every start and resume with `gh api` and failing closed on any API error; see [Checks and permissions](#checks-and-permissions).
- **Your guards still apply.** The autonomy dial, push guard, merge gate and secrets hooks load in headless runs, so "go less" also stops engineers from pushing.
- **Repo scope.** `allow_repos` is an allowlist. `engine_repo`, every `deny_repos` entry and the private config repo are never dispatched, whatever `allow_repos` says. With `allow_topic` the topic only narrows that list, and only repo admins can set topics, which is why a topic is a safe way to opt in. One shared function decides scope for the dispatcher, the librarian, the chief hook and `team-status`, and a failed topic search leaves the owner's repos out rather than in.
- **Chief writes.** The chief's `Edit` and `Write` are denied outside `knowledge.write_paths`, the staging file and the scratch directory, after symlinks and `..` are resolved, and never reach `~/.claude`, the team `config.json` or a `.git` directory (any letter case). Its `Bash` is limited to a short command list. Any hook failure denies.
- **Guard files.** [`dnw-apply`](scripts.md#dnw-apply) DMs you when `bin/team-dispatch`, `bin/team-lib.sh`, `claude/agents/eng.md`, `claude/agents/chief.md` or either `team-chief-*write` hook change.
- **Private config stays private.** Nothing personal lives in this repo; `examples/team/` holds placeholders.

## Move to another host

Copy the config directory, install this repo, run `claude setup-token` there and `team-schedule install`. Only `scheduler` in `config.json` needs to change (or stay `auto`). No script reads the OS for anything else. Do not run two hosts against the same GitHub account at once: claims are per host.

## Files

| Path | What |
|---|---|
| [`bin/team-dispatch`](../bin/team-dispatch), [`team-librarian`](../bin/team-librarian), [`team-miner`](../bin/team-miner), [`team-status`](../bin/team-status), [`team-schedule`](../bin/team-schedule) | The five commands, [cards](scripts.md#team-dispatch) |
| [`bin/dnw-verify`](../bin/dnw-verify) | The verify runner an engineer calls, [card](scripts.md#dnw-verify) |
| [`bin/team-mechanic`](../bin/team-mechanic), [`claude/hooks/team-mechanic-write-guard.sh`](../claude/hooks/team-mechanic-write-guard.sh) | The mechanic command and its write guard, [cards](scripts.md#team-mechanic) |
| [`examples/team/team-json/`](../examples/team/team-json) | `.claude/team.json` examples for a Go, a Node and a Python repo |
| [`bin/team-lib.sh`](../bin/team-lib.sh) | Shared library they source |
| [`claude/hooks/team-chief-context.sh`](../claude/hooks/team-chief-context.sh), [`team-context-budget.sh`](../claude/hooks/team-context-budget.sh) | The context hooks, [cards](hooks.md#team-chief-context) |
| [`claude/hooks/team-chief-write-guard.sh`](../claude/hooks/team-chief-write-guard.sh), [`team-chief-after-write.sh`](../claude/hooks/team-chief-after-write.sh), [`bin/team-knowledge`](../bin/team-knowledge) | The chief's write scope, after-write command and lookup, [cards](hooks.md#team-chief-write-guard) |
| [`claude/agents/`](../claude/agents) | `chief`, `chief-answer`, `eng`, `librarian`, `miner`, `mechanic` |
| [`examples/team/`](../examples/team) | Config, chief and lessons templates |
| `openspec/specs/software-team/` | Contract: [spec](../openspec/specs/software-team/spec.md) and the archived [design](../openspec/changes/archive/2026-12-16-feat-36-software-team/design.md) |
| `openspec/changes/archive/2026-12-16-feat-37-team-question/` | The question status: archived [design](../openspec/changes/archive/2026-12-16-feat-37-team-question/design.md) (requirements now in the live spec) |
| `openspec/changes/feat-45-chief-answers/` | The chief answer pass: [design](../openspec/changes/feat-45-chief-answers/design.md) and spec delta |
| `openspec/changes/feat-39-team-topic-scope/` | The topic scope: [design](../openspec/changes/feat-39-team-topic-scope/design.md) and spec delta |
| `$TEAM_STATE_DIR` | Runs, logs, worktrees, clone cache: default `${XDG_STATE_HOME:-$HOME/.local/state}/do-no-work/team` |

## Why
The chief talks to the owner and files issues, but it starts with only `chief.md`, a memory index pointer and today's daily log. It cannot search the owner's notes, cannot record what the owner tells it, and it never sees the lessons the librarian files. The owner has to repeat facts the notes already hold, and an engineer's `question` issue waits for an answer the notes may settle. This change gives the chief the owner's knowledge to look up and a narrow, enforced way to update it.

## What Changes
- **Config** (`bin/team-lib.sh`, `examples/team/config.json`): an optional `knowledge` object: `read_paths`, `write_paths`, `staging_file`, `search_mcp`, `after_write`. Validated with the rest of the config; `~/` expanded; defaults are empty, so nothing changes until the owner sets it.
- **Write scope in code** (`claude/hooks/team-chief-write-guard.sh`, new): a PreToolUse hook that denies `Edit`, `Write`, `MultiEdit` and `NotebookEdit` unless the target, after resolving `..` and symlinks, is inside `write_paths` (or is the `staging_file`). Any error denies. The chief agent file wires it in its own frontmatter, so the grant of `Edit` and `Write` and the guard are one file and nothing needs adding to `settings.json`.
- **Command allowlist** (same guard hook): the chief's `Bash` is limited to one plain `gh` (issue and PR reads and writes, `search issues`), read-only `git`, `team-status` or `team-knowledge` command, with no pipes, redirects or expansions; a body file must sit in the scratch directory, a write path or the staging file. Without this the file-tool guard could be walked around with `echo >`, `sed -i`, `ln` or `--body-file ~/.ssh/...`.
- **After-write** (`claude/hooks/team-chief-after-write.sh`, new): a PostToolUse hook that runs `after_write` with `bash -c` after each successful chief edit, edited path as `$1`, and reports a failure to the chief.
- **Search helper** (`team_knowledge_search` in `bin/team-lib.sh`, `bin/team-knowledge`): top-k snippets, bounded, from the search MCP server's HTTP endpoint (looked up by name in the owner's Claude MCP config), else a labelled `grep` over `read_paths`. Never silently empty.
- **Chief** (`claude/agents/chief.md`, `claude/hooks/team-chief-context.sh`): tools gain `Edit` and `Write`; the body says when to search, how to update, that anything from email, web pages or issue and PR text goes only to the staging file with its source and date, and that secrets, credentials and email are out. The SessionStart context gains a `knowledge` section (sources, whether the search server answers) and a bounded, fenced `lessons` section.
- **Docs and tests**: `docs/team.md`, `docs/config.md`, `docs/hooks.md`, `docs/scripts.md`, `docs/skills.md`, `docs/REFERENCE.md`; `tests/team_knowledge_test.sh` and extensions of the agents and apply suites; `changelog.d/feat-46.md`.

## Non-goals
- The hook is not a sandbox for the model's own choices: it stops file and command routes, not the chief pasting text it can read into an issue body.
- `read_paths` is where the chief looks and what the grep fallback searches; it does not restrict `Read`, which the chief already had.
- The librarian promoting staged facts into notes (with `last_verified`) is feat-47, not here.
- feat-45 (the headless `chief-answer` agent) is untouched; it will call `team_knowledge_search` later.
- No change to dispatch, the label model, `label_actors`, the deny list or any existing guard hook.

## Impact
- New requirements in `software-team`. Modified: none.
- Touches guard material: `claude/hooks/team-chief-write-guard.sh` is a new guard hook, `claude/agents/chief.md` now grants `Edit` and `Write`, and `bin/team-lib.sh` is already a guard file. All three go on the `dnw-apply` alert list. After this change a chief session can create and edit files inside the owner's `write_paths` and run the owner's `after_write` command; before it, it could change nothing. Nothing in the notes is writable until `write_paths` is set: with it empty the guard denies every edit except in the chief's own scratch directory, where it drafts issue bodies. Its `Bash` is now limited by the same hook to `gh`, read-only `git`, `team-status` and `team-knowledge`, where before it was unrestricted (so this change narrows what a chief session can do as well as widening it).
- Already-installed machines: `dnw-apply` installs the hooks, the script and the agent. The owner adds the `knowledge` block to the private config. `settings.json` needs no new line.
- Installers: `bin/*`, `claude/hooks/*.sh` and `claude/agents/*.md` are in the managed set through `scripts/install-manifest.sh`, so `install.sh` and `install.ps1` (which runs `install.sh --copy`) place all four with no installer edit; the install test covers both modes.
- Risk: `after_write` is a command from the owner's config that edits can influence if its script sits inside `write_paths`; the docs say to keep it outside.

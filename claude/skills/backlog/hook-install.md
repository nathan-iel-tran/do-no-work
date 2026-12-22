# hook-install.md — flip-todo-on-merge PostToolUse wiring

## How the hook works

`flip-todo-on-merge.sh` reads the PostToolUse JSON on stdin and takes the PR number from a
`gh pr merge <N>` command, plus `-R`/`--repo` if given. With no PR number it exits 0 and flips
nothing; there is no "latest merged PR" guess. A `-R` naming a repo other than the cwd repo's
`origin` also flips nothing.

---

## settings.json snippet

Add inside `"hooks"` in `~/.claude/settings.json`. Pipe the hook JSON straight to the script;
a wrapper that reads the JSON first (for example with `jq`) leaves the script nothing to read.

```json
{
  "hooks": {
    "PostToolUse": [
      {
        "matcher": "Bash",
        "hooks": [
          {
            "type": "command",
            "command": "bash ~/.claude/skills/backlog/flip-todo-on-merge.sh",
            "if": "Bash(gh pr merge:*)"
          }
        ]
      }
    ]
  }
}
```

---

## Manual test (standalone)

From inside any fleet repo with a `TODO.md`:

```bash
# Dry-run with explicit PR number (safe, read-only)
cd ~/Github/myapp
$HOME/.claude/skills/backlog/flip-todo-on-merge.sh 93 --dry-run

# Dry-run simulating hook stdin (PostToolUse JSON)
echo '{"tool":"Bash","tool_input":{"command":"gh pr merge 154 --merge --squash"}}' \
  | $HOME/.claude/skills/backlog/flip-todo-on-merge.sh --dry-run

# Live flip (actually edits TODO.md, no commit)
$HOME/.claude/skills/backlog/flip-todo-on-merge.sh 154
```

---

## Caveats

1. **Working tree only** — the script edits `TODO.md` in place but does NOT run
   `git commit` or `git push`. The change sits as an uncommitted working-tree edit.
   Your next `git commit` (or the `log` skill / EOD hook) carries it. This is
   intentional: it keeps the hook fast and avoids double-commits during a merge session.

2. **No partial-ID matches** — `fix-12` will NOT flip a line mentioning `fix-129`.
   The ID must be a whole token (no letter, digit or underscore either side).

3. **PR-added lines stay open** — lines the merged PR added to `TODO.md` (from `gh pr diff <N>`) are never flipped, so a PR's own follow-ups survive the merge. If `gh pr diff` fails the script flips nothing, logs why and exits 0.

   **Leading tag only** — a line flips only when the PR's change ID is the first token after
   the checkbox. A leading ID followed by `follow-up`, `follow-ups` or `evidence` (any case, an
   optional `:` or `,` between) stays open, as does a line that only mentions the ID later,
   because those lines record work the merged PR did not do.

   **Idempotent** — if the line is already `[x]` the script says so and does nothing.

4. **No TODO.md = silent skip** — the script exits 0 with a log message if the repo
   has no `TODO.md` at its root. Safe to wire fleet-wide.

5. **PR number detection order**:
   - CLI arg (`./flip-todo-on-merge.sh 154`)
   - stdin JSON `gh pr merge <N>` substring
   - `gh pr list --state merged --limit 1` (most recent merged)

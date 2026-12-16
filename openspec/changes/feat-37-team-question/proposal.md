## Why
An unattended engineer that hits a decision only the owner can make has two exits today: guess, or finish `blocked` and land in `needs-human` with its worktree stranded. Most of those decisions are small and the chief of staff can answer them from the owner's memory and notes. The team needs a third exit: ask one question, park the run, get an answer, and carry on in the same worktree. It has to stay safe on public repos, where anyone can comment.

## What Changes
- **Engineer** (`claude/agents/eng.md`): may finish with `{"status":"question","question":"..."}` after committing and writing `.claude/HANDOFF.md`. It asks only when genuinely blocked on a decision it cannot make from the repo, the issue or the epic, one concise question, at most twice per issue.
- **Dispatcher** (`bin/team-dispatch`): on a `question` result it posts an issue comment headed `team question` with the question as plain text (a `--body-file`, never interpolated into a shell command), swaps `claimed:eng` for a `question` label (created on first use), keeps the worktree and sets the record to `status: question` with `questions` incremented. When the issue already had 2 question rounds it instead records `blocked`, adds `needs-human`, removes `claimed:eng` and comments why.
- **Resume**: an issue with a question record that is labelled `ready` again goes through the same actor check as any `ready` issue, is claimed and resumes in its existing worktree. The dispatcher fetches the comments added after the question comment it posted, keeps only those whose author is in `label_actors`, and writes them as a fenced untrusted-data `.claude/team/answer.md` beside `.claude/HANDOFF.md`. The prompt says to read both first. Other authors' comments are ignored and logged. An issue still labelled `question` is not dispatched.
- **Chief**: the SessionStart hook lists open `question` issues in allowed repos in their own section. `claude/agents/chief.md` answers from memory and personal context with a `team answer` comment and relabels the issue `ready` (removing `question`); when it cannot answer it adds `needs-human` (removing `question`) and tells the owner.
- **Status** (`bin/team-status`): `question` runs sort after running ones, show the question and `questions=N`, and a summary line counts open and asked questions.

## Non-goals
- No more than two question rounds per issue, and no other channel (no Discord, no email): the issue thread is the channel.
- The dispatcher never reads an answer from an author outside `label_actors` and never asks a model to judge who may answer.
- No change to who may apply `ready`, to the engineer's tool allowlist or to its deny list.
- No change to the librarian, the scheduler or the reviewer.

## Impact
- Modified spec `software-team` (added by feat-36, which this change is stacked on): the label rule, run outcomes, engineer contract, chief session and status. Added: engineer questions, the question cap and resume with the answer.
- Guard files: `bin/team-dispatch` and `claude/agents/eng.md` already alert through `dnw-apply`, so the owner is told once. No guard hook or deny rule changes.
- What changes for an unattended agent: a run can now end waiting on a person instead of failing, and a comment by a `label_actors` author after a question reaches the next engineer run as fenced data. That text can steer the engineer's work for that issue but cannot change its tools, rules or protocol, and no author outside `label_actors` can reach it. The question text is a new outbound channel to a public issue comment, of the same kind as a PR body.
- Already-installed machines: `dnw-apply` installs the files; nothing else to do. The `question` label is created in each repo on first use.
- Installers: only `bin/`, `claude/agents/` and `claude/hooks/` files change, all in the managed set, so neither installer changes.
- Files: `bin/team-dispatch`, `bin/team-status`, `claude/agents/{eng,chief}.md`, `claude/hooks/team-chief-context.sh`, `tests/team_{dispatch,status,hooks,agents}_test.sh`, `docs/{team,scripts,hooks}.md`, `changelog.d/feat-37.md`.

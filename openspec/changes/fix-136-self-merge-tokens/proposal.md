## Why
- `gate-self-merge` found `gh pr merge` by running an ERE over the raw command text. Any quoting or expansion that bash removes before `gh` runs hid the merge from the gate (`gh pr "merge" 5`, `gh pr m''erge 5`, `gh pr mer\ge 5`, `"gh" pr merge 5`, `g''h pr merge 5`, `m=merge; gh pr $m 5`, `gh pr $(echo merge) 5`), and `autonomy-gate` allows `gh pr merge` in full mode, so an agent could merge a PR without `REVIEWED`, without the independent-review status and without `--match-head-commit`. Server rulesets do not require `REVIEWED`. Measured before the change: 7 of 7 variants reach no decision (0 caught).

## What changes
- `gate-self-merge` reads the merge from shell words: it loads `push-guard.py` read-only as a module and reuses its segment splitter, redirect stripping, shlex, wrapper stripping and nested scan (`bash -c`, `eval`, `$(...)`, backticks, git aliases), so it sees `gh pr merge` after quote removal.
- It asks, with a reason, when the command word of a segment, the `pr` word or the word in the merge position holds an unresolved expansion (`$var`, `$(...)`, backticks, glob, brace), when a command substitution leads a command that is followed by `pr` or `merge`, and when the words cannot be parsed.
- The PR number, `-R`/`--repo`, `--match-head-commit` and `--auto` come from those words, so the later checks see the argv `gh` gets. `cd` and `pushd` are read from words in order, so a quoted `"cd"` is seen and a `cd` after the merge still does not count.
- A raw-text match that no word-level merge explains (`echo gh pr merge 5 | sh`, a quoted mention) keeps the old text parse, and a command with a word-level merge plus any further raw match asks `one gh pr merge per command`.
- No change to the checks after the merge is found.

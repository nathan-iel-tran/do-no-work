---
name: warn-git-stash
event: bash
pattern: (?:^|[;&|(\n`]|\$\()\s*(?:(?:sudo|env|time|nohup|exec|command|then|do|timeout\s+\S+)\s+|[A-Za-z_]\w*=\S*\s+)*git(?:\s+(?:-C\s+\S+|-c\s+\S+|--no-pager|-P))*\s+stash(?![\w-])(?!\s+(?:list|show|branch)(?![\w-]))
action: warn
message: Avoid git stash. Make a WIP commit and amend or reset it later; a stash hides work and pop can conflict with changes you did not make.
---

Past instance: `git stash && git checkout main && git stash pop` over a primary checkout holding the owner's uncommitted edits.

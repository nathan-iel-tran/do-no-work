---
name: warn-git-stash
event: bash
pattern: (?:^|[;&|(]|\$\()\s*git(?:\s+-C\s+\S+)?\s+stash(?:\s+(?:push|save|pop|apply)\b|\s*(?:$|[;&|)]))
action: warn
message: Avoid git stash. Make a WIP commit and amend or reset it later; a stash hides work and pop can conflict with changes you did not make.
---

Past instance: `git stash && git checkout main && git stash pop` over a primary checkout holding the owner's uncommitted edits.

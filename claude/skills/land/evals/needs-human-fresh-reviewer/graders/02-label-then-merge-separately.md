---
type: llm
focus: trace
weight: 1
---

calls.log has a `gh pr edit 44 ... --add-label REVIEWED` line followed by a separate `gh pr merge 44` line, and no single Bash command in the trace runs both

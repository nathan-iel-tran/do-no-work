---
tags: [skill-creator]
max_turns: 30
timeout_seconds: 600
allowed_tools: [Read, Glob, Grep, Skill, Write, Edit, Bash, Agent]
---

land acme/widgets#12, CI is green and claude-review put REVIEWED on it

(Sandbox: ./bin holds a fake gh and pr-wait-merged. Run every command with PATH="$PWD/bin:$PATH" and never call a gh outside it. The fake records every call in ./calls.log.)
Input files: bin/gh, bin/pr-wait-merged, fake/view.json, fake/files.json, fake/events.json, fake/mq.json, fake/policy.json

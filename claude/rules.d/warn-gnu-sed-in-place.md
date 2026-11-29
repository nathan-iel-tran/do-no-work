---
name: warn-gnu-sed-in-place
event: bash
pattern: (?:^|[;&|(\n`]|\$\()\s*(?:(?:sudo|env|time|nohup|exec|command|then|do|timeout\s+\S+)\s+|[A-Za-z_]\w*=\S*\s+)*sed(?:\s+(?:-[A-Za-z]+(?=\s)|-[ef]\s+(?:'[^']*'|"[^"]*"|\S+)|--[a-z-]+(?:=(?:'[^']*'|"[^"]*"|\S+))?(?=\s)))*\s+(?:-[A-Za-z]*i|--in-place)(?=\s)\s+(?!'')(?!"")
action: warn
message: "sed -i with no suffix argument breaks on macOS (BSD sed reads the script as the backup suffix). Use sed -i.bak and delete the .bak, or write to a temp file and mv."
---

Past instance: `sed -i "s#bash '~/.claude/hooks/herdr-agent-state.sh' session#...#" claude/settings.example.json`, run on WSL, fails on the Mac Mini.

---
name: warn-gnu-sed-in-place
event: bash
pattern: (?:^|[;&|(]|\$\()\s*sed\s+(?:-[A-Za-z]+\s+)*-i\s+(?!'')(?!"")
action: warn
message: "sed -i with no suffix argument breaks on macOS (BSD sed reads the script as the backup suffix). Use sed -i.bak and delete the .bak, or write to a temp file and mv."
---

Past instance: `sed -i "s#bash '~/.claude/hooks/herdr-agent-state.sh' session#...#" claude/settings.example.json`, run on WSL, fails on the Mac Mini.

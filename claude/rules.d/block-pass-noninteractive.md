---
name: block-pass-noninteractive
event: bash
pattern: (?:^|[;&|(\n`]|\$\()\s*(?:(?:sudo|env|time|nohup|exec|command|then|do|timeout\s+\S+)\s+|[A-Za-z_]\w*=\S*\s+)*pass\s+(?:personal/|show\b|insert\b|generate\b|edit\b|-c\b)
action: block
message: pass hangs on pinentry in a non-interactive shell and a pipeline then feeds an empty value downstream. Ask the user to run it via the `!` prefix.
---

Past instance: `pass personal/discord-bot-token | gh secret set DISCORD_BOT_TOKEN` set an empty secret because the decrypt timed out.

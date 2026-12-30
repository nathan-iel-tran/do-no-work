`stop-gate.sh --baseline` (every tool call) runs `jq`, `git` and `cksum` once each in the steady state instead of about 13 processes, with the same baseline files.

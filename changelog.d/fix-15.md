`stop-gate` skips trees the session did not change (PreToolUse `--baseline`); `post-pr-create` reads the PR's repo instead of the hook cwd, so it no longer reports no CI review where there is one.

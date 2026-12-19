Scripts and hooks no longer pipe a large producer into a reader that exits early, which failed review_eval_test and claude_review_workflow_test under pipefail with a Broken pipe.

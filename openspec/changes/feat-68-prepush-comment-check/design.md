## Decisions

### Fetch the pinned checker, do not vendor it
The CI check is `scripts/check-comments.sh` plus `scripts/comment-scan.awk`, which the org workflow checks out of the org `.github` repository at its `ref` input (the input says to pin it at the same SHA as the `uses:` line). The hook reads the workflow file at the pushed commit, takes the repository from the `uses:` line and the commit from the `ref:` input (else the `uses:` SHA), and fetches the two files at it, so the hook and CI run the same bytes and a pin bump in the workflow moves the hook with it. A vendored copy would need its own bump step and would drift: the failure it would cause is a local pass that CI rejects, the exact cost this change removes. The files are fetched from `raw.githubusercontent.com` with `curl` because the org `.github` repository is public and a small push should need no `gh` login (the same reason `pr-size` calls `gh` only when over its limit). Both the `uses:` SHA and the `ref:` input must be 40 hex characters; a branch or tag is an error, because a moving ref cannot be cached by name. The repository name must be `<owner>/<repo>` with a single-segment repo that is not `.` or `..`, so the cache path cannot leave the cache directory.

The cache is `${XDG_CACHE_HOME:-$HOME/.cache}/do-no-work/comment-check/<owner>/<repo>/<sha>/`; with neither variable set the hook exits 2. Both files are written to a temp directory beside it and renamed into place, so an interrupted fetch never leaves a half cache, and a cache hit needs both files non-empty.

### Trust
The hook downloads and runs a script named by a file in the commit being pushed. That is the same trust as the other hooks in `.pre-commit-config.yaml`, which run scripts from the same checkout, and an edit of the `uses:` line is a visible change to a workflow file that review reads. It does mean a checked-out branch whose workflow names another owner's repository runs that owner's script at the next push. Restricting the checker to `origin`'s owner would close that, and would make every fork of this public repo fail its pushes, since the workflow names the upstream org; it is left for the owner to decide (see the PR).

### Fail closed on infrastructure, pass on a missing workflow
If the checker cannot be fetched the push fails with exit 2 and the cause (the URL, curl's message). A hook that skips on a fetch error lets exactly the red CI through that it exists to stop, and a push already needs the network. The one skip is a repo with no `.github/workflows/comment-check.yml` at the pushed commit: there is no rule to run, so it prints one line and exits 0.

### The pushed sha, not the working tree
`pre-commit` gives the hook the pushed sha in `PRE_COMMIT_TO_REF`; the checker reads `git show <sha>:<path>`, so a dirty working tree or another checked-out branch cannot change the result. By hand, with no `PRE_COMMIT_TO_REF`, it checks `HEAD`. The base is `origin/HEAD`, the default branch CI compares against for a PR into it. A stacked PR is not special-cased: the fleet does not stack PRs.

### Label override
The CI workflow skips PRs that carry `comments-ok`. After a finding the hook reads the branch's open PRs with `gh pr list --head <branch> --state open --json labels` and passes only when exactly one PR exists and carries the label. A missing `gh`, a `gh` failure, no PR or two PRs all block, with the reason printed after the findings. `gh` is never called for a clean push.

### Output
The checker prints GitHub annotations (`::error file=F,line=N::message`). The hook rewrites them to `F:N: message` so a terminal shows a clickable location, and passes the checker's summary and policy lines through.

### The test runs the real checker
The test fakes `curl` and serves `tests/fixtures/fleet-comment-check/`, the checker bytes the other suites already keep (byte-identical to the pinned commit the workflow names), so a narration comment is rejected by the real scanner, not by a stand-in. The Proof in the PR also runs the hook with the checker fetched from GitHub.

### Not in this change: touched suites on the Mini before the push
The review (CI speed round 3, fix 2) suggested copying the worktree to the Mini over ssh and running the touched suites there, an opt-in, time-bounded, never-blocking step. It is not built here, for two reasons.

1. Access. The only account an agent session can reach over ssh is the owner's own login. The standing rule for that host covers read-only inspection and, separately, root for host administration; running a branch's test code is neither. The CI runner is deliberately a different account: an unprivileged `ci` user with no read access to the owner's home and a packet-filter fence around the owner's loopback services, because a public repo's job code must reach nothing of the owner's. A pre-push run over ssh as the owner puts the branch's code, including a test an agent wrote while reading untrusted issue text, inside that boundary. The safe version needs a second unprivileged account on the Mini with its own fence and a key restricted to one command, which is a change to the Mini's setup repository that the owner runs with root.
2. Mapping. It would reuse the touched-suite mapping of the open "macOS touched suites" change, which has not landed. Writing a second mapping here would let the two drift.

Both are recorded under Open in the PR.

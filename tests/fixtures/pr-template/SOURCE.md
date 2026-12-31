`check-pr-body.sh` is a copy of `scripts/check-pr-body.sh` from `nathan-iel-tran/.github` at commit `ea17fa0d5e6a2a6738395cf52c0f1083e19a017c`. Refresh it by copying the file again and updating this commit.

It differs from the source in two ways:
- its comments are removed;
- `check_why_id` takes the first line of the section with a parameter expansion. The source pipes the section into `head -n 1`, which under `pipefail` exits 141 about once in 600 runs on a loaded host (`head` closes the pipe before `printf` has written). Keep this line when refreshing, until the source is fixed.

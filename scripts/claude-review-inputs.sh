#!/bin/bash
set -euo pipefail

case "${1:-}" in
  -h | --help)
    cat <<'USAGE'
Usage: claude-review-inputs.sh <out-dir>
Writes the PR title, body and commit messages to pr-title.txt, pr-body.md and commit-messages.txt,
and the changed file paths (one per line, the reviewer's checklist) to changed-files.txt,
in <out-dir>, each wrapped in a begin and end fence that carries a random per-run value. Everything
between the fences is untrusted data. <out-dir> is recreated first, so a file or symlink a PR committed
there is never written through. Prints nothing; appends fence=<value> to GITHUB_OUTPUT when set.
Env: PR_TITLE, PR_BODY, BASE_REV, HEAD_SHA (commit messages are BASE_REV..HEAD_SHA, run in the checkout).
USAGE
    exit 0
    ;;
esac

CR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-review-lib"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/git.sh"

out="${1:?usage: claude-review-inputs.sh <out-dir>}"
: "${BASE_REV:?}" "${HEAD_SHA:?}"
fence=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')

wrap() {
  {
    printf '<<<UNTRUSTED-DATA %s BEGIN>>>\n' "$fence"
    cat
    printf '\n<<<UNTRUSTED-DATA %s END>>>\n' "$fence"
  } > "$1"
}

rm -rf "$out"
mkdir "$out"
printf '%s' "${PR_TITLE-}" | wrap "$out/pr-title.txt"
printf '%s' "${PR_BODY-}" | wrap "$out/pr-body.md"
git log --format='commit %h%n%B' "$BASE_REV..$HEAD_SHA" | wrap "$out/commit-messages.txt"
changed=$(cr_git_isolated diff --name-only --no-renames "$BASE_REV...$HEAD_SHA")
printf '%s' "$changed" | wrap "$out/changed-files.txt"

if [ -n "${GITHUB_OUTPUT:-}" ]; then
  echo "fence=$fence" >> "$GITHUB_OUTPUT"
fi

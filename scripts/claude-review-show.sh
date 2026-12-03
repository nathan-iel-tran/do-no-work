#!/bin/bash
set -euo pipefail

usage() {
  cat <<'USAGE'
Usage: claude-review-show.sh <diff|stat|log> [path ...]
The only command the reviewer's Bash tool may run. Prints the pull request's diff (or its diffstat, or its
log with patches) for the pinned range REVIEW_BASE_REV...REVIEW_HEAD_SHA, optionally limited to changed files.
It takes no options and no revisions, so no argument can redirect the output to a file, diff an arbitrary
path or choose another range: every path must be a file the pull request changes.
Env: REVIEW_BASE_REV (a branch or ref name), REVIEW_HEAD_SHA (a full commit id).
USAGE
}

die() {
  echo "claude-review-show: $1" >&2
  exit 2
}

CR_LIB_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/claude-review-lib"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/git.sh"

case "${1:-}" in
  -h | --help)
    usage
    exit 0
    ;;
  diff | stat | log) ;;
  *)
    usage >&2
    exit 2
    ;;
esac
mode="$1"
shift

base="${REVIEW_BASE_REV:-}"
head="${REVIEW_HEAD_SHA:-}"
[[ "$base" =~ ^[A-Za-z0-9._/-]+$ ]] && [ "${base#-}" = "$base" ] || die "REVIEW_BASE_REV is not a plain ref name"
[[ "$head" =~ ^[0-9a-f]{40}$ ]] || die "REVIEW_HEAD_SHA is not a full commit id"

changed=$(cr_git_isolated diff --name-only --no-renames "$base...$head") || die "cannot list the changed files"
for path in "$@"; do
  [ "${path#-}" = "$path" ] || die "options are not accepted: $path"
  printf '%s\n' "$changed" | grep -Fxq -- "$path" || die "not a file this pull request changes: $path"
done

case "$mode" in
  diff) cr_git_isolated diff --text --no-renames --no-textconv --no-ext-diff --no-color "$base...$head" -- "$@" ;;
  stat) cr_git_isolated diff --stat --no-renames --no-ext-diff --no-color "$base...$head" -- "$@" ;;
  log) cr_git_isolated log -p --text --no-renames --no-textconv --no-ext-diff --no-color "$base..$head" -- "$@" ;;
esac

#!/bin/bash
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: ci-push-dedupe.sh [--before <sha> --unless-changed <path>...] <owner/repo> <sha> <workflow-file> <job-name>...
Decides whether a push to main may skip its tests because a merge group already passed them on the same SHA.
Prints skip=true|false and reason=<one line>, and appends both to $GITHUB_OUTPUT when it is set.
skip=true only when the GitHub API lists a merge_group run of <workflow-file> on <sha> in which every <job-name>
concluded success; the run may still be going, because jobs that are not named do not matter. Every other outcome
prints skip=false so the tests run, and a failed request or unreadable answer also writes a ::warning::.
With --before and --unless-changed the answer is skip=false as well when the push from <before> to <sha> changes one of the
paths, because only a run on main saves the caches keyed by those files; a change list that may be cut off counts as a change.
Exit 0 once it has decided, 2 for wrong arguments.
USAGE
}

die() { echo "ci-push-dedupe: $*" >&2; usage >&2; exit 2; }

decide() {
  printf 'skip=%s\nreason=%s\n' "$1" "$2"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then
    printf 'skip=%s\nreason=%s\n' "$1" "$2" >> "$GITHUB_OUTPUT"
  fi
  exit 0
}

cannot_verify() {
  echo "::warning title=push dedupe::cannot verify a merge group run, so the tests will run: $1" >&2
  decide false "cannot verify: $1"
}

one_line() { tr '\n\r' '  ' < "$1"; }

parse_args() {
  BEFORE="" WATCHED=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --before) [ $# -ge 2 ] || die "--before needs a sha"; BEFORE=$2; shift 2 ;;
      --unless-changed)
        [ $# -ge 2 ] || die "--unless-changed needs a path"
        [[ "$2" =~ ^[A-Za-z0-9._@/-]+$ ]] || die "bad path for --unless-changed: $2"
        WATCHED="$WATCHED$2"$'\n'
        shift 2 ;;
      -*) die "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -ge 4 ] || die "needs <owner/repo> <sha> <workflow-file> and at least one <job-name>"
  REPO=$1 SHA=$2 WORKFLOW=$3
  shift 3
  [ -z "$BEFORE" ] || [[ "$BEFORE" =~ ^[0-9a-f]{40}$ ]] || die "--before must be the full 40 hex characters"
  [ -z "$BEFORE" ] || [ -n "$WATCHED" ] || die "--before needs at least one --unless-changed"
  [ -n "$BEFORE" ] || [ -z "$WATCHED" ] || die "--unless-changed needs --before"
  [[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "bad repo: $REPO"
  [[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || die "sha must be the full 40 hex characters"
  [[ "$WORKFLOW" =~ ^[A-Za-z0-9._-]+\.ya?ml$ ]] || die "bad workflow file: $WORKFLOW"
  NAMES_JSON=$(printf '%s\n' "$@" | jq -R . | jq -s -c .) || cannot_verify "cannot read the job names (is jq installed?)"
  NAME_COUNT=$(printf '%s' "$NAMES_JSON" | jq 'length') || cannot_verify "cannot count the job names"
  WATCHED_JSON=$(printf '%s' "$WATCHED" | jq -R . | jq -s -c .) || cannot_verify "cannot read the watched paths"
}

fetch() {
  gh api "$1" > "$2" 2> "$WORK/err" < /dev/null || cannot_verify "request failed ($1): $(one_line "$WORK/err")"
}

list_run_ids() {
  jq -n -r --arg sha "$SHA" 'input
    | if (.workflow_runs | type) != "array" then error("no workflow_runs list") else . end
    | .workflow_runs[]
    | select(.event == "merge_group" and .head_sha == $sha)
    | .id' "$WORK/runs.json" > "$WORK/ids" 2> "$WORK/err"
}

judge_jobs() {
  jq -n -r --argjson names "$NAMES_JSON" 'input
    | if (.jobs | type) != "array" then error("no jobs list") else . end
    | .jobs as $jobs
    | $names[]
    | . as $n
    | [$jobs[] | select(.name == $n)] as $same
    | if ([$same[] | select(.conclusion == "success")] | length) > 0 then "ok " + $n
      else "bad " + $n + " " + (if ($same | length) == 0 then "missing" else ($same[0].conclusion // $same[0].status // "unknown") end) end
  ' "$WORK/jobs.json" > "$WORK/verdict" 2> "$WORK/err"
}

list_watched_changes() {
  jq -n -r --argjson watched "$WATCHED_JSON" 'input
    | if (.files | type) != "array" then error("no files list") else . end
    | if (.files | length) >= 100 then error("the change list may be cut off at 100 files") else . end
    | .files[] | .filename, .previous_filename
    | select(. != null) | . as $f
    | select(any($watched[]; . == $f))
  ' "$WORK/compare.json" > "$WORK/hits" 2> "$WORK/err"
}

push_changes_watched_path() {
  [ -n "$WATCHED" ] || return 1
  fetch "repos/$REPO/compare/$BEFORE...$SHA?per_page=100" "$WORK/compare.json"
  list_watched_changes || cannot_verify "unreadable change list: $(one_line "$WORK/err")"
  [ -s "$WORK/hits" ]
}

all_named_jobs_green() {
  [ "$(grep -c '^ok ' "$WORK/verdict" || true)" -eq "$NAME_COUNT" ] && ! grep -q '^bad ' "$WORK/verdict"
}

main() {
  parse_args "$@"
  WORK=$(mktemp -d) || cannot_verify "cannot make a temp directory"
  trap 'rm -rf "$WORK"' EXIT
  local id bad notes=""
  fetch "repos/$REPO/actions/workflows/$WORKFLOW/runs?event=merge_group&head_sha=$SHA&per_page=100" "$WORK/runs.json"
  list_run_ids || cannot_verify "unreadable runs list: $(one_line "$WORK/err")"
  [ -s "$WORK/ids" ] || decide false "no merge_group run of $WORKFLOW for $SHA"
  while read -r id; do
    [[ "$id" =~ ^[0-9]+$ ]] || cannot_verify "run id is not a number: $id"
    fetch "repos/$REPO/actions/runs/$id/jobs?filter=latest&per_page=100" "$WORK/jobs.json"
    judge_jobs || cannot_verify "unreadable jobs list: $(one_line "$WORK/err")"
    if all_named_jobs_green; then
      if push_changes_watched_path; then
        decide false "the push changes $(sort -u "$WORK/hits" | tr '\n' ' ')and only a run on main saves the caches keyed by it"
      fi
      echo "::notice title=push dedupe::the tests are skipped: merge_group run $id passed them on this commit" >&2
      decide true "merge_group run $id of $WORKFLOW passed $(printf '%s' "$NAMES_JSON" | jq -r 'join(", ")') on $SHA"
    fi
    bad=$(sed -n 's/^bad //p' "$WORK/verdict" | tr '\n' ',')
    notes="$notes${notes:+; }run $id: ${bad%,}"
  done < "$WORK/ids"
  decide false "no merge_group run passed every named job ($notes)"
}

main "$@"

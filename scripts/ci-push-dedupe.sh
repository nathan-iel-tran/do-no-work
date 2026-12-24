#!/bin/bash
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: ci-push-dedupe.sh [--cache-ref <ref> --cache-key <key>...] <owner/repo> <sha> <workflow-file> <job-name>...
Decides whether a push to main may skip its tests because a merge group already passed them on the same SHA.
Prints skip=true|false and reason=<one line>, and appends both to $GITHUB_OUTPUT when it is set.
skip=true only when the GitHub API lists a merge_group run of <workflow-file> on <sha> in which every <job-name>
concluded success; the run may still be going, because jobs that are not named do not matter. Every other outcome
prints skip=false so the tests run, and a failed request or unreadable answer also writes a ::warning::.
With --cache-ref and --cache-key the answer is skip=false as well unless the Actions cache list for <ref> has an entry named
exactly each <key>, because only a run on main saves a cache that every branch can restore; the run then saves the missing one.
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
  CACHE_REF="" CACHE_KEYS=""
  while [ $# -gt 0 ]; do
    case "$1" in
      --cache-ref)
        [ $# -ge 2 ] || die "--cache-ref needs a ref"
        [[ "$2" =~ ^refs/heads/[A-Za-z0-9._/-]+$ ]] || die "bad ref for --cache-ref: $2"
        CACHE_REF=$2
        shift 2 ;;
      --cache-key)
        [ $# -ge 2 ] || die "--cache-key needs a key"
        [[ "$2" =~ ^[A-Za-z0-9._-]+$ ]] || die "bad key for --cache-key: $2"
        CACHE_KEYS="$CACHE_KEYS$2"$'\n'
        shift 2 ;;
      -*) die "unknown option: $1" ;;
      *) break ;;
    esac
  done
  [ $# -ge 4 ] || die "needs <owner/repo> <sha> <workflow-file> and at least one <job-name>"
  REPO=$1 SHA=$2 WORKFLOW=$3
  shift 3
  [ -z "$CACHE_REF" ] || [ -n "$CACHE_KEYS" ] || die "--cache-ref needs at least one --cache-key"
  [ -n "$CACHE_REF" ] || [ -z "$CACHE_KEYS" ] || die "--cache-key needs --cache-ref"
  [[ "$REPO" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "bad repo: $REPO"
  [[ "$SHA" =~ ^[0-9a-f]{40}$ ]] || die "sha must be the full 40 hex characters"
  [[ "$WORKFLOW" =~ ^[A-Za-z0-9._-]+\.ya?ml$ ]] || die "bad workflow file: $WORKFLOW"
  NAMES_JSON=$(printf '%s\n' "$@" | jq -R . | jq -s -c .) || cannot_verify "cannot read the job names (is jq installed?)"
  NAME_COUNT=$(printf '%s' "$NAMES_JSON" | jq 'length') || cannot_verify "cannot count the job names"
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

first_missing_cache_key() {
  local key rc
  MISSING_KEY=""
  while IFS= read -r key; do
    [ -n "$key" ] || continue
    fetch "repos/$REPO/actions/caches?ref=$CACHE_REF&key=$key&per_page=100" "$WORK/caches.json"
    rc=0
    jq -n -e --arg key "$key" 'input
      | if (.actions_caches | type) != "array" then error("no actions_caches list") else . end
      | any(.actions_caches[]; .key == $key)
    ' "$WORK/caches.json" > /dev/null 2> "$WORK/err" || rc=$?
    case "$rc" in
      0) ;;
      1) MISSING_KEY=$key; return 0 ;;
      *) cannot_verify "unreadable cache list: $(one_line "$WORK/err")" ;;
    esac
  done <<< "$CACHE_KEYS"
  return 1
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
      if [ -n "$CACHE_KEYS" ] && first_missing_cache_key; then
        decide false "$CACHE_REF has no cache $MISSING_KEY, and only a run on it saves one every branch can restore, so the tests run"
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

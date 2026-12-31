#!/bin/bash
set -uo pipefail

usage() {
  cat <<'USAGE'
Usage: ci-tree-dedupe.sh record
       ci-tree-dedupe.sh lookup <owner/repo> <tree> <workflow-file> <pr-number> <job-name>...
Lets a merge group skip the tests when a pull request run already passed the same git tree with the full suite.
record: run in the checkout of a pull request merge commit. Prints record=true and tree=<sha of HEAD's tree> only when
HEAD is a merge commit and ci-touched-suites.sh prints "full" for the HEAD^1..HEAD diff (a scoped macOS pass must not
let the merge group skip its macOS run on the strength of a pull request run that was scoped). Otherwise prints record=false and reason=<one line>.
lookup: prints skip=true only when the artifacts list holds an unexpired artifact named tested-tree-<tree> of a
pull_request run of <workflow-file> for pull request <pr-number> (the one in the merge group) whose head repository is <owner/repo>,
whose head_sha is the pull request's current head sha (read from repos/<owner/repo>/pulls/<pr-number>), and in whose latest attempt every <job-name>
job concluded success. Every other outcome prints skip=false and reason=<one line>; a failed request or unreadable
answer also writes a ::warning::, so the tests run.
Both print to stdout and append to $GITHUB_OUTPUT when it is set. Exit 0 once decided, 2 for wrong arguments.
USAGE
}

die() { echo "ci-tree-dedupe: $*" >&2; usage >&2; exit 2; }

emit() {
  printf '%s\n' "$@"
  if [ -n "${GITHUB_OUTPUT:-}" ]; then printf '%s\n' "$@" >> "$GITHUB_OUTPUT"; fi
}

decide() {
  emit "skip=$1" "reason=$2"
  exit 0
}

cannot_verify() {
  echo "::warning title=tree dedupe::cannot verify a pull request run, so the tests will run: $1" >&2
  decide false "cannot verify: $1"
}

one_line() { tr '\n\r' '  ' < "$1"; }

fetch() {
  gh api "$1" > "$2" 2> "$WORK/err" < /dev/null || cannot_verify "request failed ($1): $(one_line "$WORK/err")"
}

record() {
  local changed suites
  if ! git rev-parse --verify --quiet 'HEAD^2' > /dev/null; then
    emit record=false "reason=the checkout is not a merge commit, so there is no base to diff against"
    return 0
  fi
  changed=$(git diff --no-renames --name-only HEAD^1 HEAD) || { emit record=false "reason=cannot diff HEAD^1..HEAD"; return 0; }
  suites=$(printf '%s\n' "$changed" | "$(dirname "$0")/ci-touched-suites.sh" 2> /dev/null) || { emit record=false "reason=ci-touched-suites.sh failed"; return 0; }
  if [ "$suites" != full ]; then
    emit record=false "reason=the macOS shards ran only $suites, not the full suite"
    return 0
  fi
  emit record=true "tree=$(git rev-parse 'HEAD^{tree}')" "reason=the full suite ran on this tree"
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

lookup() {
  [ $# -ge 5 ] || die "lookup needs <owner/repo> <tree> <workflow-file> <pr-number> and at least one <job-name>"
  local repo=$1 tree=$2 workflow=$3 pr=$4 id workflow_id head_sha verdict_rc bad notes=""
  shift 4
  [[ "$repo" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "bad repo: $repo"
  [[ "$tree" =~ ^[0-9a-f]{40}$ ]] || die "tree must be the full 40 hex characters"
  [[ "$workflow" =~ ^[A-Za-z0-9._-]+\.ya?ml$ ]] || die "bad workflow file: $workflow"
  [[ "$pr" =~ ^[0-9]+$ ]] || die "pr-number must be digits: $pr"
  NAMES_JSON=$(printf '%s\n' "$@" | jq -R . | jq -s -c .) || cannot_verify "cannot read the job names (is jq installed?)"
  NAME_COUNT=$(printf '%s' "$NAMES_JSON" | jq 'length') || cannot_verify "cannot count the job names"
  WORK=$(mktemp -d) || cannot_verify "cannot make a temp directory"
  trap 'rm -rf "$WORK"' EXIT

  fetch "repos/$repo/actions/artifacts?name=tested-tree-$tree&per_page=100" "$WORK/artifacts.json"
  jq -n -r --arg name "tested-tree-$tree" 'input
    | if (.artifacts | type) != "array" then error("no artifacts list") else . end
    | .artifacts[]
    | select(.name == $name and .expired == false)
    | .workflow_run.id // empty' "$WORK/artifacts.json" > "$WORK/ids" 2> "$WORK/err" || cannot_verify "unreadable artifacts list: $(one_line "$WORK/err")"
  [ -s "$WORK/ids" ] || decide false "no unexpired artifact tested-tree-$tree"

  fetch "repos/$repo/pulls/$pr" "$WORK/pull.json"
  head_sha=$(jq -r '.head.sha | if type == "string" and test("^[0-9A-Za-z]+$") then . else error("no head sha") end' "$WORK/pull.json" 2> "$WORK/err") || cannot_verify "unreadable pull request: $(one_line "$WORK/err")"

  fetch "repos/$repo/actions/workflows/$workflow" "$WORK/workflow.json"
  workflow_id=$(jq -r '.id | if type == "number" then tostring else error("no workflow id") end' "$WORK/workflow.json" 2> "$WORK/err") || cannot_verify "unreadable workflow: $(one_line "$WORK/err")"

  while read -r id; do
    [[ "$id" =~ ^[0-9]+$ ]] || cannot_verify "run id is not a number: $id"
    fetch "repos/$repo/actions/runs/$id" "$WORK/run.json"
    verdict_rc=0
    jq -n -r --arg repo "$repo" --argjson wf "$workflow_id" --argjson pr "$pr" --arg head "$head_sha" 'input
      | if .event != "pull_request" then "event " + (.event // "null" | tostring)
        elif .workflow_id != $wf then "another workflow"
        elif ((.pull_requests // []) | map(.number) | index($pr)) == null then "another pull request"
        elif .head_repository.full_name != $repo then "head repository " + (.head_repository.full_name // "null" | tostring)
        elif .head_sha != $head then "head " + (.head_sha // "null" | tostring) + " is not the current head"
        else "ok" end' "$WORK/run.json" > "$WORK/run-verdict" 2> "$WORK/err" || verdict_rc=$?
    [ "$verdict_rc" -eq 0 ] || cannot_verify "unreadable run: $(one_line "$WORK/err")"
    if [ "$(cat "$WORK/run-verdict")" != ok ]; then
      notes="$notes${notes:+; }run $id: $(cat "$WORK/run-verdict")"
      continue
    fi
    fetch "repos/$repo/actions/runs/$id/jobs?filter=latest&per_page=100" "$WORK/jobs.json"
    judge_jobs || cannot_verify "unreadable jobs list: $(one_line "$WORK/err")"
    if [ "$(grep -c '^ok ' "$WORK/verdict" || true)" -eq "$NAME_COUNT" ] && ! grep -q '^bad ' "$WORK/verdict"; then
      echo "::notice title=tree dedupe::the tests are skipped: pull request run $id passed the full suite on this tree" >&2
      decide true "pull_request run $id of $workflow passed $(printf '%s' "$NAMES_JSON" | jq -r 'join(", ")') on tree $tree"
    fi
    bad=$(sed -n 's/^bad //p' "$WORK/verdict" | tr '\n' ',')
    notes="$notes${notes:+; }run $id: ${bad%,}"
  done < "$WORK/ids"
  decide false "no qualifying pull request run passed every named job ($notes)"
}

case "${1:-}" in
  record)
    [ $# -eq 1 ] || die "record takes no arguments"
    record ;;
  lookup)
    shift
    lookup "$@" ;;
  *) die "needs record or lookup" ;;
esac

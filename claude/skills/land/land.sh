#!/bin/bash
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
DNW_REPO=nathan-iel-tran/do-no-work
FILES_API_CAP=3000

LAND_ALLOW='claude/skills/*
claude/agents/*
docs/*
changelog.d/*
openspec/*
tests/*
changelog.md
readme.md
todo.md
plan.md'
OWNER_BRANCHES='mechanic-fix-*
role-*'

die() { echo "land: $*" >&2; exit 2; }

join_lines() { printf '%s' "$1" | awk 'NF { printf "%s%s", (n++ ? "; " : ""), $0 }'; }

parse_target() {
  [[ "${1:-}" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "bad repo: ${1:-}"
  [[ "${2:-}" =~ ^[0-9]+$ ]] || die "bad PR number: ${2:-}"
  REPO=$1 PR=$2
}

lower() { printf '%s\n' "$1" | tr '[:upper:]' '[:lower:]'; }
norm() { lower "$1" | sed -E 's#(^|/)\.#\1#g'; }

hit() {
  local g
  while IFS= read -r g; do
    # shellcheck disable=SC2254 # $g is a glob pattern on purpose
    [ -n "$g" ] && case "$1" in $g) return 0 ;; esac
  done <<<"$2"
  return 1
}

read_policy() {
  local out err ref
  ref=$(jq -rn --arg r "$1" '$r | @uri') || return 1
  err=$(mktemp)
  if out=$(gh api "repos/$REPO/contents/.github/review-policy.json?ref=$ref" -H 'Accept: application/vnd.github.raw' 2>"$err"); then
    rm -f "$err"
    POLICY_PATHS=$(jq -r '(.owner_only // [])[] | sub("^/"; "")' <<<"$out" 2>/dev/null) || return 1
    POLICY_BRANCHES=$(jq -r '(.owner_only_branches // [])[]' <<<"$out" 2>/dev/null) || return 1
    POLICY_ALLOW=$(jq -r '(.land_allow // [])[] | sub("^/"; "")' <<<"$out" 2>/dev/null) || return 1
    return 0
  fi
  grep -q 'HTTP 404' "$err" && { rm -f "$err"; POLICY_PATHS="" POLICY_BRANCHES="" POLICY_ALLOW=""; return 0; }
  cat "$err" >&2
  rm -f "$err"
  return 1
}

owner_only_reasons() {
  local f n allow deny
  hit "$(norm "$1")" "$(norm "$OWNER_BRANCHES
$POLICY_BRANCHES")" && echo "team-mechanic or owner-only branch $1"
  printf '%s\n%s\n%s\n' "$POLICY_PATHS" "$POLICY_ALLOW" "$POLICY_BRANCHES" | grep -q '^!' && echo "policy has a ! entry, which land does not support"
  allow=$(lower "$LAND_ALLOW
$POLICY_ALLOW")
  deny=$(norm "$POLICY_PATHS" | sed 's#\*\*/#*#g; s#^.#*/&#')
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    n=$(norm "$f")
    if hit "/$n" "$deny"; then echo "owner-only path $f"
    elif ! hit "$(lower "$f")" "$allow"; then echo "not on the land allowlist: $f"; fi
  done <<<"$2"
}

check_reasons() {
  jq -r '
    [.statusCheckRollup[]? | {n:(.name // .context), w:(.workflowName // ""),
      r:((.detailsUrl // "" | capture("/actions/runs/(?<r>[0-9]+)(/|$)").r | tonumber)? // null),
      s:((.status // "COMPLETED") | ascii_upcase), c:((.conclusion // .state // "") | ascii_upcase)}] as $all
    | if ($all | length) == 0 then "no checks reported on the head" else
      ($all[] | . as $x
        | if $x.s != "COMPLETED" or ($x.c | IN("", "PENDING", "EXPECTED", "QUEUED")) then "pending: \($x.n)"
          elif $x.c | IN("SUCCESS", "NEUTRAL", "SKIPPED") then empty
          elif $x.c == "CANCELLED" and any($all[]; .n == $x.n and .w == $x.w and .c == "SUCCESS") then empty
          elif $x.c == "CANCELLED" and $x.w != "" and $x.r != null and any($all[]; .w == $x.w and .r != null and .r > $x.r) then empty
          else "red: \($x.n) (\($x.c | ascii_downcase))" end)
      end' <<<"$1"
}

ci_reviewed() {
  local events
  events=$(gh api --paginate "repos/$REPO/issues/$PR/events") || die "cannot read label events of $REPO#$PR"
  jq -s -e '[.[][] | select((.event == "labeled" or .event == "unlabeled") and (.label.name | ascii_downcase) == "reviewed")] | last
    | .event == "labeled" and .actor.login == "github-actions[bot]"' <<<"$events" >/dev/null
}

verdict_reason() {
  local file=$1 sha=$2 head v scope
  [ -r "$file" ] || { echo "cannot read verdict file $file"; return; }
  head=$(grep -E '^[[:space:]]*Reviewed head:' "$file" | tail -n 1 | sed -E 's/^[[:space:]]*Reviewed head:[[:space:]]*//; s/[[:space:]]+$//')
  v=$(grep -E '^[[:space:]]*VERDICT([: ]|$)' "$file" | tail -n 1)
  [ "$v" = "VERDICT: PASS" ] || { echo "reviewer verdict is '${v:-missing}', not VERDICT: PASS"; return; }
  scope=$(grep -E '^[[:space:]]*Review scope([: ]|$)' "$file" | tail -n 1)
  [ "$scope" = "Review scope: full" ] || { echo "verdict scope is '${scope:-missing}', not Review scope: full: a delta re-review never clears the merge, run a full-diff review of the head"; return; }
  [ "$head" = "$sha" ] || echo "verdict is for another head (${head:-none}), head is $sha: re-review"
}

has_queue() {
  local base=$1 out
  out=$(gh api graphql -f query='query($o:String!,$n:String!,$b:String!){repository(owner:$o,name:$n){mergeQueue(branch:$b){id}}}' \
    -f o="${REPO%%/*}" -f n="${REPO#*/}" -f b="$base") || die "cannot read the merge queue of $REPO"
  jq -e '.data.repository.mergeQueue != null' <<<"$out" >/dev/null
}

cmd_check() {
  parse_target "$@"
  shift 2
  local verdict="" view sha url state draft branch base ms labels files reasons owner mflag
  if [ $# -gt 0 ]; then
    [ "$1" = --verdict ] && [ $# -eq 2 ] || die "usage: land.sh check <owner/repo> <pr> [--verdict <file>]"
    verdict=$2
  fi
  view=$(gh pr view "$PR" -R "$REPO" --json url,state,isDraft,headRefOid,headRefName,baseRefName,mergeStateStatus,labels,statusCheckRollup,changedFiles) ||
    die "cannot read $REPO#$PR"
  sha=$(jq -r .headRefOid <<<"$view")
  url=$(jq -r .url <<<"$view")
  state=$(jq -r .state <<<"$view")
  draft=$(jq -r .isDraft <<<"$view")
  branch=$(jq -r .headRefName <<<"$view")
  base=$(jq -r .baseRefName <<<"$view")
  ms=$(jq -r .mergeStateStatus <<<"$view")
  labels=$(jq -r '.labels[].name | ascii_downcase' <<<"$view")
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "no head sha for $REPO#$PR"
  echo "head: $sha ($branch -> $base)"

  local raw listed expected
  raw=$(gh api --paginate "repos/$REPO/pulls/$PR/files") || die "cannot read the files of $REPO#$PR"
  files=$(jq -r '.[] | .filename, (.previous_filename // empty)' <<<"$raw") || die "cannot parse the files of $REPO#$PR"
  listed=$(jq -s '[.[][]] | length' <<<"$raw") || die "cannot count the files of $REPO#$PR"
  expected=$(jq -r '.changedFiles' <<<"$view")
  read_policy "$base" || { echo "REFUSED: cannot read .github/review-policy.json on $base"; exit 1; }

  reasons=""
  [ "$state" = OPEN ] || reasons="PR is $state"
  [ "$draft" = false ] || reasons="$reasons${reasons:+; }PR is a draft"
  case "$ms" in
    CLEAN | HAS_HOOKS | BEHIND) ;;
    *) reasons="$reasons${reasons:+; }merge state is $ms" ;;
  esac
  local c
  c=$(check_reasons "$view") || die "cannot parse the checks of $REPO#$PR"
  c=$(join_lines "$c")
  [ -z "$c" ] || reasons="$reasons${reasons:+; }$c"

  owner=$(join_lines "$(owner_only_reasons "$branch" "$files")")
  if jq -s -e 'any(.[][]; (.filename, (.previous_filename // "")) | contains("\n"))' <<<"$raw" >/dev/null; then
    owner="${owner}${owner:+; }a file name contains a newline"
  fi
  if [ "$listed" != "$expected" ] || [ "$listed" -eq 0 ] || [ "$listed" -ge "$FILES_API_CAP" ]; then
    owner="${owner}${owner:+; }$listed files listed of $expected changed, so owner-only paths cannot be ruled out"
  fi
  if [ -n "$owner" ]; then
    echo "OWNER-MERGE $url: owner merge ($owner${reasons:+; $reasons})"
    exit 4
  fi
  [ -z "$reasons" ] || { echo "REFUSED: $reasons"; exit 1; }

  local cmds="" nh=0
  printf '%s\n' "$labels" | grep -qx needs-human && nh=1
  if [ "$nh" = 0 ] && printf '%s\n' "$labels" | grep -qx reviewed && ci_reviewed; then
    echo "review: CI applied REVIEWED"
  else
    [ -n "$verdict" ] || { echo "review: needs-human or no CI REVIEWED; spawn a fresh reviewer on $sha and pass --verdict <file>"; echo "NEEDS-REVIEW $sha"; exit 3; }
    local vr
    vr=$(verdict_reason "$verdict" "$sha")
    [ -z "$vr" ] || { echo "REFUSED: $vr"; exit 1; }
    echo "review: verdict PASS on $sha"
    if [ "$(lower "$REPO")" = "$DNW_REPO" ] && [ "$nh" = 1 ]; then
      cmds="review-pass $REPO $PR $sha $(printf '%q' "$verdict")"
    fi
    printf '%s\n' "$labels" | grep -qx reviewed || cmds="$cmds${cmds:+
}gh pr edit $PR -R $REPO --add-label REVIEWED"
  fi
  mflag="--squash "
  has_queue "$base" && mflag=""
  cmds="$cmds${cmds:+
}gh pr merge $PR -R $REPO ${mflag}--match-head-commit $sha
bash $(printf '%q' "$SELF") after $REPO $PR"
  printf '%s\n' "$cmds" | sed 's/^/run: /'
  echo "READY $sha"
}

cmd_after() {
  parse_target "$@"
  [ $# -eq 2 ] || die "usage: land.sh after <owner/repo> <pr>"
  local rc=0 merged out
  pr-wait-merged "$REPO" "$PR" || rc=$?
  [ "$rc" -ne 1 ] || { echo "NOT-MERGED: $REPO#$PR was closed or dequeued"; exit 1; }
  [ "$rc" -eq 0 ] || { echo "WAIT-FAILED: $REPO#$PR timed out or gh failed (pr-wait-merged exit $rc); rerun after"; exit "$rc"; }
  merged=$(gh pr view "$PR" -R "$REPO" --json mergeCommit -q .mergeCommit.oid) || die "cannot read the merge commit of $REPO#$PR"
  echo "MERGED $merged"
  [ "$(lower "$REPO")" = "$DNW_REPO" ] || return 0
  rc=0
  out=$(dnw-apply 2>&1) || rc=$?
  echo "dnw-apply: $(printf '%s\n' "$out" | tail -n 1)"
  exit "$rc"
}

case "${1:-}" in
  check) shift; cmd_check "$@" ;;
  after) shift; cmd_after "$@" ;;
  *) die "usage: land.sh check <owner/repo> <pr> [--verdict <file>] | land.sh after <owner/repo> <pr>" ;;
esac

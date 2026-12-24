#!/bin/bash
set -uo pipefail
input=$(cat)
grep_drain() { local r; grep "$@"; r=$?; cat >/dev/null; return "$r"; }
guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  guard_log gate-self-merge deps-missing ask "$input" ""
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"gate-self-merge: jq or python3 missing, prompting."}}'
  exit 0
fi
decision() { [ "$1" = allow ] || guard_log gate-self-merge "$3" "$1" "${cmd:-$input}" "$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"; jq -nc --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'; exit 0; }
cmd=$(printf '%s' "$input" | python3 "$(dirname "$0")/push-guard.py" --strip) || decision ask "gate-self-merge: push-guard --strip failed" strip-failed
MERGE_FLAG='-{1,2}[A-Za-z][A-Za-z0-9-]*(=[^[:space:];&|]+|[[:space:]]+[^-[:space:];&|][^[:space:];&|]*)?'
VERB=merge
MERGE_BODY="gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+merge"
EDIT_BODY="gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+edit"
EDIT_LABEL="$EDIT_BODY([[:space:]][^;&|]*)?[[:space:]]--add-label[[:space:]=]+['\"]?([^[:space:];&|,]*,['\"]?)*reviewed([,'\"[:space:];&|]|\$)"
printf '%s' "$cmd" | grep_drain -Eq "$MERGE_BODY([[:space:]]|\$)"
merge_rc=$?
printf '%s' "$cmd" | grep_drain -Eiq "$EDIT_LABEL"
label_rc=$?
if [ "$merge_rc" -eq 1 ] && [ "$label_rc" -ne 1 ]; then
  VERB=edit
  MERGE_BODY=$EDIT_BODY
  merge_rc=$label_rc
elif [ "$merge_rc" -eq 0 ] && [ "$label_rc" -ne 1 ]; then
  decision ask "gate-self-merge: gh pr merge and gh pr edit --add-label REVIEWED in one command: run them apart" label-with-merge
fi
[ "$merge_rc" -ne 1 ] || exit 0
[ "$merge_rc" -eq 0 ] || decision ask "gate-self-merge: grep failed scanning for gh pr $VERB" scan-failed
[ "$(printf '%s' "$cmd" | grep -oE "$MERGE_BODY([[:space:]]|\$)" | wc -l)" -eq 1 ] || decision ask "one gh pr $VERB per command" multi-merge
seg=$(printf '%s' "$cmd" | grep -oE "$MERGE_BODY([[:space:]][^;&|]*)?" | awk 'NR == 1')
after=$(printf '%s' "$seg" | sed -E "s/^gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+$VERB//")
num=$(printf '%s' "$after" | grep -oE '^[[:space:]]+[0-9]+' | grep -oE '[0-9]+' | awk 'NR == 1')
repo=$(printf '%s' "$seg" | grep -oE '(-R|--repo)[[:space:]=]+[^[:space:];&|]+' | awk 'NR == 1' | sed -E 's/^(-R|--repo)[[:space:]=]+//')
if [ -z "$repo" ]; then
  pre=$(printf '%s' "$cmd" | python3 -c 'import re,sys; print(re.split(r"gh\s+pr\b", sys.stdin.read(), maxsplit=1)[0])')
  printf '%s' "$pre" | grep_drain -Eq '(^|[;&|[:space:]])pushd[[:space:]]'
  [ "$?" -ne 1 ] && decision ask "pushd with gh pr merge: pass -R owner/repo" pushd
  cds=$(printf '%s' "$pre" | grep -oE '(^|[;&|[:space:]])cd[[:space:]]+[^[:space:];&|]+' | sed -E 's/^[;&|[:space:]]*cd[[:space:]]+//')
  [ "$(printf '%s' "$cds" | grep -c .)" -le 1 ] || decision ask "several cd with gh pr merge: pass -R owner/repo" multi-cd
  dir=$(printf '%s' "$input" | jq -r '.cwd // empty')
  [ -n "$dir" ] || dir=$PWD
  if [ -n "$cds" ]; then
    target=$(printf '%s' "$cds" | sed -E "s/^['\"]//; s/['\"]\$//; s|^~|$HOME|")
    case "$target" in /*) dir=$target ;; *) dir="$dir/$target" ;; esac
  fi
  url=$(git -C "$dir" remote get-url origin 2>/dev/null)
  repo=$(printf '%s' "$url" | sed -nE 's#^(https://|ssh://)?([^@/]+@)?github\.com[:/]([^/]+/[^/]+)$#\3#p' | sed -E 's/\.git$//')
  [ -n "$repo" ] || decision ask "could not resolve the GitHub repo for gh pr merge in $dir: pass -R owner/repo" repo-unresolved
fi
ref_used=0
if [ -z "$num" ]; then
  ref=$(printf '%s' "$after" | tr -s ' \t' '\n' | grep -vE '^-|^$' | awk 'NR == 1')
  [ -n "$ref" ] && ref_used=1 && num=$(gh pr view "$ref" -R "$repo" --json number -q .number 2>/dev/null)
fi
[ -n "$num" ] || decision ask "no PR number parsed: run one gh pr merge per command with a literal PR number and -R repo (no loops or shell variables) so REVIEWED + CI can be checked" no-pr-number
OWNER_ONLY_REPO=nathan-iel-tran/do-no-work
OWNER_ONLY_CI_BOT='github-actions[bot]'
owner_only_reason() {
  local policy files branch
  policy=$(gh api "repos/$repo/contents/.github/review-policy.json" -H 'Accept: application/vnd.github.raw' 2>/dev/null) || return 2
  files=$(gh api "repos/$repo/pulls/$num/files?per_page=100" --paginate --jq '.[] | .filename, (.previous_filename // empty)' 2>/dev/null) || return 2
  branch=$(gh api "repos/$repo/pulls/$num" --jq '.head.ref' 2>/dev/null) || return 2
  printf '%s' "$policy" | jq -r --arg files "$files" --arg branch "$branch" '
    def globs($k): .[$k] | if type == "array" and all(.[]; type == "string") then . else error($k + " must be an array of strings") end;
    def rx: gsub("(?<c>[.+^${}()|\\[\\]\\\\])"; "\\" + .c) | gsub("\\*+"; ".*") | gsub("\\?"; ".");
    def hit($s; $gs): [$gs[] as $g | select($s | test("^" + ($g | rx) + "$"; "i")) | $g] | first // empty;
    ([($files | split("\n")[] | select(length > 0)) as $f | hit($f; globs("owner_only")) as $g | "\($f) matches owner_only \($g)"] | first // empty),
    (hit($branch; globs("owner_only_branches")) as $g | "branch \($branch) matches owner_only_branches \($g)")' 2>/dev/null
}
ci_applied_reviewed() {
  gh api "repos/$repo/issues/$num/events?per_page=100" --paginate 2>/dev/null | jq -s -e --arg bot "$OWNER_ONLY_CI_BOT" 'add // [] | map(select((.event == "labeled" or .event == "unlabeled") and ((.label.name // "") | ascii_downcase) == "reviewed")) | last | . != null and .event == "labeled" and .actor.login == $bot and .actor.type == "Bot"' >/dev/null 2>&1
}
if [ "$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')" = "$OWNER_ONLY_REPO" ]; then
  owner_reason=$(owner_only_reason)
  owner_rc=$?
  [ "$owner_rc" -eq 0 ] || decision ask "PR #$num: could not read the owner-only list, the changed files or the head branch" owner-only-unreadable
  if [ -n "$owner_reason" ]; then
    [ "$VERB" = merge ] || decision ask "PR #$num is owner-only ($owner_reason): only the owner labels it REVIEWED" owner-only-label
    ci_applied_reviewed || decision ask "PR #$num is owner-only ($owner_reason): only the owner merges it unless CI applied REVIEWED" owner-only-merge
  fi
fi
[ "$VERB" = merge ] || exit 0
data=$(gh pr view "$num" -R "$repo" --json labels,statusCheckRollup,headRefOid 2>/dev/null)
[ -n "$data" ] || decision ask "gh pr view failed for #$num" gh-view-failed
rev=$(printf '%s' "$data" | jq -r '[.labels[].name | ascii_downcase] | index("reviewed") // empty')
rawchecks=$(printf '%s' "$data" | jq -c '[.statusCheckRollup[]? | {n:(.name // .context), w:((.workflowName // "") | tostring), r:([try ((.detailsUrl // "") | capture("/actions/runs/(?<i>[0-9]+)/").i | tonumber) catch empty] | .[0]), t:(.startedAt // .createdAt // ""), c:((.conclusion // .state // "") | ascii_upcase), s:((.status // "COMPLETED") | ascii_upcase)}]') || decision ask "could not parse checks for #$num" checks-parse
supersede_pairs=$(printf '%s' "$rawchecks" | jq -r '
  def green: .s == "COMPLETED" and (.c == "SUCCESS" or .c == "SKIPPED");
  . as $all
  | [.[] | select(.c == "CANCELLED" and .w != "" and .r != null) as $x
    | $all | map(select(.w == $x.w and .r != null and .r > $x.r)) | group_by(.r)[] | select(all(.[]; green)) | [$x.r, .[0].r]]
  | unique | .[] | "\(.[0]):\(.[1])"') || decision ask "could not parse checks for #$num" checks-parse
run_supersedes() {
  local old new head
  head=$(printf '%s' "$data" | jq -r '.headRefOid // empty') || return 1
  [ -n "$head" ] || return 1
  old=$(gh api "repos/$repo/actions/runs/$1" 2>/dev/null) || return 1
  new=$(gh api "repos/$repo/actions/runs/$2" 2>/dev/null) || return 1
  jq -n -e --argjson o "$old" --argjson n "$new" --arg h "$head" '$o.workflow_id != null and $n.status == "completed" and $n.conclusion == "success" and $n.workflow_id == $o.workflow_id and $n.head_sha == $h' >/dev/null 2>&1
}
superseded='[]'
for pair in $supersede_pairs; do
  old=${pair%%:*}
  new=${pair##*:}
  run_supersedes "$old" "$new" && superseded=$(printf '%s' "$superseded" | jq -c --argjson o "$old" --argjson n "$new" '. + [[$o, $n]]')
done
checks=$(printf '%s' "$rawchecks" | jq -c --argjson ok "$superseded" '
  map(. as $x | select(($x.c == "CANCELLED" and any($ok[]; .[0] == $x.r)) | not))
  | group_by(.n) | map(max_by(.t))') || decision ask "could not parse checks for #$num" checks-parse
total=$(printf '%s' "$checks" | jq 'length')
fail=$(printf '%s' "$checks" | jq '[.[] | select(.c=="FAILURE" or .c=="CANCELLED" or .c=="TIMED_OUT" or .c=="STARTUP_FAILURE" or .c=="ERROR" or .c=="ACTION_REQUIRED")] | length')
pend=$(printf '%s' "$checks" | jq '[.[] | select(.s!="COMPLETED" or .c=="" or .c=="PENDING" or .c=="EXPECTED")] | length')
DNW_REPO=nathan-iel-tran/do-no-work
needs_head_bound_review() {
  [ "$(printf '%s' "$repo" | tr '[:upper:]' '[:lower:]')" = "$DNW_REPO" ] || return 1
  printf '%s' "$data" | jq -e '[.labels[].name | ascii_downcase] | index("needs-human") != null' >/dev/null 2>&1
}
head_bound_review_ok() {
  [ "$ref_used" = 0 ] || return 1
  local head status me
  head=$(printf '%s' "$data" | jq -r '.headRefOid // empty') || return 1
  [[ "$head" =~ ^[0-9a-f]{40}$ ]] || return 1
  printf '%s' "$seg" | grep -Eq -- '(^|[[:space:]])--auto([[:space:]=]|$)' && return 1
  [ "$(printf '%s' "$seg" | grep -oE -- '--match-head-commit' | wc -l)" -eq 1 ] || return 1
  printf '%s' "$seg" | grep -Eq -- "--match-head-commit[[:space:]=]+$head([[:space:]]|\$)" || return 1
  me=$(gh api user 2>/dev/null | jq -r '.login // empty') || return 1
  [ -n "$me" ] || return 1
  status=$(gh api "repos/$repo/commits/$head/statuses?per_page=100" 2>/dev/null) || return 1
  printf '%s' "$status" | jq -e --arg me "$me" '[.[] | select(.context=="independent-review")] | sort_by(.id) | last | (.state=="success" and .creator.login==$me and .creator.type=="User")' >/dev/null 2>&1
}
[ -n "$rev" ] || decision ask "PR #$num lacks REVIEWED label" not-reviewed
[ "${total:-0}" -gt 0 ] || decision ask "PR #$num has no CI checks" no-checks
[ "${fail:-1}" = "0" ] || decision ask "PR #$num has ${fail:-?} failing check(s)" failing-checks
[ "${pend:-1}" = "0" ] || decision ask "PR #$num has ${pend:-?} pending check(s); wait for CI" pending-checks
if needs_head_bound_review; then
  head_bound_review_ok || decision ask "PR #$num is needs-human: it needs an owner-created independent-review success on its head, exactly one --match-head-commit <head> and no --auto" no-head-bound-review
  decision allow "PR #$num REVIEWED + independent review bound to its head + CI green"
fi
decision allow "PR #$num REVIEWED + CI green"

#!/bin/bash
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
DNW_REPO=nathan-iel-tran/do-no-work
FILES_API_CAP=3000
ROUTING_CODES='t2|review_config|human_floor|unseen|size'

ROUTING_CODES='t2|review_config|human_floor|unseen|size'
OWNER_BRANCHES='mechanic-fix-*
role-*'
words() { printf '%s\n' "$1" | tr -s '[:space:]' '\n'; }
GUARD=$(words 'pre-commit-config.yaml lefthook.yml lefthook.yaml
  settings.json settings.local.json settings.example.json managed-settings* *-guard* *_guard* *guardrail*
  *-gate* *_gate* *review-pass* *review-policy* *claude-review* *pr-size*
  github/workflows/*gate* github/workflows/*review* github/workflows/*merge* github/workflows/*queue*
  github/workflows/*fork* github/workflows/*required* github/workflows/*approv*
  bin/team-lib.sh bin/repo-bootstrap bin/review-* bin/dnw-apply bin/callrec bin/team-security
  codeowners github/rulesets/* github/settings.yml *gitleaks* *sandbox*
  *allowlist* *allow-list* *allow_list* *egress* *firewall* pf.conf
  install.sh install.ps1 overlay-lib.sh install-manifest.sh
  migrations/* alembic/versions/* db/migrate/* *.sql')
GUARD_DIRS=$(words 'claude/hooks/* githooks/* git-hooks/* husky/* claude/rules.d/*')
CONTEXT_HOOKS=$(words 'claude/hooks/team-chief-context.sh claude/hooks/team-context-budget.sh claude/hooks/compact-reinject.sh')
LAND_SELF='skills/land/*'
LAND_EVALS='claude/skills/land/evals/*'
BUILD_NAMES='package.json cargo.toml go.mod go.work pyproject.toml gemfile'
SENSITIVE=$(words 'auth/* *auth.* *auth_* *auth-* *-auth* *_auth* *oauth* *login* *secret* *credential*
  *password* *passwd* *token* *session* *jwt* *crypto* *encrypt* *keychain* *keyring* *apikey* *api-key*
  *api_key* *admin-key* env envrc env.* *.pem *.key *.p12 *id_rsa* *id_ed25519* *id_ecdsa* *id_dsa* *.pfx *.jks *.keystore netrc npmrc pypirc pgpass *.env env-* env_* ssh/* authorized_keys* known_hosts *.tfvars *.p8 *.gpg *.asc *.ppk *kubeconfig* *runner*compose* *compose*runner*
  *runner*setup* *setup*runner* *.plist launchd/* launchagents/* launchdaemons/* systemd/* *.service
  *.timer *.socket')

INSTALLED_TREES='*/.claude/*
*/claude/*
*/bin/*
*/drive/*
*/.github/*'

die() { echo "land: $*" >&2; exit 2; }

gh_q() {
  local err rc=0
  err=$(mktemp)
  gh "$@" 2>"$err" || rc=$?
  [ "$rc" -eq 0 ] || cat "$err" >&2
  rm -f "$err"
  return "$rc"
}

join_lines() { printf '%s' "$1" | awk 'NF { printf "%s%s", (n++ ? "; " : ""), $0 }'; }

parse_target() {
  [[ "${1:-}" =~ ^[A-Za-z0-9._-]+/[A-Za-z0-9._-]+$ ]] || die "bad repo: ${1:-}"
  [[ "${2:-}" =~ ^[0-9]+$ ]] || die "bad PR number: ${2:-}"
  REPO=$1 PR=$2
}

lower() { printf '%s\n' "$1" | tr '[:upper:]' '[:lower:]'; }
norm() { lower "$1" | sed -E 's#(^|/)\.#\1#g'; }
deep() { printf '%s\n' "$1" | sed 's#\*\*/#*#g; s#^.#*/&#'; }

hit() {
  local g
  while IFS= read -r g; do
    # shellcheck disable=SC2254 # $g is a glob pattern on purpose
    [ -n "$g" ] && case "$1" in $g) return 0 ;; esac
  done <<<"$2"
  return 1
}

parse_policy() {
  jq -e 'type == "object" and (. as $o | all("owner_only", "owner_only_branches", "land_allow", "human_floor", "first_party_owners"; . as $k | ($o | has($k) | not) or ($o[$k] | type == "array" and all(type == "string"))))' <<<"$1" >/dev/null 2>&1 || return 1
  POLICY_PATHS=$(jq -r '(.owner_only // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_BRANCHES=$(jq -r '(.owner_only_branches // [])[]' <<<"$1") || return 1
  POLICY_ALLOW=$(jq -r '(.land_allow // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_FLOOR=$(jq -r '(.human_floor // [])[] | sub("^/"; "")' <<<"$1") || return 1
  GUARD_DEEP=$(deep "$GUARD
$(norm "$POLICY_FLOOR")")
  GUARD_DIRS_DEEP=$(deep "$GUARD_DIRS")
  CONTEXT_DEEP=$(deep "$CONTEXT_HOOKS")
  SENSITIVE_DEEP=$(deep "$SENSITIVE
$(norm "$POLICY_PATHS")")
}

read_policy() {
  local out err ref
  ref=$(jq -rn --arg r "$1" '$r | @uri') || return 1
  err=$(mktemp)
  if out=$(gh_q api "repos/$REPO/contents/.github/review-policy.json?ref=$ref" -H 'Accept: application/vnd.github.raw' 2>"$err"); then
    rm -f "$err"
    parse_policy "$out"
    return
  fi
  grep -q 'HTTP 404' "$err" && { rm -f "$err"; parse_policy '{}'; return; }
  cat "$err" >&2
  rm -f "$err"
  return 1
}

is_test() {
  local f=${2##*/}
  hit "/$1" "$INSTALLED_TREES" && return 1
  case "/${1%/*}/" in
    */test/* | */tests/* | */__tests__/* | */spec/* | */e2e/*) ;;
    *) return 1 ;;
  esac
  case "$f" in
    .*) return 1 ;;
    *_test.go | *_test.sh | *_test.py | test_*.py | *_test.rs | *.test.ts | *.test.tsx | *.test.js | *.test.mjs | *.spec.ts | *.spec.js) return 0 ;;
  esac
  return 1
}

class_of() {
  local p n base
  p=$(lower "$1")
  n=$(norm "$1")
  base=${p##*/}
  hit "/$n" "$GUARD_DEEP" && { echo guard; return; }
  case "/$n" in /hooks/* | /home/*) echo guard; return ;; esac
  hit "/$n" "$GUARD_DIRS_DEEP" && ! hit "/$n" "$CONTEXT_DEEP" && { echo guard; return; }
  hit "/$n" "$(deep "$LAND_SELF")" && ! hit "$p" "$LAND_EVALS" && { echo guard; return; }
  case "$p" in .github/actions/* | .github/workflows/*/*) echo workflow; return ;; esac
  case "$base" in action.yml | action.yaml) echo workflow; return ;; esac
  hit "/$n" "$SENSITIVE_DEEP" && { echo sensitive; return; }
  case "$p" in .github/workflows/*) echo plain-workflow; return ;; esac
  case " $BUILD_NAMES " in *" $base "*) echo build-config; return ;; esac
  case "$base" in
    package-lock.json | npm-shrinkwrap.json | pnpm-lock.yaml | bun.lockb | go.sum | go.work.sum | packages.lock.json | package.resolved | cargo.lock | yarn.lock | bun.lock | uv.lock | poetry.lock)
      echo build-config
      return
      ;;
    *.lock | *.lockfile | *.lock.* | *-lock.*)
      hit "/$p" "$INSTALLED_TREES" || { echo build-config; return; }
      ;;
  esac
  hit "$p" "$LAND_EVALS" && { echo test; return; }
  is_test "$p" "$1" && { echo test; return; }
  echo allow
}

owner_only_reasons() {
  local f c
  hit "$(norm "$1")" "$(norm "$OWNER_BRANCHES
$POLICY_BRANCHES")" && echo "team-mechanic or owner-only branch $1"
  printf '%s\n%s\n%s\n%s\n' "$POLICY_PATHS" "$POLICY_ALLOW" "$POLICY_BRANCHES" "$POLICY_FLOOR" | grep -q '^!' && echo "policy has a ! entry, which land does not support"
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    c=$(class_of "$f")
    case "$c" in
      guard | sensitive | workflow) echo "$c path $f" ;;
    esac
  done <<<"$2"
}

check_rows() {
  jq -r '
    [.statusCheckRollup[]? | {n:(.name // .context), w:(.workflowName // ""),
      j:((.detailsUrl // "" | capture("/actions/runs/[0-9]+/job/(?<j>[0-9]+)$").j)? // ""),
      r:((.detailsUrl // "" | capture("/actions/runs/(?<r>[0-9]+)(/|$)").r | tonumber)? // null),
      s:((.status // "COMPLETED") | ascii_upcase), c:((.conclusion // .state // "") | ascii_upcase)}] as $all
    | if ($all | length) == 0 then "no checks reported on the head" else
      ($all[] | . as $x
        | if $x.s != "COMPLETED" or ($x.c | IN("", "PENDING", "EXPECTED", "QUEUED")) then "pending: \($x.n)"
          elif $x.c | IN("SUCCESS", "NEUTRAL", "SKIPPED") then empty
          elif $x.c == "CANCELLED" and any($all[]; .n == $x.n and .w == $x.w and .c == "SUCCESS") then empty
          elif $x.c == "CANCELLED" and $x.w != "" and $x.r != null and any($all[]; .w == $x.w and .r != null and .r > $x.r) then empty
          elif $x.r != null and any($all[]; .n == $x.n and .w == $x.w and .c == "SUCCESS" and .r != null and .r > $x.r) then empty
          else "red: \($x.n) (\($x.c | ascii_downcase))\t\($x.j)" end)
      end' <<<"$1"
}

routing_only() {
  local ann
  ann=$(gh_q api --paginate "repos/$REPO/check-runs/$1/annotations") || return 1
  jq -s -e --arg codes "$ROUTING_CODES" '
    [.[][] | select(.annotation_level == "failure") | .message] as $m
    | any($m[]; test("^not auto-approved, labelled needs-human: (" + $codes + ")(, (" + $codes + "))*$"))
      and all($m[]; . == "Process completed with exit code 1." or test("^not auto-approved, labelled needs-human: (" + $codes + ")(, (" + $codes + "))*$"))' <<<"$ann" >/dev/null
}

check_reasons() {
  local line text job rows
  rows=$(check_rows "$1") || return 1
  while IFS= read -r line; do
    text=${line%%$'\t'*}
    job=""
    case "$line" in *$'\t'*) job=${line#*$'\t'} ;; esac
    if [ "$2" = 1 ] && [ "$text" = "red: claude-review / review (failure)" ] && [[ "$job" =~ ^[0-9]+$ ]] && routing_only "$job"; then
      continue
    fi
    printf '%s\n' "$text"
  done <<<"$rows"
}

ci_reviewed() {
  local events
  events=$(gh_q api --paginate "repos/$REPO/issues/$PR/events") || die "cannot read label events of $REPO#$PR"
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

closing_line() {
  grep -E "^[[:space:]]*$1([: ]|\$)" | tail -n 1
}

reviewer_report() {
  local id=${1:-} root meta jsonl report
  [ -n "$id" ] || { echo "a verdict needs --reviewer <agent-id> of the reviewer that wrote it" >&2; return 1; }
  id=${id#agent-}
  [[ "$id" =~ ^[A-Za-z0-9_-]{6,64}$ ]] || { echo "bad reviewer agent id '$1'" >&2; return 1; }
  root=${DNW_TRANSCRIPT_ROOT:-$HOME/.claude/projects}
  meta=$(find "$root" -maxdepth 5 -type f -name "agent-$id.meta.json" 2>/dev/null | head -n 1)
  [ -n "$meta" ] || { echo "no transcript for reviewer $id under $root" >&2; return 1; }
  [ "$(jq -r '.agentType // ""' "$meta" 2>/dev/null)" = reviewer ] || { echo "agent $id is not a reviewer card agent: a verdict must come from a read-only reviewer" >&2; return 1; }
  jsonl=${meta%.meta.json}.jsonl
  [ -r "$jsonl" ] || { echo "no transcript file for reviewer $id" >&2; return 1; }
  [ "$(jq -r '.finished // false' "$meta" 2>/dev/null)" = true ] || { echo "reviewer $id has not finished" >&2; return 1; }
  report=$(jq -rs '[.[] | select(.type == "assistant") | .message.content[]?] as $b
    | ([$b[] | select(.type == "tool_use" and .name == "SubagentHandback") | .input.message] | last)
      // ([$b[] | select(.type == "text") | .text] | last) // empty' "$jsonl" 2>/dev/null)
  [ -n "$report" ] || { echo "reviewer $id has no final report in its transcript" >&2; return 1; }
  printf '%s\n' "$report"
}

reviewer_reason() {
  local file=$1 report err k want got
  err=$(mktemp)
  report=$(reviewer_report "${2:-}" 2>"$err") || { cat "$err"; rm -f "$err"; return; }
  rm -f "$err"
  for k in 'Review scope' 'Reviewed head:' 'VERDICT'; do
    want=$(closing_line "$k" <"$file")
    got=$(closing_line "$k" <<<"$report")
    { [ -n "$got" ] && [ "$want" = "$got" ]; } || { echo "verdict '${k%:}' line does not match the final report of reviewer ${2:-}"; return; }
  done
}

cmd_report() {
  [ $# -eq 1 ] || die "usage: land.sh report <reviewer-agent-id>"
  reviewer_report "$1" || exit 1
}

verdict_gate() {
  local r
  r=$(verdict_reason "$1" "$2")
  [ -z "$r" ] || { echo "$r"; return; }
  reviewer_reason "$1" "$3"
}

has_queue() {
  local base=$1 out
  out=$(gh_q api graphql -f query='query($o:String!,$n:String!,$b:String!){repository(owner:$o,name:$n){mergeQueue(branch:$b){id}}}' \
    -f o="${REPO%%/*}" -f n="${REPO#*/}" -f b="$base") || die "cannot read the merge queue of $REPO"
  jq -e '.data.repository.mergeQueue != null' <<<"$out" >/dev/null
}

cmd_check() {
  parse_target "$@"
  shift 2
  local verdict="" reviewer="" view sha url state draft branch base ms labels files reasons owner mflag
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "usage: land.sh check <owner/repo> <pr> [--verdict <file> --reviewer <agent-id>]"
    case "$1" in
      --verdict) verdict=$2 ;;
      --reviewer) reviewer=$2 ;;
      *) die "usage: land.sh check <owner/repo> <pr> [--verdict <file> --reviewer <agent-id>]" ;;
    esac
    shift 2
  done
  [ -z "$reviewer" ] || [ -n "$verdict" ] || die "--reviewer needs --verdict <file>"
  # GitHub computes mergeability in the background after the base moves: https://docs.github.com/en/rest/pulls/pulls#get-a-pull-request
  local tries=${LAND_UNKNOWN_TRIES:-6} pause=${LAND_UNKNOWN_SLEEP:-10}
  while :; do
    view=$(gh_q pr view "$PR" -R "$REPO" --json url,state,isDraft,headRefOid,headRefName,baseRefName,mergeStateStatus,labels,statusCheckRollup,changedFiles) ||
      die "cannot read $REPO#$PR"
    [ "$(jq -r .mergeStateStatus <<<"$view")" = UNKNOWN ] || break
    tries=$((tries - 1))
    [ "$tries" -gt 0 ] || break
    sleep "$pause"
  done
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
  raw=$(gh_q api --paginate "repos/$REPO/pulls/$PR/files") || die "cannot read the files of $REPO#$PR"
  files=$(jq -r '.[] | .filename, (.previous_filename // empty)' <<<"$raw") || die "cannot parse the files of $REPO#$PR"
  listed=$(jq -s '[.[][]] | length' <<<"$raw") || die "cannot count the files of $REPO#$PR"
  expected=$(jq -r '.changedFiles' <<<"$view")
  read_policy "$base" || { echo "REFUSED: cannot read .github/review-policy.json on $base"; exit 1; }

  reasons=""
  [ "$state" = OPEN ] || reasons="PR is $state"
  [ "$draft" = false ] || reasons="$reasons${reasons:+; }PR is a draft"
  case "$ms" in
    CLEAN | HAS_HOOKS | BEHIND) ;;
    UNKNOWN) reasons="$reasons${reasons:+; }GitHub has not computed the merge state yet: run the check again" ;;
    *) reasons="$reasons${reasons:+; }merge state is $ms" ;;
  esac
  local c vr="" covered=0
  [ -z "$verdict" ] || vr=$(verdict_gate "$verdict" "$sha" "$reviewer")
  [ -z "$verdict" ] || [ -n "$vr" ] || covered=1
  c=$(check_reasons "$view" "$covered") || die "cannot parse the checks of $REPO#$PR"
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

  local cmds="" nh=0 wf=0 f
  printf '%s\n' "$labels" | grep -qx needs-human && nh=1
  while IFS= read -r f; do
    [ -n "$f" ] && [ "$(class_of "$f")" = plain-workflow ] && wf=1
  done <<<"$files"
  if [ "$wf" = 0 ] && [ "$nh" = 0 ] && printf '%s\n' "$labels" | grep -qx reviewed && ci_reviewed; then
    echo "review: CI applied REVIEWED"
  else
    [ -n "$verdict" ] || { echo "review: needs-human, a workflow edit or no CI REVIEWED; spawn a fresh reviewer on $sha and pass --verdict <file>"; echo "NEEDS-REVIEW $sha"; exit 3; }
    [ -z "$vr" ] || { echo "REFUSED: $vr"; exit 1; }
    echo "review: verdict PASS on $sha by reviewer $reviewer"
    if [ "$(lower "$REPO")" = "$DNW_REPO" ] && [ "$nh" = 1 ]; then
      cmds="review-pass $REPO $PR $sha $(printf '%q' "$verdict") ${reviewer#agent-}"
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

cmd_classify() {
  [ $# -ge 2 ] || die "usage: land.sh classify <policy-file> <path>..."
  local json
  json=$(cat "$1") || die "cannot read $1"
  parse_policy "$json" || die "bad policy file $1"
  shift
  local f
  for f in "$@"; do printf '%s %s\n' "$(class_of "$f")" "$f"; done
}

cmd_after() {
  parse_target "$@"
  [ $# -eq 2 ] || die "usage: land.sh after <owner/repo> <pr>"
  local rc=0 merged out
  pr-wait-merged "$REPO" "$PR" || rc=$?
  [ "$rc" -ne 1 ] || { echo "NOT-MERGED: $REPO#$PR was closed or dequeued"; exit 1; }
  [ "$rc" -eq 0 ] || { echo "WAIT-FAILED: $REPO#$PR timed out or gh failed (pr-wait-merged exit $rc); rerun after"; exit "$rc"; }
  merged=$(gh_q pr view "$PR" -R "$REPO" --json mergeCommit -q .mergeCommit.oid) || die "cannot read the merge commit of $REPO#$PR"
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
  classify) shift; cmd_classify "$@" ;;
  report) shift; cmd_report "$@" ;;
  *) die "usage: land.sh check <owner/repo> <pr> [--verdict <file> --reviewer <agent-id>] | land.sh report <reviewer-agent-id> | land.sh after <owner/repo> <pr> | land.sh classify <policy-file> <path>..." ;;
esac

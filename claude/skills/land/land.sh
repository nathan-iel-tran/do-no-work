#!/bin/bash
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
DNW_REPO=nathan-iel-tran/do-no-work
FILES_API_CAP=3000
CHECK="$(dirname "$SELF")/workflow-check.py"
PYTHON=${LAND_PYTHON:-python3}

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
words() { printf '%s\n' "$1" | tr -s '[:space:]' '\n'; }
GUARD=$(words 'claude/hooks/* githooks/* git-hooks/* husky/* pre-commit-config.yaml lefthook.yml lefthook.yaml
  settings.json settings.local.json settings.example.json managed-settings* *-guard* *_guard* *guardrail*
  *-gate* *_gate* *review-pass* *review-policy* *claude-review* *pr-size* skills/land/*
  github/workflows/review.yml codeowners github/rulesets/* github/settings.yml *gitleaks* *sandbox*')
SENSITIVE=$(words 'auth/* *auth.* *auth_* *auth-* *-auth* *_auth* *oauth* *login* *secret* *credential*
  *password* *passwd* *token* *session* *jwt* *crypto* *encrypt* *keychain* *keyring* *apikey* *api-key*
  *api_key* *admin-key* env env.* *.pem *.key *.p12 *id_rsa* *runner*compose* *compose*runner*
  *runner*setup* *setup*runner* *.plist launchd/* launchagents/* launchdaemons/* systemd/* *.service
  *.timer *.socket')

die() { echo "land: $*" >&2; exit 2; }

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
  jq -e 'type == "object" and all(.owner_only, .owner_only_branches, .land_allow, .human_floor, .audit_checks, .first_party_owners; . == null or (type == "array" and all(type == "string")))' <<<"$1" >/dev/null 2>&1 || return 1
  POLICY_PATHS=$(jq -r '(.owner_only // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_BRANCHES=$(jq -r '(.owner_only_branches // [])[]' <<<"$1") || return 1
  POLICY_ALLOW=$(jq -r '(.land_allow // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_FLOOR=$(jq -r '(.human_floor // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_AUDIT=$(jq -c '.audit_checks // []' <<<"$1") || return 1
  POLICY_FPO=$(jq -r '(.first_party_owners // []) | join(",")' <<<"$1") || return 1
  ALLOW=$(lower "$LAND_ALLOW
$POLICY_ALLOW")
  GUARD_DEEP=$(deep "$GUARD
$(norm "$POLICY_FLOOR")")
  SENSITIVE_DEEP=$(deep "$SENSITIVE
$(norm "$POLICY_PATHS")")
}

read_policy() {
  local out err ref
  ref=$(jq -rn --arg r "$1" '$r | @uri') || return 1
  err=$(mktemp)
  if out=$(gh api "repos/$REPO/contents/.github/review-policy.json?ref=$ref" -H 'Accept: application/vnd.github.raw' 2>"$err"); then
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
  case "/${1%/*}/" in
    */tests/* | */test/* | */__tests__/* | */testdata/* | */spec/* | */e2e/*) [ "$1" != "${1%/*}" ] && return 0 ;;
  esac
  case "${1##*/}" in *_test.* | *.test.* | *.spec.* | test_*.py | conftest.py) return 0 ;; esac
  return 1
}

class_of() {
  local p n
  p=$(lower "$1")
  n=$(norm "$1")
  hit "/$n" "$GUARD_DEEP" && { echo guard; return; }
  is_test "$p" && { echo test; return; }
  hit "/$n" "$SENSITIVE_DEEP" && { echo sensitive; return; }
  case "${p##*/}" in uv.lock | package-lock.json | npm-shrinkwrap.json | yarn.lock | pnpm-lock.yaml | go.sum | cargo.lock | poetry.lock | gemfile.lock | composer.lock) echo lockfile; return ;; esac
  case "$p" in
    .github/workflows/*.yml | .github/workflows/*.yaml) case "${p#.github/workflows/}" in */*) ;; *) echo workflow; return ;; esac ;;
  esac
  hit "$p" "$ALLOW" && { echo allow; return; }
  echo other
}

audit_ok() {
  jq -e --argjson names "$POLICY_AUDIT" '
    [.statusCheckRollup[]? | {n:(.name // .context // ""), c:((.conclusion // .state // "") | ascii_upcase), s:((.status // "COMPLETED") | ascii_upcase)}
      | select(.s == "COMPLETED" and .c == "SUCCESS")
      | select(if ($names | length) > 0 then (.n | IN($names[])) else (.n | test("audit|vuln|osv|dependency-review"; "i")) end)] | length > 0' <<<"$1" >/dev/null && echo 1 || echo 0
}

workflow_reason() {
  local f=$1 d entry name mb out rc
  entry=$(jq -c -s --arg f "$f" '[.[][] | select(.filename == $f)] | first // empty' <<<"$RAW") || entry=""
  [ -n "$entry" ] || { echo "workflow $f: renamed or removed"; return; }
  command -v "$PYTHON" >/dev/null 2>&1 || { echo "workflow $f: python3 missing"; return; }
  d=$(mktemp -d) || { echo "workflow $f: no temp directory"; return; }
  printf '%s\n' "$entry" > "$d/entry.json"
  name=$(jq -rn --arg n "${f##*/}" '$n | @uri')
  rc=0
  if [ "$(jq -r '.status // ""' "$d/entry.json")" = modified ]; then
    out=$(gh api "repos/$REPO/compare/$(jq -rn --arg r "$BASE_REF" '$r | @uri')...$HEAD_SHA" 2>/dev/null) &&
      mb=$(jq -r '.merge_base_commit.sha // ""' <<<"$out") || mb=""
    [[ "$mb" =~ ^[0-9a-f]{40}$ ]] || rc=1
    [ "$rc" = 0 ] && { gh api "repos/$REPO/contents/.github/workflows/$name?ref=$mb" -H 'Accept: application/vnd.github.raw' >"$d/base" 2>/dev/null || rc=1; }
  fi
  [ "$rc" = 0 ] && { gh api "repos/$REPO/contents/.github/workflows/$name?ref=$HEAD_SHA" -H 'Accept: application/vnd.github.raw' >"$d/head" 2>/dev/null || rc=1; }
  if [ "$rc" = 0 ]; then
    out=$("$PYTHON" -I "$CHECK" "$d/entry.json" "$d/base" "$d/head" "${REPO%%/*}" "$POLICY_FPO" 2>&1) || rc=$?
    [ -z "$out" ] || rc=1
  else
    out="merge base, base or head content unreadable"
  fi
  rm -rf "$d"
  [ "$rc" = 0 ] || echo "workflow $f: $(join_lines "${out:-checker failed}")"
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
      guard | sensitive) echo "$c path $f" ;;
      other) echo "not on the land allowlist: $f" ;;
      lockfile) [ "$AUDIT_OK" = 1 ] || echo "lockfile $f without a successful audit check" ;;
      workflow) workflow_reason "$f" ;;
    esac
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
  RAW=$raw HEAD_SHA=$sha BASE_REF=$base AUDIT_OK=$(audit_ok "$view")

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
  classify) shift; cmd_classify "$@" ;;
  *) die "usage: land.sh check <owner/repo> <pr> [--verdict <file>] | land.sh after <owner/repo> <pr> | land.sh classify <policy-file> <path>..." ;;
esac

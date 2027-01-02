#!/bin/bash
set -uo pipefail

SELF="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/$(basename "${BASH_SOURCE[0]}")"
DNW_REPO=nathan-iel-tran/do-no-work
FILES_API_CAP=3000
CARD_MARKER='<!-- intent-card -->'
ROUTING_CODES='t2|review_config|human_floor|unseen|size'
WORKFLOW_RE='^\.github/(actions|workflows)/|(^|/)action\.ya?ml$'
DETECT_RE='^\.github/workflows/[^/]+\.ya?ml$|(^|/)action\.ya?ml$'
HELPER="$(dirname "$SELF")/workflow_diff.py"

OWNER_BRANCHES='mechanic-fix-*
role-*'
words() { printf '%s\n' "$1" | tr -s '[:space:]' '\n'; }
VETO=$(words 'pre-commit-config.yaml lefthook.yml lefthook.yaml settings*.json managed-settings* *-guard* *_guard* *guardrail*
  *-gate* *_gate* *review-pass* *review-policy* *claude-review* *pr-size* *sandbox* *gitleaks*
  *allowlist* *allow-list* *allow_list* *egress* *firewall* pf.conf
  bin/team-lib.sh bin/repo-bootstrap bin/review-* bin/dnw-apply bin/callrec bin/team-security
  install.sh install.ps1 overlay-lib.sh install-manifest.sh
  codeowners github/rulesets/* github/settings.yml')
GUARD_DIRS=$(words 'claude/hooks/* claude/rules.d/* githooks/* git-hooks/* husky/*')
CONTEXT_HOOKS=$(words 'claude/hooks/team-chief-context.sh claude/hooks/team-context-budget.sh claude/hooks/compact-reinject.sh')
LAND_SELF='skills/land/*'
TEST_DIRS=$(words '*/tests/* */test/* */__tests__/*')
TEST_FILES=$(words '*_test.sh *_test.py *_test.go test_*.py *.test.ts *.test.tsx *.test.js *.test.jsx *.test.mjs *.test.cjs *.spec.ts *.spec.tsx *.spec.js *.spec.jsx')
TEST_ASK=$(words '*github* *hooks* *githooks* *husky* *claude* *fixture* *testdata* *snapshot* *workflow*
  *land* *review* *guard* *gate* *hook* *autonomy* *policy* *merge* *sandbox* *block_secrets* *block-secrets* *approver* *pr_size* *pr-size* *team_* *team-* *app_token* *app-token* *deny*')
LAND_EVALS='claude/skills/land/evals/*'
HOLD=$(words 'auth/* *auth.* *auth_* *auth-* *-auth* *_auth* *oauth* *login* *secret* *credential*
  *password* *passwd* *token* *session* *jwt* *crypto* *encrypt* *keychain* *keyring* *apikey* *api-key*
  *api_key* *admin-key* env envrc env.* *.pem *.key *.p12 *id_rsa* *id_ed25519* *id_ecdsa* *id_dsa* *.pfx *.jks *.keystore netrc npmrc pypirc pgpass *.env env-* env_* ssh/* authorized_keys* known_hosts *.tfvars *.p8 *.gpg *.asc *.ppk *kubeconfig* *runner*compose* *compose*runner*
  *runner*setup* *setup*runner* *.plist launchd/* launchagents/* launchdaemons/* systemd/* *.service
  *.timer *.socket migrations/* alembic/versions/* db/migrate/* *.sql')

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
  jq -e 'type == "object" and (. as $o | all("owner_only", "owner_only_branches", "land_allow", "human_floor", "first_party_owners", "approvers"; . as $k | ($o | has($k) | not) or ($o[$k] | type == "array" and all(type == "string"))))' <<<"$1" >/dev/null 2>&1 || return 1
  POLICY_PATHS=$(jq -r '(.owner_only // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_BRANCHES=$(jq -r '(.owner_only_branches // [])[]' <<<"$1") || return 1
  POLICY_ALLOW=$(jq -r '(.land_allow // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_FLOOR=$(jq -r '(.human_floor // [])[] | sub("^/"; "")' <<<"$1") || return 1
  POLICY_APPROVERS=$(jq -r '(.approvers // [])[]' <<<"$1") || return 1
  FLOOR_DEEP=$(deep "$(norm "$POLICY_FLOOR")")
  OWNER_DEEP=$(deep "$(norm "$POLICY_PATHS")")
  VETO_DEEP=$(deep "$VETO")
  GUARD_DIRS_DEEP=$(deep "$GUARD_DIRS")
  CONTEXT_DEEP=$(deep "$CONTEXT_HOOKS")
  LAND_SELF_DEEP=$(deep "$LAND_SELF")
  HOLD_DEEP=$(deep "$HOLD")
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

is_workflow() { [[ "$1" =~ $WORKFLOW_RE ]]; }

hold_only_by_name() {
  local g
  while IFS= read -r g; do
    [ -n "$g" ] || continue
    # shellcheck disable=SC2254 # $g is a glob pattern on purpose
    case "/$1" in $g) ;; *) continue ;; esac
    # shellcheck disable=SC2254 # $g is a glob pattern on purpose
    case "/${1##*/}" in $g) ;; *) return 1 ;; esac
  done <<<"$HOLD_DEEP"
  return 0
}

hold_directory() {
  local acc="" seg parts=()
  [ "${1%/*}" != "$1" ] || return 1
  IFS=/ read -r -a parts <<<"${1%/*}"
  for seg in "${parts[@]}"; do
    acc="$acc/$seg"
    hit "$acc" "$HOLD_DEEP" && return 0
    hit "$acc/" "$HOLD_DEEP" && return 0
  done
  return 1
}

is_test_file() {
  hit "/$1" "$TEST_ASK" && return 1
  hit "/$1" "$TEST_DIRS" || return 1
  hit "${1##*/}" "$TEST_FILES" || return 1
  ! hold_directory "$1" && hold_only_by_name "$1"
}

tier_of() {
  local p n
  p=$(lower "$1")
  n=$(norm "$1")
  hit "/$n" "$OWNER_DEEP" && { echo hold; return; }
  case "$p" in
    .github/workflows/*/*) hit "/$n" "$HOLD_DEEP" && { echo hold; return; } ;;
    .github/workflows/*.yml | .github/workflows/*.yaml | .github/actions/action.yml | .github/actions/action.yaml | .github/actions/*/action.yml | .github/actions/*/action.yaml) ;;
    *) is_test_file "$n" || { hit "/$n" "$HOLD_DEEP" && { echo hold; return; }; } ;;
  esac
  hit "/$n" "$FLOOR_DEEP" && { echo veto; return; }
  is_workflow "$p" && [[ "$p" =~ \.ya?ml$ ]] && { echo auto; return; }
  case "/$n" in /hooks/* | /home/*) echo veto; return ;; esac
  hit "/$n" "$GUARD_DIRS_DEEP" && ! hit "/$n" "$CONTEXT_DEEP" && { echo veto; return; }
  hit "/$n" "$VETO_DEEP" && { echo veto; return; }
  hit "/$n" "$LAND_SELF_DEEP" && ! hit "$p" "$LAND_EVALS" && { echo veto; return; }
  echo auto
}

fetch_file() {
  local p
  p=$(jq -rn --arg p "$1" '$p | split("/") | map(@uri) | join("/")') || return 1
  gh api "repos/$REPO/contents/$p?ref=$2" -H 'Accept: application/vnd.github.raw' >"$3" 2>/dev/null
}

merge_base() {
  local b
  b=$(jq -rn --arg r "$1" '$r | @uri') || return 1
  gh api "repos/$REPO/compare/$b...$2?per_page=1" --jq .merge_base_commit.sha 2>/dev/null
}

workflow_tier() {
  local f=$1 st=$2 prev=$3 mb=$4 sha=$5 dir=$6 bp=$1 out
  case "$st" in
    added | removed) printf 'hold\tworkflow file %s\n' "$st"; return ;;
    renamed) bp=$prev ;;
  esac
  [[ "$(lower "$bp")" =~ $DETECT_RE ]] && [[ "$(lower "$f")" =~ $DETECT_RE ]] || { printf 'hold\trenamed to or from a path that is not a workflow\n'; return; }
  if ! fetch_file "$bp" "$mb" "$dir/base.yml" || ! fetch_file "$f" "$sha" "$dir/head.yml"; then
    printf 'hold\tcannot fetch the workflow at the merge base and the head\n'
    return
  fi
  out=$(python3 -E "$HELPER" "$dir/base.yml" "$dir/head.yml" "$f" 2>/dev/null) || { printf 'hold\tcannot parse the workflow at the merge base or the head\n'; return; }
  [ "$st" != renamed ] || printf 'veto\tfile renamed\n'
  [ -z "$out" ] || printf '%s\n' "$out"
}

weakening() {
  local rows f st prev mb="" dir t why lines stop
  rows=$(jq -r --arg re "$DETECT_RE" '.[] | select([.filename, (.previous_filename // "")] | any(test($re; "i"))) | [.filename, (.status // ""), (.previous_filename // "")] | join("\t")' <<<"$1") || return 1
  [ -n "$rows" ] || return 0
  dir=$(mktemp -d) || return 1
  stop=""
  if ! python3 -E "$HELPER" --check 2>/dev/null; then
    stop="no YAML parser (python3 with PyYAML)"
  else
    mb=$(merge_base "$2" "$3") || mb=""
    [[ "$mb" =~ ^[0-9a-f]{40}$ ]] || stop="cannot find the merge base"
  fi
  while IFS=$'\t' read -r f st prev; do
    if [ -n "$stop" ]; then
      lines=$(printf 'hold\t%s\n' "$stop")
    else
      lines=$(workflow_tier "$f" "$st" "$prev" "$mb" "$3" "$dir")
    fi
    while IFS=$'\t' read -r t why; do
      [ -n "$t" ] || continue
      printf '%s\t%s %s (%s)\n' "$t" "$([ "$t" = hold ] && echo workflow-credentials || echo workflow-weakening)" "$f" "$why"
    done <<<"$lines"
  done <<<"$rows"
  rm -rf "$dir"
}

tier_scan() {
  local f t
  hit "$(norm "$1")" "$(norm "$OWNER_BRANCHES
$POLICY_BRANCHES")" && printf 'veto\tteam-mechanic or owner-only branch %s\n' "$1"
  grep -q '^!' <<<"$POLICY_PATHS
$POLICY_ALLOW
$POLICY_BRANCHES
$POLICY_FLOOR" && printf 'hold\tpolicy has a ! entry, which land does not support\n'
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    t=$(tier_of "$f")
    [ "$t" = auto ] || printf '%s\t%s path %s\n' "$t" "$t" "$f"
  done <<<"$2"
  weakening "$3" "$4" "$5"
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

only_review_check_not_green() {
  jq -e '[.statusCheckRollup[]?
      | select(((.status // "COMPLETED") | ascii_upcase) != "COMPLETED" or ((.conclusion // .state // "") | ascii_upcase | IN("SUCCESS", "NEUTRAL", "SKIPPED") | not))
      | (.name // .context)] as $bad
    | ($bad | length) > 0 and all($bad[]; . == "claude-review / review")' <<<"$1" >/dev/null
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

CHAIN_MAX=5
CHAIN_FILES_CAP=300
CHAIN_HEADER='Review chain:'
DELTA_RE='^Review scope: delta since ([0-9a-f]{40})$'
OPUS_RE='^Reviewer model: (claude-)?opus[-0-9a-z._]*$'
VERDICTS=()

expand_verdicts() {
  local f dir line
  VERDICTS=()
  for f in "$@"; do
    if [ -r "$f" ] && [ "$(head -n 1 "$f")" = "$CHAIN_HEADER" ]; then
      dir=$(dirname "$f")
      while IFS= read -r line; do
        [ -n "$line" ] || continue
        case "$line" in /*) VERDICTS+=("$line") ;; *) VERDICTS+=("$dir/$line") ;; esac
      done < <(tail -n +2 "$f")
    else
      VERDICTS+=("$f")
    fi
  done
  [ "${#VERDICTS[@]}" -gt 0 ] || die "the chain file lists no verdict files"
}

verdict_head() { grep -E '^[[:space:]]*Reviewed head:' "$1" | tail -n 1 | sed -E 's/^[[:space:]]*Reviewed head:[[:space:]]*//; s/[[:space:]]+$//'; }
verdict_line() { grep -E "$2" "$1" | tail -n 1; }

compare_pair() {
  local out
  out=$(gh api --paginate "repos/$REPO/compare/$1...$2?per_page=100" 2>/dev/null) || return 1
  CMP_STATUS=$(jq -s -r '.[0].status // ""' <<<"$out") || return 1
  CMP_COUNT=$(jq -s '[.[].files[]?] | length' <<<"$out") || return 1
  CMP_FILES=$(jq -s -r '.[].files[]? | .filename, (.previous_filename // empty)' <<<"$out") || return 1
}

chain_delta_reason() {
  local i=$1 prev=$2 head=$3 p t
  compare_pair "$prev" "$head" || { echo "cannot compare $prev...$head on GitHub for chain link $i"; return; }
  [ "$CMP_STATUS" = ahead ] || { echo "chain link $i head $head is not ahead of its base $prev (compare says '${CMP_STATUS:-none}')"; return; }
  [ "$CMP_COUNT" -lt "$CHAIN_FILES_CAP" ] || { echo "chain link $i delta has $CHAIN_FILES_CAP or more files ($CMP_COUNT listed), so a guard or hold path cannot be ruled out"; return; }
  while IFS= read -r p; do
    [ -n "$p" ] || continue
    if is_workflow "$(lower "$p")"; then t=workflow; else t=$(tier_of "$p"); fi
    [ "$t" = auto ] || { echo "chain link $i touches $p (tier $t): a guard, hold or workflow path keeps a fresh full review"; return; }
  done <<<"$CMP_FILES"
}

chain_ledger_reason() {
  local dir=$HOME/.claude/verdicts name=${REPO#*/} f h
  [ -d "$dir" ] || return 0
  for f in "$dir"/"$name"-"$PR"-*.md; do
    [ -f "$f" ] || continue
    [ "$(verdict_line "$f" '^[[:space:]]*VERDICT([: ]|$)')" = "VERDICT: BLOCK" ] || continue
    h=$(verdict_head "$f")
    [[ "$h" =~ ^[0-9a-f]{40}$ ]] || { h=${f##*/}; h=${h%.md}; h=${h##*-}; }
    compare_pair "$h" "$1" || { echo "cannot compare the earlier BLOCK ${f##*/} ($h) with chain link 1"; return; }
    case "$CMP_STATUS" in
      ahead | identical) ;;
      *) echo "earlier BLOCK ${f##*/} is not before the chain's full review $1 (compare says '${CMP_STATUS:-none}'): a BLOCK restarts the chain, run a new full review of the head"; return ;;
    esac
  done
}

chain_reason() {
  local sha=$1 i=0 prev="" f head v scope m b r
  shift
  [ "$#" -le "$CHAIN_MAX" ] || { echo "the review chain has $# links, over the limit of $CHAIN_MAX: run a new full review of the head"; return; }
  for f in "$@"; do
    i=$((i + 1))
    [ -r "$f" ] || { echo "cannot read verdict file $f"; return; }
    head=$(verdict_head "$f")
    v=$(verdict_line "$f" '^[[:space:]]*VERDICT([: ]|$)')
    scope=$(verdict_line "$f" '^[[:space:]]*Review scope([: ]|$)')
    [ "$v" != "VERDICT: BLOCK" ] || [ "$i" -eq 1 ] || { echo "chain link $i is VERDICT: BLOCK: a BLOCK restarts the chain, run a new full review of the head"; return; }
    [ "$v" = "VERDICT: PASS" ] || { echo "chain link $i is '${v:-missing}', not VERDICT: PASS"; return; }
    [[ "$head" =~ ^[0-9a-f]{40}$ ]] || { echo "chain link $i has no full 'Reviewed head:' line"; return; }
    if [ "$i" -eq 1 ]; then
      [ "$scope" = "Review scope: full" ] || { echo "chain link 1 scope is '${scope:-missing}': a chain starts with a Review scope: full PASS"; return; }
      r=$(chain_ledger_reason "$head")
      [ -z "$r" ] || { echo "$r"; return; }
    else
      [[ "$scope" =~ $DELTA_RE ]] || { echo "chain link $i scope is '${scope:-missing}', not Review scope: delta since <sha>"; return; }
      b=${BASH_REMATCH[1]}
      [ "$b" = "$prev" ] || { echo "chain link $i is a delta since $b but link $((i - 1)) reviewed $prev: gap or wrong base"; return; }
      [ "$head" != "$prev" ] || { echo "chain link $i reviewed $head, which is not newer than link $((i - 1))"; return; }
      m=$(verdict_line "$f" '^Reviewer model:')
      [[ "$m" =~ $OPUS_RE ]] || { echo "chain link $i has no 'Reviewer model: opus' line (found '${m:-none}'): only Opus delta reviews count"; return; }
      r=$(chain_delta_reason "$i" "$prev" "$head")
      [ -z "$r" ] || { echo "$r"; return; }
    fi
    if [ "$head" != "$sha" ]; then
      compare_pair "$head" "$sha" || { echo "cannot compare $head...$sha on GitHub for chain link $i"; return; }
      case "$CMP_STATUS" in
        ahead | identical) ;;
        *) echo "chain link $i head $head is not an ancestor of the PR head $sha (compare says '${CMP_STATUS:-none}')"; return ;;
      esac
    fi
    prev=$head
  done
  [ "$prev" = "$sha" ] || echo "the last link reviewed $prev, the PR head is $sha: review the head"
}

CARRY_MAX=5
CARRY_GIT_MIN=238
CARRY_ATTR_RE='(^|[[:space:]])[-!]?merge([=[:space:]]|$)'
CARRY_ENV=()

carry_git() { "${CARRY_ENV[@]}" GIT_DIR="$CARRY_DIR/repo" git -c core.hooksPath=/dev/null -c "credential.helper=!gh auth git-credential" "$@"; }

carry_setup() {
  local v keep=() e
  v=$(git version 2>/dev/null | sed -nE 's/^git version ([0-9]+)\.([0-9]+).*/\1\2/p') || return 1
  [[ "$v" =~ ^[0-9]+$ ]] && [ "$v" -ge "$CARRY_GIT_MIN" ] || { echo "git is older than 2.38, so git merge-tree --write-tree is missing"; return 1; }
  for e in GH_TOKEN GITHUB_TOKEN GH_HOST GH_ENTERPRISE_TOKEN HTTPS_PROXY https_proxy ALL_PROXY all_proxy NO_PROXY no_proxy SSL_CERT_FILE SSL_CERT_DIR; do
    [ -z "${!e:-}" ] || keep+=("$e=${!e}")
  done
  CARRY_ENV=(env -i "PATH=$PATH" "HOME=$CARRY_DIR" "XDG_CONFIG_HOME=$CARRY_DIR" "GH_CONFIG_DIR=${GH_CONFIG_DIR:-${XDG_CONFIG_HOME:-$HOME/.config}/gh}"
    GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null GIT_CONFIG_NOSYSTEM=1 GIT_NO_REPLACE_OBJECTS=1 GIT_TERMINAL_PROMPT=0 ${keep[@]+"${keep[@]}"})
  "${CARRY_ENV[@]}" git init -q --bare --template= "$CARRY_DIR/repo" >/dev/null 2>&1 || { echo "cannot create a scratch repository"; return 1; }
}

carry_merge_reason() {
  local cur=$1 p1=$2 p2=$3 rc=0 out tree c
  for c in "$p1" "$p2" "$cur"; do
    rc=0
    carry_git grep -a -q -E "$CARRY_ATTR_RE" "$c" -- ':(glob)**/.gitattributes' >/dev/null 2>&1 || rc=$?
    [ "$rc" -eq 1 ] || { echo "a .gitattributes in $c sets a merge attribute (or cannot be read), which can settle conflicts silently"; return; }
  done
  rc=0
  carry_git merge-base --is-ancestor "$p2" refs/carry/base 2>/dev/null || rc=$?
  [ "$rc" -eq 0 ] || { echo "merge $cur takes $p2, which is not on the base branch as GitHub has it now (or cannot be read)"; return; }
  rc=0
  out=$(carry_git merge-tree --write-tree --no-messages "$p1" "$p2" 2>/dev/null) || rc=$?
  [ "$rc" -ne 1 ] || { echo "merge $cur needs a conflict resolved by hand"; return; }
  [ "$rc" -eq 0 ] || { echo "cannot redo merge $cur"; return; }
  tree=${out%%$'\n'*}
  [ "$tree" = "$(carry_git rev-parse --verify -q "$cur^{tree}" 2>/dev/null)" ] || { echo "merge $cur: its tree differs from the merge of its two parents redone here"; return; }
}

carry_inner() {
  local a=$1 h=$2 view head base tip r url cur line n=0 p1 p2 rc
  carry_setup || return
  view=$(gh_q pr view "$PR" -R "$REPO" --json headRefOid,headRefName,baseRefName,changedFiles) || { echo "cannot read $REPO#$PR"; return; }
  [ "$(jq -r .headRefOid <<<"$view")" = "$h" ] || { echo "$h is not the current head of $REPO#$PR"; return; }
  base=$(jq -r .baseRefName <<<"$view")
  [[ "$base" =~ ^[A-Za-z0-9._/-]+$ ]] && [[ "$base" != -* ]] && [[ "$base" != *..* ]] || { echo "unusable base branch name"; return; }
  tip=$(gh_q api "repos/$REPO/git/ref/heads/$base" --jq .object.sha) || { echo "cannot read the tip of $base on GitHub"; return; }
  [[ "$tip" =~ ^[0-9a-f]{40}$ ]] || { echo "cannot read the tip of $base on GitHub"; return; }
  r=$(chain_ledger_reason "$a")
  [ -z "$r" ] || { echo "$r"; return; }
  rc=0
  load_tier "$(jq -r .headRefName <<<"$view")" "$base" "$h" "$(jq -r .changedFiles <<<"$view")" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq 0 ] || { echo "cannot classify the files of the PR"; return; }
  [ "$PR_TIER" = auto ] || { echo "the PR is tier $PR_TIER: a guard or hold path keeps a fresh full review of the head"; return; }
  [ "$PR_WF" = 0 ] || { echo "the PR changes a workflow or local action: it keeps a fresh full review of the head"; return; }
  url=${LAND_GIT_URL:-https://${GH_HOST:-github.com}/$REPO.git}
  carry_git fetch -q --no-tags --no-write-fetch-head "$url" "+refs/pull/$PR/head:refs/carry/head" "+refs/heads/$base:refs/carry/base" >/dev/null 2>&1 || { echo "cannot fetch the PR head and $base from GitHub"; return; }
  [ "$(carry_git rev-parse --verify -q refs/carry/head 2>/dev/null)" = "$h" ] || { echo "the PR head fetched from GitHub is not $h"; return; }
  [ "$(carry_git rev-parse --verify -q refs/carry/base 2>/dev/null)" = "$tip" ] || { echo "the $base tip fetched is not the tip GitHub reports ($tip): run the check again"; return; }
  cur=$h
  while [ "$cur" != "$a" ]; do
    n=$((n + 1))
    [ "$n" -le "$CARRY_MAX" ] || { echo "more than $CARRY_MAX merges between $a and $h"; return; }
    line=$(carry_git rev-list --parents -n 1 "$cur" 2>/dev/null) || { echo "cannot read commit $cur"; return; }
    set -- $line
    [ "$#" -eq 3 ] && [ "$1" = "$cur" ] || { echo "commit $cur is not a two-parent merge, so $h is not $a plus clean merges"; return; }
    p1=$2 p2=$3
    r=$(carry_merge_reason "$cur" "$p1" "$p2")
    [ -z "$r" ] || { echo "$r"; return; }
    cur=$p1
  done
  echo "CARRY-OK $n"
}

carry_reason() {
  local out
  CARRY_DIR=$(mktemp -d) || { echo "no temporary directory"; return; }
  out=$(carry_inner "$1" "$2")
  rm -rf "$CARRY_DIR"
  printf '%s\n' "$out" | tail -n 1
}

verdict_pass_line() {
  local a
  a=$(verdict_head "${VERDICTS[0]}")
  if [ "${#VERDICTS[@]}" -eq 1 ] && [ "$a" != "$1" ]; then
    echo "review: verdict PASS was for $a, carried over clean merges of the base branch to $1"
  else
    echo "review: verdict PASS on $1"
  fi
}

verdicts_reason() {
  local sha=$1
  shift
  [ "$#" -gt 1 ] || { verdict_reason "$1" "$sha"; return; }
  chain_reason "$sha" "$@"
}

verdict_reason() {
  local file=$1 sha=$2 head v scope c
  [ -r "$file" ] || { echo "cannot read verdict file $file"; return; }
  head=$(verdict_head "$file")
  v=$(grep -E '^[[:space:]]*VERDICT([: ]|$)' "$file" | tail -n 1)
  [ "$v" = "VERDICT: PASS" ] || { echo "reviewer verdict is '${v:-missing}', not VERDICT: PASS"; return; }
  scope=$(grep -E '^[[:space:]]*Review scope([: ]|$)' "$file" | tail -n 1)
  [ "$scope" = "Review scope: full" ] || { echo "verdict scope is '${scope:-missing}', not Review scope: full: a delta re-review never clears the merge, run a full-diff review of the head"; return; }
  [ "$head" = "$sha" ] && return
  [[ "$head" =~ ^[0-9a-f]{40}$ ]] || { echo "verdict is for another head (${head:-none}), head is $sha: re-review"; return; }
  c=$(carry_reason "$head" "$sha")
  case "$c" in
    "CARRY-OK "*) ;;
    *) echo "verdict is for another head ($head), head is $sha: re-review (carry over clean base merges refused: ${c:-no result})" ;;
  esac
}

REVIEW_CAP=3
PRIOR_RE='^[[:space:]]*Prior:[[:space:]]+[^[:space:]]+[[:space:]]+(fixed|open|disputed)[[:space:]]*$'

same_change() {
  local out
  out=$(gh_q pr view "$1" -R "$REPO" --json title,headRefName,createdAt,files) || die "cannot read $REPO#$1 for the review ledger"
  local rc=0
  jq -e --arg ct "$CUR_TID" --arg cb "$CUR_BRANCH" --arg cbid "$CUR_BID" --arg cc "$CUR_CREATED" --argjson cf "$CUR_FILES" '
    ((.title | ascii_downcase | capture("^\\[(?<i>[^\\]]+)\\]") | .i) // "") as $tid
    | ((.headRefName | ascii_downcase | capture("^(?<i>[a-z]+-[0-9]+)") | .i) // "") as $bid
    | ([$tid, $bid] | map(select(. != ""))) as $mine
    | ([$ct, $cbid] | map(select(. != ""))) as $theirs
    | ([.files[].path] | unique) as $of
    | (($cf | unique) as $cu | ($of | map(select(. as $p | $cu | index($p))) | length) as $shared
      | ([($of | length), ($cu | length)] | min) as $min
      | (try (($cc | fromdateiso8601) as $now | (.createdAt | fromdateiso8601) as $then
          | $then <= $now and ($now - $then) <= 14 * 86400) catch false) as $recent
      | ($recent and $min > 0 and $shared * 2 > $min)) as $overlap
    | ($mine | any(. as $i | $theirs | index($i))) or (.headRefName | ascii_downcase) == $cb or $overlap' <<<"$out" >/dev/null || rc=$?
  [ "$rc" -le 1 ] || die "cannot compare $REPO#$1 with $REPO#$PR for the review ledger"
  [ "$rc" -eq 0 ]
}

block_ledger() {
  local dir=$HOME/.claude/verdicts name=${REPO#*/} f base rest n v vf skip seen=" "
  LEDGER_FILES=""
  LEDGER_COUNT=0
  [ -d "$dir" ] || { echo "ledger: no verdict directory at $dir, no earlier BLOCKs counted"; return 0; }
  for f in "$dir"/"$name"-*.md; do
    [ -f "$f" ] || continue
    skip=0
    for vf in ${VERDICTS[@]+"${VERDICTS[@]}"}; do [ ! "$f" -ef "$vf" ] || skip=1; done
    [ "$skip" = 0 ] || continue
    base=${f##*/}
    rest=${base#"$name"-}
    [[ "$rest" =~ ^[0-9] ]] || continue
    v=$(grep -E '^[[:space:]]*VERDICT([: ]|$)' "$f" | tail -n 1)
    [ "$v" != "VERDICT: PASS" ] || continue
    [[ "$rest" =~ ^([0-9]+)-[0-9a-f]{7}\.md$ ]] || { echo "REFUSED: $base is not named <repo>-<pr>-<sha7>.md and is not a PASS, so it cannot be attributed to a change; rename or remove it"; exit 1; }
    n=${BASH_REMATCH[1]}
    if [ "$n" != "$PR" ]; then
      case "$seen" in
        *" $n:yes "*) ;;
        *" $n:no "*) continue ;;
        *) if same_change "$n"; then seen="$seen$n:yes "; else seen="$seen$n:no "; continue; fi ;;
      esac
    fi
    if [ "$v" != "VERDICT: BLOCK" ]; then
      echo "REFUSED: cannot parse the verdict in $base (last VERDICT line: '${v:-none}'); fix or remove the file"
      exit 1
    fi
    LEDGER_FILES="$LEDGER_FILES${LEDGER_FILES:+, }$base"
    LEDGER_COUNT=$((LEDGER_COUNT + 1))
  done
}

review_ledger() {
  local verdict=$1 priors
  CUR_TID=$(printf '%s\n' "$2" | tr '[:upper:]' '[:lower:]' | sed -nE 's/^\[([^]]+)\].*/\1/p' | head -n 1)
  CUR_BRANCH=$(lower "$3")
  CUR_BID=$(printf '%s\n' "$CUR_BRANCH" | sed -nE 's/^([a-z]+-[0-9]+).*/\1/p' | head -n 1)
  CUR_CREATED=$4
  CUR_FILES=$(printf '%s\n' "$5" | jq -R . | jq -s .) || die "cannot read the files of $REPO#$PR"
  block_ledger
  [ "$LEDGER_COUNT" -gt 0 ] || return 0
  if [ "$LEDGER_COUNT" -ge "$REVIEW_CAP" ]; then
    local o=${LAND_CAP_OVERRIDE:-}
    o=$(lower "$o")
    if [ -n "$o" ] && { [ "$o" = "$CUR_TID" ] || [ "$o" = "$CUR_BID" ]; }; then
      echo "ledger: review cap override for $o ($LEDGER_COUNT BLOCKs: $LEDGER_FILES)"
    else
      echo "REFUSED: review cap reached ($LEDGER_COUNT BLOCKs: $LEDGER_FILES); owner go needed"
      exit 1
    fi
  fi
  [ -n "$verdict" ] || return 0
  [ -r "$verdict" ] || die "cannot read verdict file $verdict"
  priors=$(grep -E "$PRIOR_RE" "$verdict" | sed -E 's/^[[:space:]]*Prior:[[:space:]]+([^[:space:]]+).*/\1/' | sort -u | wc -l | tr -d ' ')
  [ "$priors" -ge "$LEDGER_COUNT" ] ||
    { echo "REFUSED: the change has $LEDGER_COUNT earlier BLOCK verdicts ($LEDGER_FILES) and the verdict has $priors distinct 'Prior: <id> fixed|open|disputed' lines: add one per earlier BLOCK verdict"; exit 1; }
}

has_queue() {
  local base=$1 out
  out=$(gh_q api graphql -f query='query($o:String!,$n:String!,$b:String!){repository(owner:$o,name:$n){mergeQueue(branch:$b){id}}}' \
    -f o="${REPO%%/*}" -f n="${REPO#*/}" -f b="$base") || die "cannot read the merge queue of $REPO"
  jq -e '.data.repository.mergeQueue != null' <<<"$out" >/dev/null
}

pass_time() {
  local out
  out=$(gh_q api --paginate "repos/$REPO/commits/$1/statuses") || return 1
  jq -s -r '[.[][] | select(.context == "independent-review" and .state == "success" and .creator.type == "User") | .created_at] | max // ""' <<<"$out"
}

approvers() { printf '%s\n' "$POLICY_APPROVERS" | awk 'NF'; }

card_state() {
  local ap tr
  ap=$(printf '%s\n' "$2" | jq -Rn '[inputs | ascii_downcase | select(. != "")]') || return 1
  tr=$(printf '%s\n' "$5" | jq -Rn '[inputs | ascii_downcase | select(. != "")]') || return 1
  jq -s --arg sha "$3" --arg pass "$4" --arg marker "$CARD_MARKER" --argjson ap "$ap" --argjson tr "$tr" '
    def kv($b; $k): ($b | gsub("\r"; "") | split("\n") | map(select(startswith($k + ": ")) | .[($k | length) + 2:] | sub("\\s+$"; ""))[0] // "");
    def eff: if .updated_at != .created_at then .updated_at else .created_at end;
    def is_card: (.body | startswith($marker)) and (.user.login | ascii_downcase | IN($tr[]));
    [.[][]] as $c
    | ([$c[] | select(is_card)] | sort_by(.created_at) | last) as $card
    | if $card == null then {card: false} else
      ($card.id | tostring) as $id
      | [$c[] | select((.body | startswith("<!-- owner-reply -->")) and .updated_at == .created_at and (.user.login | ascii_downcase | IN($ap[])))
          | {id, t: .created_at, d: kv(.body; "Decision"), c: kv(.body; "Card"), h: kv(.body; "Head")}] as $r
      | ([$r[] | select(.d == "go" and .c == $id and .t > ($card | eff)) | .t] | max) as $go
      | ([$r[] | select((.d == "no" or .d == "veto") and .c == $id and .t > ($go // $card.created_at))] | first) as $veto
      | ([$c[] | select(is_card and .id != $card.id) | (.id | tostring)] | . as $old
          | [$r[] | select((.d == "no" or .d == "veto") and (.c | IN($old[])))] | first) as $pv
      | {card: true, id: $id, go: ($go != null and $veto == null), vetoed: ($veto != null or ($go == null and $pv != null)), veto_id: ($veto.id // $pv.id // ""),
         yes: ($pass != "" and any($r[]; .d == "yes" and .h == $sha and .t > $pass)),
         files: (kv($card.body; "Files") | split(",") | map(sub("^\\s+"; "") | sub("\\s+$"; "")) | map(select(. != "")))}
      end' <<<"$1"
}

card_outside() {
  local f out=""
  while IFS= read -r f; do
    [ -n "$f" ] || continue
    hit "$f" "$2" || out="$out${out:+, }$f"
  done <<<"$1"
  printf '%s' "$out"
}

require_reviewer() {
  [ -n "$1" ] || { echo "REFUSED: review-pass needs the reviewer agent id: run the check again with --reviewer <agent-id> (the id the Agent tool returned for the final-head reviewer)"; exit 1; }
  [[ "$1" =~ ^[A-Za-z0-9_-]{6,64}$ ]] || { echo "REFUSED: bad reviewer agent id '$1': use the id the Agent tool returned (6 to 64 letters, digits, _ or -)"; exit 1; }
}

load_tier() {
  local branch=$1 base=$2 sha=$3 expected=$4 raw fjson listed lines f
  raw=$(gh_q api --paginate "repos/$REPO/pulls/$PR/files") || { echo "land: cannot read the files of $REPO#$PR" >&2; return 2; }
  fjson=$(jq -s '[.[][]]' <<<"$raw") || { echo "land: cannot parse the files of $REPO#$PR" >&2; return 2; }
  f=$(jq -r '.[] | .filename, (.previous_filename // empty)' <<<"$fjson") || { echo "land: cannot parse the files of $REPO#$PR" >&2; return 2; }
  listed=$(jq length <<<"$fjson") || { echo "land: cannot count the files of $REPO#$PR" >&2; return 2; }
  read_policy "$base" || { echo "REFUSED: cannot read .github/review-policy.json on $base"; return 1; }

  local tier=auto
  lines=$(tier_scan "$branch" "$f" "$fjson" "$base" "$sha") || { echo "land: cannot classify the files of $REPO#$PR" >&2; return 2; }
  if jq -e 'any(.[]; (.filename, (.previous_filename // "")) | test("[\u0001-\u001f\u007f]"))' <<<"$fjson" >/dev/null; then
    lines="$lines
hold	a file name contains a control character"
  fi
  if [ "$listed" != "$expected" ] || [ "$listed" -eq 0 ] || [ "$listed" -ge "$FILES_API_CAP" ]; then
    lines="$lines
hold	$listed files listed of $expected changed, so owner-only paths cannot be ruled out"
  fi
  grep -q "^veto$(printf '\t')" <<<"$lines" && tier=veto
  grep -q "^hold$(printf '\t')" <<<"$lines" && tier=hold
  PR_FILES=$f PR_TIER=$tier PR_WF=0
  PR_WHY=$(join_lines "$(printf '%s\n' "$lines" | cut -s -f2-)")
  jq -e --arg re "$WORKFLOW_RE" 'any(.[]; [.filename, (.previous_filename // "")] | any(test($re; "i")))' <<<"$fjson" >/dev/null && PR_WF=1
  return 0
}

cmd_check() {
  parse_target "$@"
  shift 2
  local verdict="" reviewer="" view sha url state draft branch base ms labels files reasons vargs="" vraw=()
  while [ $# -gt 0 ]; do
    [ $# -ge 2 ] || die "usage: land.sh check <owner/repo> <pr> [--verdict <file>]... [--reviewer <agent-id>]"
    case "$1" in
      --verdict) vraw+=("$2"); vargs="$vargs${vargs:+ }$(printf '%q' "$2")" ;;
      --reviewer) reviewer=$2 ;;
      *) die "usage: land.sh check <owner/repo> <pr> [--verdict <file>]... [--reviewer <agent-id>]" ;;
    esac
    shift 2
  done
  if [ "${#vraw[@]}" -gt 0 ]; then
    expand_verdicts "${vraw[@]}"
    verdict=${VERDICTS[0]}
  fi
  # GitHub computes mergeability in the background after the base moves: https://docs.github.com/en/rest/pulls/pulls#get-a-pull-request
  local tries=${LAND_UNKNOWN_TRIES:-6} pause=${LAND_UNKNOWN_SLEEP:-10}
  while :; do
    view=$(gh_q pr view "$PR" -R "$REPO" --json url,state,isDraft,headRefOid,headRefName,baseRefName,author,mergeStateStatus,labels,statusCheckRollup,changedFiles,title,createdAt) ||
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

  local tier why wf expected
  expected=$(jq -r '.changedFiles' <<<"$view")
  local lrc=0
  load_tier "$branch" "$base" "$sha" "$expected" || lrc=$?
  [ "$lrc" -eq 0 ] || exit "$lrc"
  files=$PR_FILES tier=$PR_TIER why=$PR_WHY wf=$PR_WF
  echo "tier: $tier (${why:-no veto or hold path})"

  local pass="" vok=0
  if [ "$tier" != auto ]; then
    pass=$(pass_time "$sha") || die "cannot read the statuses of $REPO@$sha"
  fi
  [ -z "$verdict" ] || [ -n "$(verdicts_reason "$sha" "${VERDICTS[@]}")" ] || vok=1

  reasons=""
  [ "$state" = OPEN ] || reasons="PR is $state"
  [ "$draft" = false ] || reasons="$reasons${reasons:+; }PR is a draft"
  local c covered=0
  { [ "$vok" = 1 ] || [ -n "$pass" ]; } && covered=1
  c=$(check_reasons "$view" "$covered") || die "cannot parse the checks of $REPO#$PR"
  c=$(join_lines "$c")
  case "$ms" in
    CLEAN | HAS_HOOKS | BEHIND) ;;
    UNSTABLE) { [ -z "$c" ] && only_review_check_not_green "$view"; } || reasons="$reasons${reasons:+; }merge state is $ms" ;;
    UNKNOWN) reasons="$reasons${reasons:+; }GitHub has not computed the merge state yet: run the check again" ;;
    *) reasons="$reasons${reasons:+; }merge state is $ms" ;;
  esac
  [ -z "$c" ] || reasons="$reasons${reasons:+; }$c"
  [ -z "$reasons" ] || { echo "REFUSED: $reasons"; exit 1; }
  review_ledger "$verdict" "$(jq -r '.title // ""' <<<"$view")" "$branch" "$(jq -r '.createdAt // ""' <<<"$view")" "$files"

  local comments ap cs me author
  comments=$(gh_q api --paginate "repos/$REPO/issues/$PR/comments") || die "cannot read the comments of $REPO#$PR"
  ap=$(approvers)
  author=$(jq -r '.author.login // ""' <<<"$view")
  me=""
  if [ -n "$ap" ]; then
    me=$(gh_q api user -q .login) || die "cannot read the gh user"
    [ -n "$me" ] || die "the gh user login is empty"
    if printf '%s\n' "$ap" | grep -qixF -- "$me"; then
      echo "REFUSED: policy approver $me is the gh user; agents post as that login, so its replies prove nothing: name a bot only ori-bot can post as"
      exit 1
    fi
  fi
  cs=$(card_state "$comments" "$ap" "$sha" "$pass" "$(printf '%s\n%s\n%s\n' "$ap" "$me" "$author")") || die "cannot parse the comments of $REPO#$PR"
  local has_card vetoed go yes card_id veto_id
  read -r has_card vetoed go yes card_id veto_id <<<"$(jq -r '[.card, (.vetoed // false), (.go // false), (.yes // false), (.id // "-"), (.veto_id // "-")] | @tsv' <<<"$cs")"
  if [ "$vetoed" = true ]; then
    echo "REFUSED: vetoed by owner reply $veto_id"
    exit 1
  fi
  local creasons="" outside
  if [ "$tier" != auto ] && [ -z "$ap" ]; then
    echo "NEEDS-OWNER $tier $url: .github/review-policy.json on $base has no approvers, so an owner go or yes cannot be verified"
    exit 4
  fi
  if [ "$tier" != auto ] || [ "$go" = true ]; then
    if [ "$has_card" != true ]; then
      creasons="no intent card"
    else
      [ "$go" = true ] || creasons="intent card $card_id has no owner go"
      outside=$(card_outside "$files" "$(jq -r '.files[]' <<<"$cs")")
      [ -z "$outside" ] || creasons="$creasons${creasons:+; }files outside the card: $outside"
    fi
  fi
  [ -z "$creasons" ] || { echo "NEEDS-CARD $tier $url: $creasons"; exit 4; }

  local cmds="" rp="" nh=0 vr
  printf '%s\n' "$labels" | grep -qx needs-human && nh=1
  if [ "$tier" = auto ]; then
    if [ "$wf" = 0 ] && [ "$nh" = 0 ] && printf '%s\n' "$labels" | grep -qx reviewed && ci_reviewed; then
      echo "review: CI applied REVIEWED"
    else
      [ -n "$verdict" ] || { echo "review: needs-human, a workflow edit or no CI REVIEWED; spawn a fresh reviewer on $sha and pass --verdict <file>"; echo "NEEDS-REVIEW $sha"; exit 3; }
      vr=$(verdicts_reason "$sha" "${VERDICTS[@]}")
      [ -z "$vr" ] || { echo "REFUSED: $vr"; exit 1; }
      verdict_pass_line "$sha"
      if [ "$(lower "$REPO")" = "$DNW_REPO" ] && [ "$nh" = 1 ]; then
        require_reviewer "$reviewer"
        cmds="review-pass $REPO $PR $sha $vargs $reviewer"
      fi
      printf '%s\n' "$labels" | grep -qx reviewed || cmds="$cmds${cmds:+
}gh pr edit $PR -R $REPO --add-label REVIEWED"
    fi
  else
    if [ -n "$pass" ]; then
      if [ -n "$verdict" ]; then
        vr=$(verdicts_reason "$sha" "${VERDICTS[@]}")
        [ -z "$vr" ] || { echo "REFUSED: $vr"; exit 1; }
      fi
      echo "review: independent-review PASS on $sha at $pass"
    else
      [ -n "$verdict" ] || { echo "review: a $tier PR needs a fresh reviewer PASS on $sha (CI REVIEWED does not count); pass --verdict <file>"; echo "NEEDS-REVIEW $sha"; exit 3; }
      vr=$(verdicts_reason "$sha" "${VERDICTS[@]}")
      [ -z "$vr" ] || { echo "REFUSED: $vr"; exit 1; }
      verdict_pass_line "$sha"
      require_reviewer "$reviewer"
      rp="review-pass $REPO $PR $sha $vargs $reviewer"
    fi
    printf '%s\n' "$labels" | grep -qx reviewed || cmds="gh pr edit $PR -R $REPO --add-label REVIEWED"
    if [ -z "$pass" ] || [ "$yes" != true ]; then
      [ -z "$rp" ] || echo "run: $rp"
      echo "HOLD-WAIT $url"
      exit 6
    fi
  fi
  local mflag="--squash "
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
  for f in "$@"; do printf '%s %s\n' "$(tier_of "$f")" "$f"; done
}

cmd_chain() {
  [ $# -ge 4 ] || die "usage: land.sh chain <owner/repo> <pr> <sha> <verdict-file>..."
  parse_target "$1" "$2"
  local sha=$3 view head base r f
  shift 3
  [[ "$sha" =~ ^[0-9a-f]{40}$ ]] || die "sha must be the full 40 hex characters"
  view=$(gh_q pr view "$PR" -R "$REPO" --json headRefOid,baseRefName) || die "cannot read $REPO#$PR"
  head=$(jq -r .headRefOid <<<"$view")
  base=$(jq -r .baseRefName <<<"$view")
  [ "$head" = "$sha" ] || { echo "REFUSED: $sha is not the head of $REPO#$PR (head is $head)"; exit 1; }
  read_policy "$base" || { echo "REFUSED: cannot read .github/review-policy.json on $base"; exit 1; }
  expand_verdicts "$@"
  r=$(verdicts_reason "$sha" "${VERDICTS[@]}")
  [ -z "$r" ] || { echo "REFUSED: $r"; exit 1; }
  echo "chain ok: ${#VERDICTS[@]} links, last reviewed head $sha"
  r=$(verdict_head "${VERDICTS[0]}")
  [ "${#VERDICTS[@]}" -gt 1 ] || [ "$r" = "$sha" ] || echo "carried: PASS was for $r, carried over clean merges of the base branch to $sha"
  for f in "${VERDICTS[@]}"; do echo "file: $f"; done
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
  chain) shift; cmd_chain "$@" ;;
  *) die "usage: land.sh check <owner/repo> <pr> [--verdict <file>]... [--reviewer <agent-id>] | land.sh chain <owner/repo> <pr> <sha> <verdict-file>... | land.sh after <owner/repo> <pr> | land.sh classify <policy-file> <path>..." ;;
esac

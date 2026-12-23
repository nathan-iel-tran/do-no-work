#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SCRIPT="$ROOT/scripts/claude-review-second-check.sh"
LIB="$ROOT/scripts/claude-review-lib"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT
fail=0
# shellcheck source=/dev/null
. "$ROOT/tests/claude_review_fixture.sh"
# shellcheck source=/dev/null
. "$LIB/policy.sh"
# shellcheck source=/dev/null
. "$LIB/second.sh"

eq() {
  if [ "$3" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (expected: $2, got: $3)"
    fail=1
  fi
}
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
j() { jq -c "$2" <<< "$1"; }
sha_of() {
  if command -v sha256sum > /dev/null 2>&1; then sha256sum < "$1" | cut -d' ' -f1; else shasum -a 256 < "$1" | cut -d' ' -f1; fi
}

SHA=1111111111111111111111111111111111111111
FACTS_OK='{"state":"ok","reads":[],"greps":[],"shown":{},"headers":[]}'
CLEAN='{"summary":"Looks fine.","findings":[]}'

mkplan2() {
  jq -n --arg sha "$SHA" '{schema: 1, head_sha: $sha, batches: [{id: "b1"}, {id: "b2"}]}' > "$work/plan2.json"
}
mkbatch() {
  local d
  d=$(second_batch_path "$1" "$SHA" "$2")
  mkdir -p "$d"
  printf '%s' "$3" > "$d/execution-facts.json"
  printf '%s' "$4" > "$d/structured-output.json"
}
finding() {
  jq -n -c --arg p "$1" --argjson l "$2" --arg sev "$3" --arg cat "${4:-logic}" \
    '{path: $p, start_line: $l, end_line: $l, category: $cat, severity: $sev, trigger: "bad input", rule_quote: "", evidence: "x"}'
}

echo "# second_merge_facts"
rm -rf "$work/b"
mkplan2
mkbatch "$work/b" b1 '{"state":"ok","reads":[{"path":"a.ts","start":1,"end":5}],"greps":["a.ts"],"shown":{"a.ts":[["+",1,"x"]]},"headers":["a.ts"]}' "$CLEAN"
mkbatch "$work/b" b2 '{"state":"ok","reads":[{"path":"b.ts","start":1,"end":5}],"greps":["a.ts","b.ts"],"shown":{"a.ts":[["+",1,"x"],["+",2,"y"]],"b.ts":[["-",3,"z"]]},"headers":["b.ts","a.ts"]}' "$CLEAN"
M=$(second_merge_facts "$work/plan2.json" "$work/b")
eq "facts: ok with one ok directory per planned batch" ok "$(j "$M" .state | tr -d '"')"
eq "facts: reads are concatenated" '["a.ts","b.ts"]' "$(j "$M" '[.reads[].path]')"
eq "facts: greps are united" '["a.ts","b.ts"]' "$(j "$M" .greps)"
eq "facts: shown entries are merged per file without duplicates" '[["+",1,"x"],["+",2,"y"]]' "$(j "$M" '.shown["a.ts"]')"
eq "facts: shown keeps files only one batch showed" '[["-",3,"z"]]' "$(j "$M" '.shown["b.ts"]')"
eq "facts: headers are united" '["a.ts","b.ts"]' "$(j "$M" .headers)"
rm -rf "$work/b/$(basename "$(second_batch_path "$work/b" "$SHA" b2)")"
eq "facts: a missing batch directory makes the state missing" missing "$(second_merge_facts "$work/plan2.json" "$work/b" | jq -r .state)"
mkbatch "$work/b" b2 '{"state":"unfinished","reads":[],"greps":[],"shown":{},"headers":[]}' "$CLEAN"
eq "facts: an unfinished batch makes the state unfinished" unfinished "$(second_merge_facts "$work/plan2.json" "$work/b" | jq -r .state)"
mkbatch "$work/b" b2 'not json' "$CLEAN"
eq "facts: an unparseable batch makes the state unparseable" unparseable "$(second_merge_facts "$work/plan2.json" "$work/b" | jq -r .state)"
mkdir -p "$work/b/other"
mkbatch "$work/b" b2 "$FACTS_OK" "$CLEAN"
eq "facts: a directory the plan does not list is ignored" ok "$(second_merge_facts "$work/plan2.json" "$work/b" | jq -r .state)"
echo '{"schema":1,"head_sha":"x","batches":[]}' > "$work/plan0.json"
eq "facts: a plan with no batches is missing, never ok" missing "$(second_merge_facts "$work/plan0.json" "$work/b" | jq -r .state)"

echo "# download layout"
artifact() {
  mkbatch "$work/art/$1" "$1" "$FACTS_OK" "$CLEAN"
}
merge_multiple() {
  mkdir -p "$2"
  local a
  for a in "$1"/*/; do cp -R "$a". "$2"/; done
}
rm -rf "$work/art" "$work/dl"
artifact b1
merge_multiple "$work/art" "$work/dl"
echo '{"schema":1,"head_sha":"'"$SHA"'","batches":[{"id":"b1"}]}' > "$work/plan1.json"
eq "layout: a single batch artifact reads as ok" ok "$(second_merge_facts "$work/plan1.json" "$work/dl" | jq -r .state)"
rm -rf "$work/art" "$work/dl"
artifact b1
artifact b2
merge_multiple "$work/art" "$work/dl"
eq "layout: several batch artifacts read as ok" ok "$(second_merge_facts "$work/plan2.json" "$work/dl" | jq -r .state)"
rm -rf "$work/flat"
mkdir -p "$work/flat"
printf '%s' "$FACTS_OK" > "$work/flat/execution-facts.json"
eq "layout: an artifact unpacked flat is missing, which the workflow must never produce" missing "$(second_merge_facts "$work/plan1.json" "$work/flat" | jq -r .state)"

echo "# second_merge_findings"
rm -rf "$work/b"
F1=$(finding a.ts 3 important)
F2=$(finding b.ts 9 nit)
mkbatch "$work/b" b1 "$FACTS_OK" "{\"summary\":\"one\",\"findings\":[$F1]}"
mkbatch "$work/b" b2 "$FACTS_OK" "{\"summary\":\"two\",\"findings\":[$F2]}"
R=$(second_merge_findings "$work/plan2.json" "$work/b")
eq "findings: both batches' findings are merged in batch order" '["a.ts","b.ts"]' "$(j "$R" '[.findings[].path]')"
eq "findings: summaries are joined" 'one\ntwo' "$(j "$R" .summary | tr -d '"')"
eq "findings: a clean merge has no problems" '[]' "$(j "$R" .problems)"
mkbatch "$work/b" b2 "$FACTS_OK" '{"summary":"two","findings":[{"path":"b.ts"}]}'
R=$(second_merge_findings "$work/plan2.json" "$work/b")
check "findings: a malformed batch is a problem naming the batch" "[ \"\$(j '$R' '.problems[0] | startswith(\"batch b2 malformed output\")')\" = true ]"
eq "findings: the good batch's findings are still returned" 1 "$(j "$R" '.findings | length')"
mkbatch "$work/b" b2 "$FACTS_OK" ''
check "findings: an empty output is a problem" "[ \"\$(second_merge_findings '$work/plan2.json' '$work/b' | jq -r '.problems[0]')\" = 'batch b2 output missing or empty' ]"
mkbatch "$work/b" b2 "$FACTS_OK" 'nope'
check "findings: output that is not JSON is a problem" "[ \"\$(second_merge_findings '$work/plan2.json' '$work/b' | jq -r '.problems[0]')\" = 'batch b2 output is not valid JSON' ]"
rm -rf "$work/b"
mkbatch "$work/b" b1 "$FACTS_OK" "$CLEAN"
check "findings: a batch with no directory is a problem" "[ \"\$(second_merge_findings '$work/plan2.json' '$work/b' | jq -r '.problems | length')\" = 1 ]"

echo "# second ledger over targets"
repo="$work/repo"
cr_repo "$repo"
cr_branch "$repo" t2 src/auth/login.ts
cr_branch "$repo" t2two src/auth/login.ts src/auth/other.ts
cr_branch "$repo" t2floor src/auth/login.ts claude/settings.example.json
(
  cd "$repo" || exit 1
  git checkout -q -B big main
  seq 1 40 >> src/auth/login.ts
  git add -A && git commit -qm big
  git checkout -q main
)
sha_of_branch() { (cd "$repo" && git rev-parse "$1"); }
files_for() {
  (cd "$repo" && {
    CHG=$(diff_changes_json main "$1")
    changed_files_json main "$1" "$CHG" | classify_files "$(cat)" "$(policy_defaults)"
  })
}
TSHA=$(sha_of_branch t2)
FILES2=$(files_for "$TSHA")
printf '%s' "$FILES2" > "$work/files2.json"
eq "floor paths: none for a plain T2 change" '[]' "$(second_floor_paths "$work/files2.json")"
FL=$(files_for "$(sha_of_branch t2floor)")
printf '%s' "$FL" > "$work/fl.json"
eq "floor paths: the floor file is named, recomputed from the files" '["claude/settings.example.json"]' "$(second_floor_paths "$work/fl.json")"
echo '[{"path":"x","human_floor":null},{"path":"y"},{"path":"z","human_floor":false}]' > "$work/fl2.json"
eq "floor paths: a missing or null flag counts as floor" '["x","y"]' "$(second_floor_paths "$work/fl2.json")"

jq -n -c --arg sha "$TSHA" '{schema: 1, head_sha: $sha, mode: "enforce", model: "claude-opus-5-5", first_model: "claude-sonnet-5-5",
  first_pass: {reasons: ["t2"], vouched: []}, targets: [{path: "src/auth/login.ts", reasons: ["t2"], lines: 1}],
  chunks: [{id: "c1", path: "src/auth/login.ts"}], batches: [{id: "b1", chunks: ["c1"]}]}' > "$work/plan.json"
eq "targets: only the plan's targets, never skipped" '["src/auth/login.ts"]' "$(second_target_files "$work/plan.json" "$work/fl.json" | jq -c '[.[].path]')"
eq "targets: skip_reason is cleared" 'null' "$(second_target_files "$work/plan.json" "$work/fl.json" | jq -c '.[0].skip_reason')"
jq -n -c '{targets: [{path: "nope.ts", reasons: []}]}' > "$work/planx.json"
check "targets: a target that is not a changed file fails" "! second_target_files '$work/planx.json' '$work/fl.json' > /dev/null 2>&1"

mkledger() {
  local sha="$1" shown="$2" tf
  tf=$(second_target_files "$work/plan.json" <(printf '%s' "$(files_for "$sha")"))
  CHG=$(cd "$repo" && diff_changes_json main "$sha")
  ledger_build "$tf" "$shown" '[]' '[]' "$(policy_defaults)" "s" o/r 7 "$sha" main "$CHG" |
    second_ledger_extend "$work/plan.json" <(echo '[]') true abc123
}
SHOWN_ALL=$(cd "$repo" && diff_changes_json main "$TSHA" | jq -c '{exec: ., x: 1} | {state: "ok", reads: [], greps: [], shown: .exec, headers: ["src/auth/login.ts"]}')
LG=$(mkledger "$TSHA" "$SHOWN_ALL")
eq "ledger: a fully shown target is diff_seen" diff_seen "$(j "$LG" '.second_check.targets[0].status' | tr -d '"')"
eq "ledger: pipeline_version is second-check" second-check "$(j "$LG" .pipeline_version | tr -d '"')"
eq "ledger: the block carries mode, model, digest, counts and chunk ids" \
  '["enforce","claude-opus-5-5","abc123",1,1,["c1"]]' "$(j "$LG" '.second_check | [.mode, .model, .plan_digest, .batches, .chunks, .targets[0].chunk_ids]')"
LG=$(mkledger "$TSHA" "$FACTS_OK")
eq "ledger: a target nobody showed is unseen" unseen "$(j "$LG" '.second_check.targets[0].status' | tr -d '"')"

echo "# second-outcome.jq"
BASE='{"errors":[],"findings":[],"files":[],"summary":{"exec_log":"ok","unseen":0},"second_check":{"mode":"shadow","floor_paths":[],"audit_ready":false}}'
codes() { jq -c "$1" <<< "$BASE" | second_outcome | jq -r '[.reasons[].code] | join(",")'; }
decide() { jq -c "$1" <<< "$BASE" | second_outcome | jq -r .decision; }
IMP='{in_diff:true,severity:"important",category:"logic",path:"a",start_line:1}'
eq "outcome: a clean ledger is REVIEWED" REVIEWED "$(decide '.')"
eq "outcome: an error" error "$(codes '.errors = ["boom"]')"
eq "outcome: human_floor from the recomputed paths" human_floor "$(codes '.second_check.floor_paths = ["a.sh"]')"
eq "outcome: a null floor list fails closed" human_floor "$(codes '.second_check.floor_paths = null')"
eq "outcome: a missing floor list fails closed" human_floor "$(codes 'del(.second_check.floor_paths)')"
eq "outcome: an important finding in the diff" important "$(codes ".findings = [$IMP]")"
eq "outcome: an important finding outside the diff" outside_diff "$(codes ".findings = [$IMP | .in_diff = false]")"
eq "outcome: a security finding outside the diff" outside_diff "$(codes '.findings = [{in_diff:false,severity:"nit",category:"security",path:"a",start_line:1}]')"
eq "outcome: a pre_existing security finding outside the diff does not block" REVIEWED "$(decide '.findings = [{in_diff:false,severity:"pre_existing",category:"security",path:"a",start_line:1}]')"
eq "outcome: nits in the diff do not block" REVIEWED "$(decide '.findings = [{in_diff:true,severity:"nit",category:"logic",path:"a",start_line:1}]')"
eq "outcome: pre_existing findings do not block" REVIEWED "$(decide '.findings = [{in_diff:true,severity:"pre_existing",category:"logic",path:"a",start_line:1}]')"
eq "outcome: an unfinished execution log" exec_log "$(codes '.summary.exec_log = "unfinished"')"
eq "outcome: an unseen target" unseen "$(codes '.summary.unseen = 1 | .files = [{path:"a",status:"unseen"}]')"
eq "outcome: enforce without both DM secrets" audit_unavailable "$(codes '.second_check.mode = "enforce"')"
eq "outcome: enforce with both DM secrets is REVIEWED" REVIEWED "$(decide '.second_check.mode = "enforce" | .second_check.audit_ready = true')"
eq "outcome: shadow never needs the DM secrets" REVIEWED "$(decide '.second_check.audit_ready = false')"
eq "outcome: T2 and size are not reasons here" REVIEWED \
  "$(decide '.files = [{path:"a",tier:"T2",status:"diff_seen",lines_changed:99999}] | .limits = {max_changed_lines: 1}')"
eq "outcome: reasons are collected, not first-wins" "error,human_floor,important,unseen" \
  "$(codes ".errors = [\"e\"] | .second_check.floor_paths = [\"f\"] | .findings = [$IMP] | .summary.unseen = 1")"

echo "# DM text"
LONG=$(printf 'd%.0s' $(seq 1 240))
LGD=$(jq -c --arg long "$LONG" '.second_check.targets = [range(0; 14) as $i | {path: "dir/\($long)\($i)", reasons: ["t2"], status: "diff_seen", chunk_ids: []}]' <<< "$LG")
T=$(second_dm_text "https://example.invalid/run/1" <<< "$LGD")
eq "dm: capped at 1800 characters" 1800 "${#T}"
LGB=$(jq -c '.second_check.targets = [{path: "a`b\u0001c\u001b[31md\ne.ts", reasons: ["t2"], status: "diff_seen", chunk_ids: []}]' <<< "$LG")
T=$(second_dm_text "https://example.invalid/run/1" <<< "$LGB")
eq "dm: backticks are stripped" "" "$(printf '%s' "$T" | tr -cd '`')"
eq "dm: control characters are stripped" "" "$(printf '%s' "$T" | LC_ALL=C tr -d '[:print:]')"
check "dm: the path text survives" "grep -qF 'abc' <<< \"\$T\""
LGS=$(jq -c '.second_check.mode = "shadow"' <<< "$LG")
check "dm: shadow text is prefixed and says would approve" "second_dm_text u <<< '$LGS' | grep -q '^\[shadow\] claude-review second check would approve o/r#7 at '"
check "dm: enforce text names repo, short sha, model, counts and run" \
  "second_dm_text https://example.invalid/run/1 <<< '$LG' | grep -qF 'claude-review second check applied REVIEWED to o/r#7 at ${TSHA:0:7} with claude-opus-5-5: read 0 file(s) in 1 chunk(s): . https://example.invalid/run/1'"
LGM=$(jq -c --arg long "x" '.second_check.targets = [range(0; 13) as $i | {path: "f\($i).ts", reasons: ["t2"], status: "diff_seen", chunk_ids: []}]' <<< "$LG")
check "dm: more than ten paths say how many more" "second_dm_text u <<< '$LGM' | grep -q 'f9.ts and 3 more'"

echo "# the script"
cat > "$work/gh" <<'STUB'
echo "$*" >> "$LOG"
echo "${GH_TOKEN:-none}" >> "$TOKLOG"
case "$1 $2" in
  "pr comment")
    body=$(cat)
    [ -z "${STUB_COMMENT_FAIL:-}" ] || exit 1
    n=$(( $(grep -c '^=== comment' "$COMMENTSALL") + 1 ))
    { echo "=== comment $n"; printf '%s\n' "$body"; } >> "$COMMENTSALL"
    jq -n -c --argjson id "$n" --arg b "$body" '{id: $id, user: {login: "github-actions[bot]"}, body: $b}' >> "$COMMENTSJSON"
    printf '%s' "$body" > "$COMMENT"
    if [ -n "${STUB_URL_BAD:-}" ]; then echo "posted"; else echo "https://github.com/o/r/pull/7#issuecomment-$n"; fi
    ;;
  "api repos/"*)
    case "$*" in
      *--paginate*)
        expr=""
        prev=""
        for a in "$@"; do
          [ "$prev" != --jq ] || expr="$a"
          prev="$a"
        done
        own='[]'
        [ -n "${STUB_LIST_EMPTY:-}" ] || own=$(jq -s . "$COMMENTSJSON")
        plant='[]'
        if [ -n "${STUB_PLANT:-}" ]; then
          plant=$(jq -n -c --arg b "planted <!-- claude-review-second sha=$EXPECTED_SHA mode=enforce outcome=pending -->" '[{id: 99, user: {login: "mallory"}, body: $b}]')
        fi
        jq -n -c --argjson a "$own" --argjson b "$plant" '$a + $b' | jq -r "$expr"
        exit 0
        ;;
    esac
    body=$(jq -r .body)
    [ -z "${STUB_PATCH_FAIL:-}" ] || exit 1
    { echo "=== edit $2"; printf '%s\n' "$body"; } >> "$COMMENTSALL"
    printf '%s' "$body" > "$COMMENT"
    ;;
  "pr view")
    [ -n "${STUB_HEAD:-}" ] || exit 1
    if [ -n "${STUB_HEAD_AFTER_LABEL:-}" ] && grep -q -- '--add-label REVIEWED' "$LOG"; then STUB_HEAD="$STUB_HEAD_AFTER_LABEL"; fi
    jq -n -c --arg h "$STUB_HEAD" --arg b "${STUB_BASE:-main}" --rawfile l "$LABELS" '{headRefOid: $h, baseRefName: $b, labels: ($l | split("\n") | map(select(length > 0) | {name: .}))}'
    ;;
  "pr edit")
    all="$*"
    case "$all" in
      *--remove-label\ REVIEWED*) [ -z "${STUB_REMOVE_FAIL:-}" ] || exit 1 ;;
    esac
    case "$all" in
      *--add-label*) l="${all#*--add-label }"; grep -qx "${l%% *}" "$LABELS" || echo "${l%% *}" >> "$LABELS" ;;
      *--remove-label*) l="${all#*--remove-label }"; grep -vx "${l%% *}" "$LABELS" > "$LABELS.t"; mv "$LABELS.t" "$LABELS" ;;
    esac
    ;;
  "label list")
    printf '%s' "${STUB_REPO_LABELS:-}" | jq -R -c 'split(",") | map(select(length > 0) | {name: .})'
    ;;
esac
exit 0
STUB
cat > "$work/notify" <<'STUB'
echo "NOTIFY $*" >> "$LOG"
echo "$*" >> "$NOTIFYLOG"
echo "$CLAUDE_NOTIFY_ENV" > "$NOTIFYPATH"
stat -c %a "$CLAUDE_NOTIFY_ENV" > "$NOTIFYMODE" 2> /dev/null || stat -f %Lp "$CLAUDE_NOTIFY_ENV" > "$NOTIFYMODE"
cat "$CLAUDE_NOTIFY_ENV" > "$NOTIFYENV"
exit "${STUB_NOTIFY_RC:-0}"
STUB
chmod +x "$work/gh" "$work/notify"
export LOG="$work/log" COMMENT="$work/comment.md" TOKLOG="$work/toklog" NOTIFYLOG="$work/notifylog" NOTIFYPATH="$work/notifypath" NOTIFYMODE="$work/notifymode" NOTIFYENV="$work/notifyenv" COMMENTSALL="$work/comments-all" COMMENTSJSON="$work/comments.jsonl" LABELS="$work/labels"
BOT=SECRETBOT123abcXYZ
OWNER=OWNERID9876543210
RT="$work/rt"

mkplan() {
  jq -n --arg sha "$1" --arg mode "$2" '{schema: 1, repo: "o/r", pr: 7, head_sha: $sha, base_rev: "main", mode: $mode,
    model: "claude-opus-5-5", first_model: "claude-sonnet-5-5", policy_version: "builtin",
    first_pass: {reasons: ["t2"], vouched: ["src/app.ts"]},
    targets: [{path: "src/auth/login.ts", reasons: ["t2"], lines: 1}],
    chunks: [{id: "c1", path: "src/auth/login.ts", slices: [{old: [1, 0], new: [2, 1]}], lines: 1}],
    batches: [{id: "b1", chunks: ["c1"], max_turns: 13}], config_digest: "abc", reasons: []}' > "$work/plan.json"
}
facts_for() {
  (cd "$repo" && diff_changes_json main "$1" | jq -c '{state: "ok", reads: [], greps: [], shown: ., headers: keys}')
}

RC=0
go() {
  local br="$1" mode="$2" findings="$3" sha
  shift 3
  sha=$(sha_of_branch "$br")
  mkplan "$sha" "$mode"
  rm -rf "$work/batches" "$RT"
  mkdir -p "$RT"
  SHA="$sha" mkbatch "$work/batches" b1 "${FACTS:-$(facts_for "$sha")}" "{\"summary\":\"ok\",\"findings\":[$findings]}"
  : > "$LOG"
  : > "$COMMENT"
  : > "$NOTIFYLOG"
  : > "$COMMENTSALL"
  : > "$COMMENTSJSON"
  printf '%s\n' "${STUB_PR_LABELS-needs-human}" | tr ',' '\n' | grep -v '^$' > "$LABELS" || true
  rm -f "$work/audit.jsonl" "$work/summary.md"
  (
    cd "$repo" || exit 1
    env GH="$work/gh" NOTIFY="$work/notify" REPO=o/r PR=7 EXPECTED_SHA="$sha" BASE_REV=main POLICY_REV=main EXPECTED_BASE_REF=main \
      PLAN_FILE="$work/plan.json" PLAN_DIGEST="$(sha_of "$work/plan.json")" BATCH_DIR="$work/batches" SECOND_JOB_RESULT=success \
      LEDGER_OUT="$work/ledger.json" AUDIT_OUT="$work/audit.jsonl" RUN_URL=https://example.invalid/run/9 RUNNER_TEMP="$RT" \
      GITHUB_STEP_SUMMARY="$work/summary.md" GH_TOKEN=ghtoken-abc DISCORD_BOT_TOKEN="$BOT" DISCORD_OWNER_ID="$OWNER" \
      SECOND_MODE="$mode" STUB_HEAD="$sha" STUB_REPO_LABELS="needs-human,REVIEWED" "$@" \
      bash "$SCRIPT"
  ) > "$work/out" 2>&1
  RC=$?
  SHA="$sha"
  if grep -q 'Outcome: REVIEWED' "$COMMENT" && ! has_label REVIEWED; then
    echo "FAIL stale comment: the visible comment says REVIEWED but the label did not stick ($br $mode)"
    fail=1
  fi
}
has_label() { grep -qx "$1" "$LABELS"; }
never_claims_reviewed() { ! grep -q 'Outcome: REVIEWED' "$COMMENTSALL"; }
added() { grep -q -- "--add-label $1" "$LOG"; }
removed() { grep -q -- "--remove-label $1" "$LOG"; }
said() { grep -qF -- "$1" "$COMMENT"; }
audit_field() { tail -n 1 "$work/audit.jsonl" | jq -r "$1"; }

go t2 enforce ''
eq "enforce approve: exit 0" 0 "$RC"
check "enforce approve: adds REVIEWED" "added REVIEWED"
check "enforce approve: removes needs-human" "removed needs-human"
check "enforce approve: the DM is sent after REVIEWED is added" \
  "[ \$(grep -n '^NOTIFY' '$LOG' | head -1 | cut -d: -f1) -gt \$(grep -n -- '--add-label REVIEWED' '$LOG' | head -1 | cut -d: -f1) ]"
check "enforce approve: one comment is posted and edited before the DM, which is last" \
  "[ \$(grep -c '^pr comment' '$LOG') = 1 ] && [ \$(grep -c '^api repos/o/r/issues/comments/1 -X PATCH' '$LOG') = 1 ] && [ \$(grep -n '^api' '$LOG' | cut -d: -f1) -lt \$(grep -n '^NOTIFY' '$LOG' | cut -d: -f1) ]"
check "enforce approve: the first body is the neutral pending text" "head -6 '$COMMENTSALL' | grep -q 'deciding' && ! sed -n '1,/^=== edit/p' '$COMMENTSALL' | grep -q 'REVIEWED'"
check "enforce approve: the label stuck" "has_label REVIEWED && ! has_label needs-human"
check "enforce approve: the DM text says REVIEWED applied" "grep -q 'claude-review second check applied REVIEWED to o/r#7 at ${SHA:0:7} with claude-opus-5-5: read 1 file(s) in 1 chunk(s): src/auth/login.ts' '$NOTIFYLOG'"
check "enforce approve: the comment is posted before REVIEWED is added" \
  "[ \$(grep -n '^pr comment' '$LOG' | head -1 | cut -d: -f1) -lt \$(grep -n -- '--add-label REVIEWED' '$LOG' | head -1 | cut -d: -f1) ]"
check "enforce approve: the pending comment is posted before REVIEWED is added" \
  "[ \$(grep -n '^pr comment' '$LOG' | head -1 | cut -d: -f1) -lt \$(grep -n -- '--add-label REVIEWED' '$LOG' | head -1 | cut -d: -f1) ]"
check "enforce approve: comment carries reviewed-by" "said 'reviewed-by: second-check (claude-opus-5-5)'"
check "enforce approve: comment carries the hidden marker" "said '<!-- claude-review-second sha=$SHA mode=enforce outcome=REVIEWED reviewed-by=second-check -->'"
check "enforce approve: comment says Outcome: REVIEWED" "said '**Outcome: REVIEWED**'"
check "enforce approve: comment lists the target and its status" "said '\`src/auth/login.ts\` (t2): diff_seen'"
check "enforce approve: comment says what the first pass vouched for" "said 'First pass vouched for 1 other file(s).'"
eq "enforce approve: the audit dm values in order" "pending pending-send sent" "$(jq -r .dm "$work/audit.jsonl" | tr '\n' ' ' | sed 's/ $//')"
eq "enforce approve: audit line decision and dm" 'REVIEWED sent enforce' "$(audit_field '[.decision, .dm, .mode] | join(" ")')"
eq "enforce approve: audit line facts" 'o/r 7 claude-opus-5-5 claude-sonnet-5-5 1 1 ["src/auth/login.ts"]' \
  "$(audit_field '[.repo, .pr, .model, .first_model, .chunks, .batches, .files_read] | map(tostring) | join(" ")')"
eq "enforce approve: audit line holds the plan digest and run url" "$(sha_of "$work/plan.json") https://example.invalid/run/9" "$(audit_field '[.plan_digest, .run_url] | join(" ")')"
eq "enforce approve: the audit file has pending, pending-send and sent lines" 3 "$(wc -l < "$work/audit.jsonl" | tr -d ' ')"
check "enforce approve: the job summary lists the target and chunk" "grep -q 'src/auth/login.ts.*diff_seen.*c1' '$work/summary.md'"
check "enforce approve: the job summary carries the audit line" "grep -qF '\"decision\":\"REVIEWED\"' '$work/summary.md'"
check "enforce approve: the ledger is written" "jq -e '.outcome.decision == \"REVIEWED\"' '$work/ledger.json' > /dev/null"
check "enforce approve: gh gets the token" "grep -q ghtoken-abc '$TOKLOG'"

echo "# secrets"
check "secrets: the bot token is not in stdout or stderr" "! grep -q '$BOT' '$work/out'"
check "secrets: the owner id is not in stdout or stderr" "! grep -q '$OWNER' '$work/out'"
check "secrets: neither is in the comment" "! grep -qE '$BOT|$OWNER' '$COMMENT'"
check "secrets: neither is in the ledger" "! grep -qE '$BOT|$OWNER' '$work/ledger.json'"
check "secrets: neither is in the audit file" "! grep -qE '$BOT|$OWNER' '$work/audit.jsonl'"
check "secrets: neither is in the job summary" "! grep -qE '$BOT|$OWNER' '$work/summary.md'"
check "secrets: neither is in any gh argument" "! grep -qE '$BOT|$OWNER' '$LOG'"
check "secrets: neither is in the notify arguments" "! grep -qE '$BOT|$OWNER' '$NOTIFYLOG'"
check "secrets: the notify env file held both" "grep -q '$BOT' '$NOTIFYENV' && grep -q '$OWNER' '$NOTIFYENV'"
eq "secrets: the notify env file is mode 600" 600 "$(cat "$NOTIFYMODE")"
check "secrets: the notify env file is under RUNNER_TEMP" "case \"\$(cat '$NOTIFYPATH')\" in '$RT'/*) true ;; *) false ;; esac"
check "secrets: the notify env file is gone after the run" "[ ! -e \"\$(cat '$NOTIFYPATH')\" ]"
check "secrets: no notify temp directory is left behind" "[ -z \"\$(ls '$RT' | grep notify)\" ]"

go t2 enforce '' STUB_NOTIFY_RC=1
eq "enforce DM failure: exit 1" 1 "$RC"
check "enforce DM failure: needs-human" "added needs-human"
check "enforce DM failure: the REVIEWED label is rolled back" "added REVIEWED && removed REVIEWED && has_label needs-human && ! has_label REVIEWED"
check "enforce DM failure: the comment is edited back to needs-human" "! said 'Outcome: REVIEWED' && said 'Outcome: needs-human' && [ \$(grep -c '^api' '$LOG') = 2 ]"
eq "enforce DM failure: the rollback has its own audit line" 3 "$(wc -l < "$work/audit.jsonl" | tr -d ' ')"
eq "enforce DM failure: audit decision and dm" 'needs-human failed' "$(audit_field '[.decision, .dm] | join(" ")')"
check "enforce DM failure: comment says why" "said 'approval DM could not be sent'"
check "enforce DM failure: no reviewed-by line" "! said 'reviewed-by: second-check ('"

go t2 enforce '' DISCORD_BOT_TOKEN= DISCORD_OWNER_ID=
eq "enforce missing secrets: exit 1" 1 "$RC"
check "enforce missing secrets: needs-human" "added needs-human"
check "enforce missing secrets: no DM" "[ ! -s '$NOTIFYLOG' ]"
check "enforce missing secrets: reason audit_unavailable" "jq -e '[.outcome.reasons[].code] == [\"audit_unavailable\"]' '$work/ledger.json' > /dev/null"
eq "enforce missing secrets: audit dm not_configured" not_configured "$(audit_field .dm)"
go t2 enforce '' DISCORD_OWNER_ID=
eq "enforce one secret missing: exit 1" 1 "$RC"

go t2 enforce "$(finding src/auth/login.ts 2 important)"
eq "enforce important finding: exit 1" 1 "$RC"
check "enforce important finding: needs-human, no REVIEWED" "added needs-human && ! added REVIEWED"
check "enforce important finding: the finding is in the comment" "said 'src/auth/login.ts:2'"
check "enforce important finding: no DM" "[ ! -s '$NOTIFYLOG' ]"
eq "enforce important finding: audit dm not_needed" not_needed "$(audit_field .dm)"

go t2 enforce "$(finding src/auth/login.ts 2 nit),$(finding src/auth/login.ts 2 pre_existing)"
eq "enforce nits only: exit 0" 0 "$RC"
check "enforce nits only: REVIEWED added" "added REVIEWED"
check "enforce nits only: the nit is listed" "said 'nit logic'"

go t2 enforce '' PLAN_DIGEST=0000000000000000000000000000000000000000000000000000000000000000
eq "enforce digest mismatch: exit 1" 1 "$RC"
check "enforce digest mismatch: needs-human" "added needs-human && ! added REVIEWED"
check "enforce digest mismatch: reason error" "jq -e '.outcome.reasons | map(.code) | index(\"error\")' '$work/ledger.json' > /dev/null"

go t2 enforce '' SECOND_JOB_RESULT=failure
eq "enforce job result failure: exit 1" 1 "$RC"
check "enforce job result failure: needs-human" "added needs-human && ! added REVIEWED"

go t2 enforce '' BATCH_DIR="$work/nobatches"
eq "enforce missing batch: exit 1" 1 "$RC"
check "enforce missing batch: needs-human" "added needs-human && ! added REVIEWED"
check "enforce missing batch: reason exec_log" "jq -e '.outcome.reasons | map(.code) | index(\"exec_log\")' '$work/ledger.json' > /dev/null"

go t2 enforce '' STUB_HEAD=2222222222222222222222222222222222222222
eq "enforce head moved: exit 1" 1 "$RC"
check "enforce head moved: no pr edit at all" "! grep -q '^pr edit' '$LOG'"
check "enforce head moved: no label created" "! grep -q '^label create' '$LOG'"
check "enforce head moved: a comment says so" "said 'PR head moved'"
check "enforce head moved: no DM" "[ ! -s '$NOTIFYLOG' ]"

go t2 enforce '' EXPECTED_BASE_REF=release
eq "enforce base changed: exit 1" 1 "$RC"
check "enforce base changed: labels untouched" "! grep -q '^pr edit' '$LOG'"

go t2 enforce '' STUB_HEAD_AFTER_LABEL=2222222222222222222222222222222222222222
eq "enforce head moves after the label: exit 1" 1 "$RC"
check "enforce head moves after the label: the REVIEWED label is rolled back" "added REVIEWED && removed REVIEWED && has_label needs-human && ! has_label REVIEWED"
check "enforce head moves after the label: no DM was sent" "[ ! -s '$NOTIFYLOG' ]"
check "enforce head moves after the label: no comment ever says REVIEWED" "never_claims_reviewed"
check "enforce head moves after the label: the comment is edited to say so" "said 'PR head moved' && grep -q '^api' '$LOG'"
eq "enforce head moves after the label: audit decision" needs-human "$(audit_field .decision)"

go t2 enforce '' STUB_PATCH_FAIL=1
eq "enforce final edit fails: exit 1" 1 "$RC"
check "enforce final edit fails: the REVIEWED label is rolled back" "added REVIEWED && removed REVIEWED && has_label needs-human && ! has_label REVIEWED"
check "enforce final edit fails: no comment ever says REVIEWED" "never_claims_reviewed"
check "enforce final edit fails: no DM was sent" "[ ! -s '$NOTIFYLOG' ]"
check "enforce final edit fails: the visible comment is still the neutral one" "said 'deciding'"
eq "enforce final edit fails: audit decision" needs-human "$(audit_field .decision)"

go t2 enforce '' STUB_HEAD_AFTER_LABEL=2222222222222222222222222222222222222222 STUB_REMOVE_FAIL=1
eq "enforce rollback that fails: exit 1" 1 "$RC"
check "enforce rollback that fails: needs-human is still added" "has_label needs-human"
check "enforce rollback that fails: the audit says rollback_failed" "tail -n 1 '$work/audit.jsonl' | jq -e '.note | test(\"rollback_failed\")' > /dev/null"
check "enforce rollback that fails: a DM tells the owner" "grep -q 'ROLLBACK FAILED on o/r#7: remove REVIEWED by hand' '$NOTIFYLOG'"
check "enforce rollback that fails: the comment says REVIEWED may remain" "said 'REVIEWED may remain' && ! said 'Outcome: REVIEWED'"
check "enforce rollback that fails: the exit trap does not redo the work" "! said 'failed unexpectedly' && [ \$(grep -c -- '--add-label needs-human' '$LOG') = 1 ]"
check "enforce rollback that fails: the ledger holds the rollback" "jq -e '.outcome.reasons | map(.code) | index(\"error\")' '$work/ledger.json' > /dev/null"

go t2 enforce '' STUB_URL_BAD=1
eq "enforce unparseable comment URL, found by marker: exit 0" 0 "$RC"
check "enforce unparseable comment URL, found by marker: the pending comment is the one edited" "[ \$(grep -c '^pr comment' '$LOG') = 1 ] && grep -q '^api repos/o/r/issues/comments/1 -X PATCH' '$LOG'"
go t2 enforce '' STUB_URL_BAD=1 STUB_LIST_EMPTY=1
eq "enforce unparseable comment URL, not found: exit 1" 1 "$RC"
check "enforce unparseable comment URL, not found: no label change before the failure" "! added REVIEWED && added needs-human"
check "enforce unparseable comment URL, not found: one needs-human comment is posted" "[ \$(grep -c '^pr comment' '$LOG') = 2 ] && said 'Outcome: needs-human'"

go t2 enforce '' STUB_URL_BAD=1 STUB_PLANT=1
eq "planted marker from another user, own comment present: exit 0" 0 "$RC"
check "planted marker from another user: the bot's own comment is the one edited" "grep -q '^api repos/o/r/issues/comments/1 -X PATCH' '$LOG' && ! grep -q 'comments/99' '$LOG'"
go t2 enforce '' STUB_URL_BAD=1 STUB_PLANT=1 STUB_LIST_EMPTY=1
eq "planted marker from another user, own comment not found: exit 1" 1 "$RC"
check "planted marker from another user: never edited, never labelled REVIEWED" "! grep -q 'comments/99' '$LOG' && ! added REVIEWED && added needs-human"
check "planted marker from another user: a needs-human comment is posted instead" "[ \$(grep -c '^pr comment' '$LOG') = 2 ] && said 'Outcome: needs-human'"
go t2 enforce '' STUB_URL_BAD=1 COMMENT_AUTHOR='bad author;x'
eq "an unusable comment author fails closed before any label change" 1 "$RC"
check "an unusable comment author: no REVIEWED" "! added REVIEWED && added needs-human"

go t2floor enforce ''
eq "enforce floor file in the PR: exit 1" 1 "$RC"
check "enforce floor file in the PR: needs-human, never REVIEWED" "added needs-human && ! added REVIEWED"
check "enforce floor file in the PR: reason human_floor although the plan names no floor file" "jq -e '.outcome.reasons | map(.code) | index(\"human_floor\")' '$work/ledger.json' > /dev/null"
check "enforce floor file in the PR: the path is named" "said 'claude/settings.example.json'"

FACTS="$FACTS_OK" go t2 enforce ''
eq "enforce unseen target: exit 1" 1 "$RC"
check "enforce unseen target: reason unseen" "jq -e '.outcome.reasons | map(.code) | index(\"unseen\")' '$work/ledger.json' > /dev/null"
check "enforce unseen target: no REVIEWED" "! added REVIEWED"

echo x > "$work/out_is_file"
go t2 enforce '' LEDGER_OUT="$work/out_is_file/ledger.json"
eq "enforce crash: exit 1" 1 "$RC"
check "enforce crash: trapped to needs-human" "added needs-human && ! added REVIEWED"
check "enforce crash: a failure comment is posted" "said 'failed unexpectedly'"

go t2 enforce '' STUB_COMMENT_FAIL=1
eq "enforce approve: a comment failure ends needs-human, exit 1" 1 "$RC"
check "enforce approve: a comment failure never adds REVIEWED" "added needs-human && ! added REVIEWED"
eq "enforce approve: a comment failure leaves one audit line" 1 "$(wc -l < "$work/audit.jsonl" | tr -d ' ')"

echo "# shadow"
go t2 shadow ''
eq "shadow: exit 0" 0 "$RC"
check "shadow: comment is headed second check (shadow)" "said '## Claude review: second check (shadow)'"
check "shadow: comment says Would decide: REVIEWED" "said '**Would decide: REVIEWED**'"
check "shadow: the marker carries mode shadow" "said 'mode=shadow outcome=REVIEWED'"
check "shadow: no reviewed-by line" "! said 'reviewed-by: second-check ('"
check "shadow: no pr edit call at all" "! grep -q '^pr edit' '$LOG'"
check "shadow: no label call at all" "! grep -q '^label' '$LOG'"
check "shadow: DM prefixed [shadow] and would approve" "grep -q '^--message \[shadow\] claude-review second check would approve o/r#7' '$NOTIFYLOG'"
eq "shadow: audit line" 'shadow REVIEWED sent' "$(audit_field '[.mode, .decision, .dm] | join(" ")')"
check "shadow: neither secret leaks" "! grep -qE '$BOT|$OWNER' '$COMMENT' '$work/out' '$work/audit.jsonl' '$work/ledger.json' '$LOG'"

go t2 shadow '' DISCORD_BOT_TOKEN= DISCORD_OWNER_ID=
eq "shadow no secrets: exit 0" 0 "$RC"
check "shadow no secrets: no DM" "[ ! -s '$NOTIFYLOG' ]"
eq "shadow no secrets: audit dm not_configured" not_configured "$(audit_field .dm)"
check "shadow no secrets: still no label call" "! grep -q '^pr edit' '$LOG'"
go t2 shadow '' DISCORD_OWNER_ID=
check "shadow one secret: no DM" "[ ! -s '$NOTIFYLOG' ]"

go t2 shadow "$(finding src/auth/login.ts 2 important)"
eq "shadow would block: exit 0" 0 "$RC"
check "shadow would block: Would decide: needs-human" "said '**Would decide: needs-human**'"
check "shadow would block: no DM" "[ ! -s '$NOTIFYLOG' ]"
check "shadow would block: no pr edit" "! grep -q '^pr edit' '$LOG'"
eq "shadow would block: audit dm not_needed" not_needed "$(audit_field .dm)"

go t2 shadow '' STUB_NOTIFY_RC=1
eq "shadow DM failure: exit 0" 0 "$RC"
check "shadow DM failure: the comment notes it" "said 'DM could not be sent'"
eq "shadow DM failure: audit dm failed" failed "$(audit_field .dm)"
check "shadow DM failure: decision still REVIEWED" "said '**Would decide: REVIEWED**'"

go t2 shadow '' STUB_COMMENT_FAIL=1
eq "shadow comment cannot be posted: exit 1" 1 "$RC"
check "shadow comment cannot be posted: still no pr edit" "! grep -q '^pr edit' '$LOG'"

go t2 shadow '' PLAN_DIGEST=0000000000000000000000000000000000000000000000000000000000000000
eq "shadow forged plan: exit 0, comment posted" 0 "$RC"
check "shadow forged plan: no pr edit and no label call at all" "! grep -qE '^(pr edit|label)' '$LOG'"
check "shadow forged plan: the comment names the digest error" "said 'digest'"
go t2 shadow '' PLAN_FILE="$work/nope.json"
check "shadow missing plan: no pr edit at all" "! grep -q '^pr edit' '$LOG'"
echo x > "$work/out_is_file"
go t2 shadow '' LEDGER_OUT="$work/out_is_file/ledger.json"
eq "shadow crash: exit 1" 1 "$RC"
check "shadow crash: a failure comment, no pr edit" "said 'failed unexpectedly' && ! grep -q '^pr edit' '$LOG'"
go t2 enforce '' SECOND_MODE=
check "unset SECOND_MODE: shadow semantics, no pr edit" "! grep -q '^pr edit' '$LOG'"
check "unset SECOND_MODE: never REVIEWED, plan mode mismatch is an error" "jq -e '.outcome.reasons | map(.code) | index(\"error\")' '$work/ledger.json' > /dev/null"
go t2 enforce '' SECOND_MODE=bogus
check "unknown SECOND_MODE: no pr edit" "! grep -q '^pr edit' '$LOG'"

bash "$SCRIPT" --help > "$work/help" 2>&1
eq "--help exits 0" 0 "$?"
check "--help prints usage" "grep -q 'Usage: claude-review-second-check.sh' '$work/help'"

exit "$fail"

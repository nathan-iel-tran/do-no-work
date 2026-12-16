#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/scripts/claude-review-lib"
fail=0
eq() {
  if [ "$3" = "$2" ]; then
    echo "ok   $1"
  else
    echo "FAIL $1 (expected: $2, got: $3)"
    fail=1
  fi
}
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# shellcheck source=/dev/null
. "$LIB/policy.sh"
# shellcheck source=/dev/null
. "$LIB/ledger.sh"
# shellcheck source=/dev/null
. "$LIB/outcome.sh"
# shellcheck source=/dev/null
. "$LIB/second-plan.sh"

SHA=1111111111111111111111111111111111111111
P0=$(policy_defaults)
BT=$'\x60'

mkroot() {
  mkdir -p "$1/.github/workflows" "$1/scripts/claude-review-lib"
  cat > "$1/.github/workflows/claude-review.yml" <<'YAML'
name: claude-review
on:
  workflow_call: {}
jobs:
  gate:
    runs-on: ubuntu-latest
    steps:
      - run: echo gate
  second-analyze:
    runs-on: ubuntu-latest
    steps:
      - run: echo second
  second-check:
    runs-on: ubuntu-latest
    steps:
      - run: echo check
YAML
  cp "$LIB/default-policy.json" "$LIB/second-plan.sh" "$LIB/second-plan.jq" "$1/scripts/claude-review-lib/"
  printf '#!/bin/bash\necho show\n' > "$1/scripts/claude-review-show.sh"
  echo '{}' > "$1/scripts/claude-review-lib/second-check-eval.json"
}
ROOT="$TMP/root"
mkroot "$ROOT"
export CR_TOOLS_ROOT="$ROOT"

fix() {
  local spec="$1" codes="${2-t2}"
  FILES=$(jq -c 'map({path, mode_old: "100644", mode_new: (.mode_new // "100644"), binary: (.binary // false),
      added: (.lines // 3), deleted: 0, tier: (.tier // "T1"),
      skip_reason: (if (.status // "diff_seen") == "skipped" then "lockfile" else null end),
      review_config: false, human_floor: (.human_floor // false), lines_changed: (.lines // 3)})' <<< "$spec")
  CHANGES=$(jq -c 'map({key: .path, value: [range(0; (.lines // 3)) as $i | ["+", ($i + 1), "line \($i + 1)"]]}) | from_entries' <<< "$spec")
  LEDGER=$(jq -n -c --argjson files "$FILES" --arg codes "$codes" --arg sha "$SHA" --argjson spec "$spec" '
    {schema: 1, repo: "o/r", pr: 7, head_sha: $sha, base_rev: "origin/main", policy_version: "builtin",
     files: [range(0; $files | length) as $i | $files[$i] | {path, tier, lines_changed, status: ($spec[$i].status // "diff_seen"),
             skip_reason, review_config, human_floor, tools: []}],
     outcome: {decision: (if $codes == "" then "REVIEWED" else "needs-human" end),
               reasons: [$codes | split(",")[] | select(length > 0) | {code: ., text: "x"}]}}')
}
plan() {
  FIRST_MODEL="${FIRST_MODEL-claude-sonnet-5-5}" SECOND_CHECK_WORKFLOW="${SECOND_CHECK_WORKFLOW-1}" \
    second_plan "$LEDGER" "$FILES" "${POLICY:-$P0}" "$CHANGES"
}
plan_with() {
  FIRST_MODEL="${FIRST_MODEL-claude-sonnet-5-5}" SECOND_CHECK_WORKFLOW="${SECOND_CHECK_WORKFLOW-1}" second_plan "$1" "$2" "${POLICY:-$P0}" "$CHANGES"
}
policy_with() { jq -c "$1" <<< "$P0"; }
j() { jq -c "$2" <<< "$1"; }
jr() { jq -r "$2" <<< "$1"; }

T2_ONE='[{"path":"src/auth/login.ts","tier":"T2","lines":4},{"path":"src/app.ts","tier":"T1","lines":2},{"path":"docs/a.md","tier":"T0","lines":1,"status":"read"},{"path":"package-lock.json","tier":"T1","lines":50,"status":"skipped"}]'
fix "$T2_ONE" t2

R=$(plan)
eq "plan: a T2-only first pass gets a shadow plan" shadow "$(jr "$R" .mode)"
eq "plan: the result has exactly mode, reasons and plan" '["mode","reasons","plan"]' "$(j "$R" 'keys_unsorted')"
eq "plan: the plan has exactly the designed keys in order" \
  '["schema","repo","pr","head_sha","base_rev","mode","model","first_model","policy_version","first_pass","targets","chunks","batches","limits","config_digest","reasons"]' \
  "$(j "$R" '.plan | keys_unsorted')"
eq "plan: identity fields come from the ledger" '[1,"o/r",7,"'"$SHA"'","origin/main","builtin"]' \
  "$(j "$R" '.plan | [.schema, .repo, .pr, .head_sha, .base_rev, .policy_version]')"
eq "plan: model, first model and mode" '["shadow","claude-opus-5-5","claude-sonnet-5-5"]' "$(j "$R" '.plan | [.mode, .model, .first_model]')"
eq "plan: limits echo the policy" '{"chunk_lines":300,"chunk_bytes":20000,"batch_chunks":5,"max_batches":16}' "$(j "$R" '.plan.limits')"
eq "plan: a plain shadow plan carries no reasons" '[[],[]]' "$(j "$R" '[.reasons, .plan.reasons]')"
eq "plan: first pass reasons are the outcome codes" '["t2"]' "$(j "$R" '.plan.first_pass.reasons')"
eq "plan: config digest is the fixture root digest" "$(second_config_digest "$ROOT")" "$(jr "$R" '.plan.config_digest')"
eq "plan: second_plan exits 0 on a plan" 0 "$(plan > /dev/null; echo $?)"

silent() {
  local r
  r=$(plan)
  [ "$(jr "$r" '[.mode, (.reasons | length), (.plan == null)] | @csv')" = '"skip",0,true' ]
}
fix "$T2_ONE" ""
check "eligibility: a REVIEWED first pass plans nothing and says nothing" "silent"
fix "$T2_ONE" t2
check "eligibility: second_check mode off plans nothing and says nothing" "POLICY='$(policy_with '.second_check.mode = "off"')' silent"
check "eligibility: no SECOND_CHECK_WORKFLOW plans nothing and says nothing" "SECOND_CHECK_WORKFLOW= silent"
check "eligibility: SECOND_CHECK_WORKFLOW=0 plans nothing and says nothing" "SECOND_CHECK_WORKFLOW=0 silent"
check "eligibility: SECOND_CHECK_WORKFLOW=true is not 1 and says nothing" "SECOND_CHECK_WORKFLOW=true silent"
check "eligibility: mode off wins over an unresolvable reason (no comment line)" "fix '$T2_ONE' important,t2; POLICY='$(policy_with '.second_check.mode = "off"')' silent"
fix "$T2_ONE" t2

skip_codes() { jr "$1" '[.reasons[].code] | join(",")'; }
for code in error review_config important outside_diff exec_log human_floor; do
  fix "$T2_ONE" "t2,$code"
  R=$(plan)
  eq "eligibility: reason $code is not resolvable, no plan" 'skip,not_resolvable,true' "$(jr "$R" '[.mode, .reasons[0].code, (.plan == null)] | join(",")')"
  check "eligibility: the not-resolvable line names $code" "[[ \"\$(jr '$R' '.reasons[0].text')\" == *'not resolvable'*'${BT}${code}${BT}'* ]]"
done
fix "$T2_ONE" "t2,important,size,outside_diff"
R=$(plan)
eq "eligibility: only the unresolvable codes are named" 'not resolvable: `important`, `outside_diff`' "$(jr "$R" '.reasons[0].text')"
fix "$T2_ONE" "unseen,size,t2"
eq "eligibility: unseen, size and t2 are all resolvable" shadow "$(jr "$(plan)" .mode)"
fix "$T2_ONE" "t2,size"
eq "eligibility: a narrowed resolvable list makes size unresolvable" 'skip,not resolvable: `size`' \
  "$(jr "$(POLICY=$(policy_with '.second_check.resolvable = ["t2"]') plan)" '[.mode, .reasons[0].text] | join(",")')"
eq "eligibility: a resolvable code with no target rule is not resolvable" 'skip,not resolvable: `bogus`' \
  "$(fix "$T2_ONE" "t2,bogus"; jr "$(POLICY=$(policy_with '.second_check.resolvable = ["t2","bogus"]') plan)" '[.mode, .reasons[0].text] | join(",")')"
fix "$T2_ONE" t2

FLOOR_ONE=$(jq -c '.[1].human_floor = true' <<< "$T2_ONE")
fix "$FLOOR_ONE" t2
R=$(plan)
eq "eligibility: a floor file stops the second check even with a resolvable reason" 'skip,human_floor,true' "$(jr "$R" '[.mode, .reasons[0].code, (.plan == null)] | join(",")')"
check "eligibility: the floor line names the file as a code span" "[[ \"\$(jr '$R' '.reasons[0].text')\" == *'${BT}src/app.ts${BT}'* ]]"
fix "$T2_ONE" t2
L_FLOOR=$(jq -c '.files[2].human_floor = true' <<< "$LEDGER")
eq "eligibility: a floor flag in the ledger alone is enough" human_floor "$(skip_codes "$(plan_with "$L_FLOOR" "$FILES")")"
F_FLOOR=$(jq -c '.[2].human_floor = true' <<< "$FILES")
eq "eligibility: a floor flag in the classified files alone is enough" human_floor "$(skip_codes "$(plan_with "$LEDGER" "$F_FLOOR")")"
L_NOFLAG=$(jq -c 'del(.files[2].human_floor)' <<< "$LEDGER")
eq "eligibility: a ledger file with no human_floor flag counts as floor" human_floor "$(skip_codes "$(plan_with "$L_NOFLAG" "$FILES")")"
L_NULLFLAG=$(jq -c '.files[2].human_floor = null' <<< "$LEDGER")
eq "eligibility: a null human_floor flag counts as floor" human_floor "$(skip_codes "$(plan_with "$L_NULLFLAG" "$FILES")")"
F_SKIPFLOOR=$(jq -c '.[3].human_floor = true' <<< "$FILES")
eq "eligibility: a skipped file on the floor still stops it" human_floor "$(skip_codes "$(plan_with "$LEDGER" "$F_SKIPFLOOR")")"

eq "eligibility: same model" 'skip,same_model' "$(jr "$(FIRST_MODEL=claude-opus-5-5 plan)" '[.mode, .reasons[0].code] | join(",")')"
eq "eligibility: empty FIRST_MODEL" 'skip,same_model' "$(jr "$(FIRST_MODEL='' plan)" '[.mode, .reasons[0].code] | join(",")')"
eq "eligibility: unset FIRST_MODEL" 'skip,same_model' "$(jr "$(unset FIRST_MODEL; SECOND_CHECK_WORKFLOW=1 second_plan "$LEDGER" "$FILES" "$P0" "$CHANGES")" '[.mode, .reasons[0].code] | join(",")')"
check "eligibility: the same_model line names same_model" "[[ \"\$(jr \"\$(FIRST_MODEL=claude-opus-5-5 plan)\" '.reasons[0].text')\" == *same_model* ]]"
eq "eligibility: another model is fine" shadow "$(jr "$(FIRST_MODEL=claude-haiku-5 plan)" .mode)"

BIN=$(jq -c '.[0].binary = true' <<< "$T2_ONE")
fix "$BIN" t2
R=$(plan)
eq "eligibility: a binary target is unreviewable" 'skip,unreviewable,true' "$(jr "$R" '[.mode, .reasons[0].code, (.plan == null)] | join(",")')"
check "eligibility: the unreviewable line names the path" "[[ \"\$(jr '$R' '.reasons[0].text')\" == *'${BT}src/auth/login.ts${BT}'* ]]"
SUB=$(jq -c '.[0].mode_new = "160000"' <<< "$T2_ONE")
fix "$SUB" t2
eq "eligibility: a submodule target is unreviewable" unreviewable "$(skip_codes "$(plan)")"
fix "$T2_ONE" t2
F_OLD=$(jq -c '.[0].mode_old = "160000"' <<< "$FILES")
eq "eligibility: a submodule removed (old mode) is unreviewable" unreviewable "$(skip_codes "$(plan_with "$LEDGER" "$F_OLD")")"
fix "$T2_ONE" t2
F_NOBIN=$(jq -c 'del(.[0].binary)' <<< "$FILES")
eq "eligibility: a target with no binary flag is unreviewable" unreviewable "$(skip_codes "$(plan_with "$LEDGER" "$F_NOBIN")")"
QUOTED='[{"path":"\"src/auth/a\\tb.ts\"","tier":"T2","lines":2}]'
fix "$QUOTED" t2
eq "eligibility: a path git quotes is unreviewable" unreviewable "$(skip_codes "$(plan)")"
BIN_VOUCHED=$(jq -c '.[1].binary = true' <<< "$T2_ONE")
fix "$BIN_VOUCHED" t2
eq "eligibility: a binary file that is not a target does not matter" shadow "$(jr "$(plan)" .mode)"

LONG=$(printf 'x%.0s' $(seq 1 1000))
one_long() {
  fix '[{"path":"a.sh","tier":"T2","lines":1}]' t2
  CHANGES=$(jq -c --arg t "$LONG" '{"a.sh": [["+", 1, $t]]}' <<< null)
}
one_long
POL_FIT=$(policy_with '.second_check.chunk_bytes = 1346')
POL_OVER=$(policy_with '.second_check.chunk_bytes = 1345')
eq "eligibility: a line that, with its file and slice header, just fits is chunkable" shadow "$(jr "$(POLICY=$POL_FIT plan)" .mode)"
R=$(POLICY=$POL_OVER plan)
eq "eligibility: one byte more and the line is unchunkable" 'skip,unchunkable,true' "$(jr "$R" '[.mode, .reasons[0].code, (.plan == null)] | join(",")')"
check "eligibility: the unchunkable line names the path" "[[ \"\$(jr '$R' '.reasons[0].text')\" == *'${BT}a.sh${BT}'* ]]"
MULTI=$(jq -n -c --arg t "$LONG" '{"a.sh": [["+", 1, "short"], ["+", 2, $t]]}')
CHANGES=$MULTI
fix '[{"path":"a.sh","tier":"T2","lines":2}]' t2
CHANGES=$MULTI
eq "eligibility: any single over-long line makes the file unchunkable" unchunkable "$(skip_codes "$(POLICY=$POL_OVER plan)")"
fix '[{"path":"a.sh","tier":"T2","lines":1}]' t2
CHANGES=$(jq -n -c --arg t "$(printf 'é%.0s' $(seq 1 700))" '{"a.sh": [["+", 1, $t]]}')
eq "eligibility: line size is counted in bytes, not characters" unchunkable "$(skip_codes "$(POLICY=$(policy_with '.second_check.chunk_bytes = 1500') plan)")"

many_files() {
  local n="$1"
  fix "$(jq -n -c --argjson n "$n" '[range(0; $n) | {path: "src/auth/f\(.).ts", tier: "T2", lines: 1}]')" t2
}
many_files 80
R=$(plan)
eq "eligibility: exactly max_batches full batches is allowed" shadow "$(jr "$R" .mode)"
eq "eligibility: 80 chunks fill 16 batches" 16 "$(jr "$R" '.plan.batches | length')"
many_files 81
R=$(plan)
eq "eligibility: one chunk over max_batches is too_large" 'skip,too_large,true' "$(jr "$R" '[.mode, .reasons[0].code, (.plan == null)] | join(",")')"
check "eligibility: the too_large line names too_large" "[[ \"\$(jr '$R' '.reasons[0].text')\" == *too_large* ]]"
many_files 6
eq "eligibility: max_batches from the policy is honoured" 'skip,too_large' \
  "$(jr "$(POLICY=$(policy_with '.second_check.max_batches = 1') plan)" '[.mode, .reasons[0].code] | join(",")')"
fix '[{"path":"a/big.ts","tier":"T2","lines":3}]' t2
CHANGES=$(jq -n -c '{"a/big.ts": [range(0; 30000) | ["+", (. + 1), "x"]]}')
FILES=$(jq -c '.[0].added = 30000 | .[0].lines_changed = 30000' <<< "$FILES")
LEDGER=$(jq -c '.files[0].lines_changed = 30000' <<< "$LEDGER")
eq "eligibility: more lines than every chunk can hold is too_large" too_large "$(skip_codes "$(plan)")"

fix "$T2_ONE" t2
eq "eligibility: unchunkable and too_large are not blamed together on a fitting PR" shadow "$(jr "$(plan)" .mode)"

leftovers() { find "$TMP/scratch" -mindepth 1 | wc -l | tr -d ' '; }
mkdir -p "$TMP/scratch"
TMPDIR="$TMP/scratch" plan > /dev/null
eq "cleanup: a plan leaves no temporary directory" 0 "$(leftovers)"
TMPDIR="$TMP/scratch" SECOND_CHECK_WORKFLOW=0 plan > /dev/null
eq "cleanup: a silent skip leaves no temporary directory" 0 "$(leftovers)"
TMPDIR="$TMP/scratch" FIRST_MODEL=claude-opus-5-5 plan > /dev/null
eq "cleanup: a skip leaves no temporary directory" 0 "$(leftovers)"
TMPDIR="$TMP/scratch" FIRST_MODEL=x SECOND_CHECK_WORKFLOW=1 second_plan 'not json' '[]' "$P0" '{}' > /dev/null
eq "cleanup: an error leaves no temporary directory" 0 "$(leftovers)"
eq "cleanup: no temporary directory is an error result, not silence" 'skip,error,1' "$(R=$(TMPDIR="$TMP/none" plan 2> /dev/null); rc=$?; echo "$(jr "$R" '[.mode, .reasons[0].code] | join(",")'),$rc")"
MKTEMP_LOG="$TMP/mktemp.log"
mktemp() {
  printf '%s\n' "$*" >> "$MKTEMP_LOG"
  command mktemp "$@"
}
TMPDIR="$TMP/scratch" plan > /dev/null
eq "cleanup: the temporary directory is made under TMPDIR from an explicit template" "-d $TMP/scratch/second-plan.XXXXXX" "$(tail -n 1 "$MKTEMP_LOG")"
eq "cleanup: that directory is gone afterwards" 0 "$(leftovers)"
unset -f mktemp

expect_error() {
  local r rc
  r=$(plan)
  rc=$?
  [ "$rc" -eq 1 ] && [ "$(jr "$r" '[.mode, .reasons[0].code, (.plan == null)] | join(",")')" = 'skip,error,true' ]
}
good_ledger=$LEDGER
LEDGER='not json'
check "error: an unreadable ledger fails closed with an error reason" expect_error
LEDGER='{}'
check "error: a ledger with no outcome fails closed" expect_error
LEDGER=$(jq -c '.outcome.decision = "maybe"' <<< "$good_ledger")
check "error: an unknown first-pass decision fails closed" expect_error
LEDGER=$(jq -c '.outcome.reasons = []' <<< "$good_ledger")
check "error: needs-human with no reason fails closed" expect_error
LEDGER=$(jq -c '.head_sha = "abc123"' <<< "$good_ledger")
check "error: a head that is not a full commit id fails closed" expect_error
LEDGER=$(jq -c '.head_sha = ("A" * 40)' <<< "$good_ledger")
check "error: an upper-case head fails closed" expect_error
LEDGER=$(jq -c '.pr = "7"' <<< "$good_ledger")
check "error: a PR that is not a number fails closed" expect_error
LEDGER=$(jq -c '.files += [.files[0]]' <<< "$good_ledger")
check "error: a duplicated ledger path fails closed" expect_error
LEDGER=$(jq -c '.files[0].path = "other.ts"' <<< "$good_ledger")
check "error: ledger and classified files that disagree on paths fail closed" expect_error
LEDGER=$good_ledger
CHANGES='[]'
check "error: a diff map that is not an object fails closed" expect_error
CHANGES=$(jq -c '.["src/auth/login.ts"] |= .[:2]' <<< "$(fix "$T2_ONE" t2; echo "$CHANGES")")
fix "$T2_ONE" t2
CHANGES=$(jq -c '.["src/auth/login.ts"] |= .[:2]' <<< "$CHANGES")
check "error: a target whose changed lines are not all in the diff map fails closed" expect_error
fix "$T2_ONE" t2
POLICY=$(policy_with '.second_check.model = "opus 5; rm"')
check "error: a model id with spaces or shell characters fails closed" expect_error
POLICY=$(policy_with '.second_check.model = ""')
check "error: an empty model fails closed" expect_error
POLICY=$(policy_with '.second_check.model = "x\ny"')
check "error: a model with a newline fails closed" expect_error
POLICY=$(policy_with '.second_check.chunk_lines = 0')
check "error: a zero chunk_lines fails closed" expect_error
POLICY=$(policy_with '.second_check.batch_chunks = 2.5')
check "error: a fractional batch_chunks fails closed" expect_error
POLICY=$(policy_with 'del(.second_check.base_turns)')
check "error: a missing base_turns fails closed" expect_error
POLICY=$(policy_with '.second_check.resolvable = "t2"')
check "error: a resolvable list that is not an array fails closed" expect_error
POLICY=$(policy_with '.second_check.mode = "auto"')
check "error: an unknown mode fails closed" expect_error
POLICY=$(policy_with 'del(.second_check)')
check "error: a policy with no second_check fails closed" expect_error
POLICY=
check "error: the error line says the second check could not be planned" "[[ \"\$(FIRST_MODEL=x SECOND_CHECK_WORKFLOW=1 second_plan 'not json' '[]' '$P0' '{}' | jq -r '.reasons[0].text')\" == 'error: the second check could not be planned: '* ]]"
BAD_MSG=$(FIRST_MODEL=x SECOND_CHECK_WORKFLOW=1 second_plan '{"x":1}' '[]' "$P0" '{}' | jq -r '.reasons[0].text')
eq "error: the error text is a single line" 1 "$(printf '%s\n' "$BAD_MSG" | wc -l | tr -d ' ')"
check "error: the error text has no backtick" "[[ \"\$BAD_MSG\" != *'${BT}'* ]]"
fix "$T2_ONE" t2

PATH_BT=$(jq -n -c --arg bt "$BT" '[{path: ("a" + $bt + "b.ts"), tier: "T2", lines: 1, binary: true}]')
fix "$PATH_BT" t2
check "text: a path with a backtick cannot break out of its code span" "[[ \"\$(jr \"\$(plan)\" '.reasons[0].text')\" == *\"\${BT}a'b.ts\${BT}\"* ]]"
fix '[{"path":"p1","tier":"T2","lines":1,"binary":true},{"path":"p2","tier":"T2","lines":1,"binary":true},{"path":"p3","tier":"T2","lines":1,"binary":true},{"path":"p4","tier":"T2","lines":1,"binary":true},{"path":"p5","tier":"T2","lines":1,"binary":true},{"path":"p6","tier":"T2","lines":1,"binary":true},{"path":"p7","tier":"T2","lines":1,"binary":true}]' t2
check "text: at most five paths are listed and the rest counted" "[[ \"\$(jr \"\$(plan)\" '.reasons[0].text')\" == *'${BT}p5${BT} and 2 more' ]]"
fix "$T2_ONE" t2

R=$(plan)
eq "targets: T2 alone targets only the T2 file with its line count" '[{"path":"src/auth/login.ts","reasons":["t2"],"lines":4}]' "$(j "$R" '.plan.targets')"
eq "targets: covered non-targets are vouched for, skipped ones are not" '["docs/a.md","src/app.ts"]' "$(j "$R" '.plan.first_pass.vouched')"

U_SPEC='[{"path":"src/a.ts","lines":6,"status":"unseen"},{"path":"src/b.ts","lines":2},{"path":"src/c.ts","lines":2,"status":"read"},{"path":"yarn.lock","lines":9,"status":"skipped"}]'
fix "$U_SPEC" unseen
R=$(plan)
eq "targets: unseen alone targets only the unseen file" '[{"path":"src/a.ts","reasons":["unseen"],"lines":6}]' "$(j "$R" '.plan.targets')"
eq "targets: an unseen file is covered whole, not only the missing lines" 6 "$(jr "$R" '[.plan.chunks[].lines] | add')"
eq "targets: vouched lists the covered files" '["src/b.ts","src/c.ts"]' "$(j "$R" '.plan.first_pass.vouched')"

fix "$U_SPEC" size
R=$(plan)
eq "targets: size targets every non-skipped file" '["src/a.ts","src/b.ts","src/c.ts"]' "$(j "$R" '[.plan.targets[].path]')"
eq "targets: size reasons" '[["size"],["size"],["size"]]' "$(j "$R" '[.plan.targets[].reasons]')"
eq "targets: size leaves nobody vouched" '[]' "$(j "$R" '.plan.first_pass.vouched')"

UNION='[{"path":"src/z.ts","lines":2},{"path":"src/auth/login.ts","tier":"T2","lines":3,"status":"unseen"},{"path":"src/auth/keys.ts","tier":"T2","lines":3},{"path":"src/m.ts","lines":1,"status":"unseen"},{"path":"docs/a.md","tier":"T0","lines":1,"status":"read"},{"path":"x.lock","lines":4,"status":"skipped"}]'
fix "$UNION" t2,unseen
R=$(plan)
eq "targets: t2 plus unseen merge reasons, sorted by path" \
  '[{"path":"src/auth/keys.ts","reasons":["t2"]},{"path":"src/auth/login.ts","reasons":["t2","unseen"]},{"path":"src/m.ts","reasons":["unseen"]}]' \
  "$(j "$R" '[.plan.targets[] | {path, reasons}]')"
eq "targets: the vouched files are the covered non-targets" '["docs/a.md","src/z.ts"]' "$(j "$R" '.plan.first_pass.vouched')"
eq "targets: first-pass reasons keep their order" '["t2","unseen"]' "$(j "$R" '.plan.first_pass.reasons')"
fix "$UNION" t2,unseen,size
R=$(plan)
eq "targets: t2, unseen and size target every non-skipped file" '["docs/a.md","src/auth/keys.ts","src/auth/login.ts","src/m.ts","src/z.ts"]' "$(j "$R" '[.plan.targets[].path]')"
eq "targets: a T2 unseen file lists t2, unseen, size in that order" '["t2","unseen","size"]' "$(j "$R" '.plan.targets[] | select(.path == "src/auth/login.ts") | .reasons')"
eq "targets: an unrelated T1 file under size has size only" '["size"]' "$(j "$R" '.plan.targets[] | select(.path == "src/z.ts") | .reasons')"

fix '[{"path":"src/auth/b.ts","tier":"T2","lines":1},{"path":"src/auth/a.ts","tier":"T2","lines":1},{"path":"src/auth/B.ts","tier":"T2","lines":1}]' t2
eq "targets: sorted by path in code point order" '["src/auth/B.ts","src/auth/a.ts","src/auth/b.ts"]' "$(j "$(plan)" '[.plan.targets[].path]')"
fix '[{"path":"src/a.ts","lines":2,"status":"skipped"}]' unseen
eq "targets: a reason with no target file fails closed" 'skip,error' "$(jr "$(plan)" '[.mode, .reasons[0].code] | join(",")')"

render_check() {
  jq -n -c -L "$LIB" --slurpfile plan <(printf '%s' "$1") --slurpfile ch <(printf '%s' "$2") '
    include "diff-parse";
    $plan[0].plan as $p | $ch[0] as $ch
    | [$p.chunks[] | . as $c | ($ch[$c.path] // []) as $e
       | ("diff --git a/\($c.path) b/\($c.path)"),
         ($c.slices[] | . as $s
           | "@@ -\($s.old[0]),\($s.old[1]) +\($s.new[0]),\($s.new[1]) @@",
             ($e[] | select(.[0] == "-" and .[1] >= $s.old[0] and .[1] < $s.old[0] + $s.old[1]) | "-" + .[2]),
             ($e[] | select(.[0] == "+" and .[1] >= $s.new[0] and .[1] < $s.new[0] + $s.new[1]) | "+" + .[2]))]
    | join("\n") | parse_diff(true).entries as $got
    | [$p.targets[].path] | all(. as $path | (($got[$path] // []) | sort) == (($ch[$path] // []) | sort))'
}
credited() { [ "$(render_check "$1" "$2")" = true ]; }

fix '[{"path":"src/auth/a.ts","tier":"T2","lines":10}]' t2
R=$(plan)
eq "chunks: a small file is one chunk with one slice" '[{"id":"c1","path":"src/auth/a.ts","slices":[{"old":[0,0],"new":[1,10]}],"lines":10}]' "$(j "$R" '.plan.chunks')"
check "chunks: the wrapper output of the plan credits every real entry exactly once" "credited '$R' '$CHANGES'"

pure_add() {
  jq -n -c --argjson n "$1" '{"src/auth/a.ts": [range(0; $n) | ["+", (. + 10), "added \(.)"]]}'
}
CHANGES=$(pure_add 700)
FILES=$(jq -c '.[0].added = 700 | .[0].lines_changed = 700' <<< "$FILES")
LEDGER=$(jq -c '.files[0].lines_changed = 700' <<< "$LEDGER")
R=$(plan)
eq "chunks: a 700-line hunk becomes three chunks of 300, 300 and 100 lines" '[300,300,100]' "$(j "$R" '[.plan.chunks[].lines]')"
eq "chunks: the slices continue where the last one stopped (count-0 old side keeps the line before)" \
  '[[[9,0],[10,300]],[[9,0],[310,300]],[[9,0],[610,100]]]' "$(j "$R" '[.plan.chunks[] | [.slices[] | [.old, .new]] | .[0]]')"
check "chunks: the split slices credit every one of the 700 lines exactly once" "credited '$R' '$CHANGES'"
eq "chunks: ids run c1 to c3" '["c1","c2","c3"]' "$(j "$R" '[.plan.chunks[].id]')"
eq "chunks: the 700-line target reports 700 lines" 700 "$(jr "$R" '.plan.targets[0].lines')"

MIXED=$(jq -n -c '{"src/auth/a.ts": ([range(0; 5) | ["-", (. + 10), "gone \(.)"]] + [range(0; 700) | ["+", (. + 10), "added \(.)"]])}')
CHANGES=$MIXED
FILES=$(jq -c '.[0].added = 700 | .[0].deleted = 5 | .[0].lines_changed = 705' <<< "$FILES")
LEDGER=$(jq -c '.files[0].lines_changed = 705' <<< "$LEDGER")
R=$(plan)
eq "chunks: a hunk with deletions then additions splits across chunks at 300 lines" '[300,300,105]' "$(j "$R" '[.plan.chunks[].lines]')"
eq "chunks: the first slice holds the deletions then additions" '{"old":[10,5],"new":[10,295]}' "$(j "$R" '.plan.chunks[0].slices[0]')"
eq "chunks: later slices of the hunk have an empty old side after the deletions" '{"old":[14,0],"new":[305,300]}' "$(j "$R" '.plan.chunks[1].slices[0]')"
check "chunks: deletions-then-additions slices credit every real entry exactly once" "credited '$R' '$CHANGES'"
CHANGES=$(jq -n -c '{"src/auth/a.ts": [range(0; 700) | ["-", (. + 10), "gone \(.)"]]}')
FILES=$(jq -c '.[0].added = 0 | .[0].deleted = 700 | .[0].lines_changed = 700' <<< "$FILES")
LEDGER=$(jq -c '.files[0].lines_changed = 700' <<< "$LEDGER")
R=$(plan)
eq "chunks: a deletion-only hunk keeps the new start one before the hunk" '{"old":[10,300],"new":[9,0]}' "$(j "$R" '.plan.chunks[0].slices[0]')"
check "chunks: deletion-only slices credit every real entry exactly once" "credited '$R' '$CHANGES'"

multi_hunks() {
  local sizes="$1" n
  n=$(jq 'add' <<< "$sizes")
  CHANGES=$(jq -n -c --argjson sizes "$sizes" '
    {at: 10, out: []}
    | reduce range(0; $sizes | length) as $i (.;
        . as $s | .out += [range(0; $sizes[$i]) | ["+", ($s.at + .), "h\($i) l\(.)"]] | .at += $sizes[$i] + 5)
    | {"src/auth/a.ts": .out}')
  FILES=$(jq -c --argjson n "$n" '.[0].added = $n | .[0].deleted = 0 | .[0].lines_changed = $n' <<< "$FILES")
  LEDGER=$(jq -c --argjson n "$n" '.files[0].lines_changed = $n' <<< "$LEDGER")
}
multi_hunks '[100,100,100]'
R=$(plan)
eq "chunks: three 100-line hunks fit one 300-line chunk as three slices" '[[3]]' "$(j "$R" '[[.plan.chunks[] | .slices | length]]')"
eq "chunks: those three slices sit at each hunk with the old side one line before it" '[[[9,0],[10,100]],[[14,0],[115,100]],[[19,0],[220,100]]]' "$(j "$R" '[.plan.chunks[0].slices[] | [.old, .new]]')"
check "chunks: separate hunks credit every real entry exactly once" "credited '$R' '$CHANGES'"
multi_hunks '[100,100,100,100]'
R=$(plan)
eq "chunks: a fourth 100-line hunk starts a new chunk, never splitting a hunk that fits" '[300,100]' "$(j "$R" '[.plan.chunks[].lines]')"
multi_hunks '[250,100]'
R=$(plan)
eq "chunks: a hunk that does not fit the open chunk but fits a new one moves whole" '[250,100]' "$(j "$R" '[.plan.chunks[].lines]')"
multi_hunks '[10,700,20]'
R=$(plan)
eq "chunks: an oversize hunk starts a fresh chunk and the next hunk joins its last piece" '[10,300,300,120]' "$(j "$R" '[.plan.chunks[].lines]')"
eq "chunks: the joined last chunk holds the leftover piece and the next hunk" 2 "$(jr "$R" '.plan.chunks[3].slices | length')"
check "chunks: a mix of small and oversize hunks credits every entry exactly once" "credited '$R' '$CHANGES'"
eq "chunks: chunk_lines from the policy is honoured" '[7,7,6]' \
  "$(multi_hunks '[20]'; j "$(POLICY=$(policy_with '.second_check.chunk_lines = 7') plan)" '[.plan.chunks[].lines]')"

long_lines() {
  local n="$1" per="$2" text
  text=$(printf 'y%.0s' $(seq 1 998))
  CHANGES=$(jq -n -c --arg t "$text" --argjson n "$n" --argjson per "$per" '
    {at: 10, out: []}
    | reduce range(0; $n) as $i (.; . as $s | .out += [range(0; $per) | ["+", ($s.at + .), $t]] | .at += $per + 5)
    | {"src/auth/a.ts": .out}')
  FILES=$(jq -c --argjson n "$((n * per))" '.[0].added = $n | .[0].deleted = 0 | .[0].lines_changed = $n' <<< "$FILES")
  LEDGER=$(jq -c --argjson n "$((n * per))" '.files[0].lines_changed = $n' <<< "$LEDGER")
}
POL_B5000=$(policy_with '.second_check.chunk_bytes = 5000')
long_lines 1 20
R=$(POLICY=$POL_B5000 plan)
eq "chunks: chunk_bytes cuts an oversize hunk into 4-line pieces (216 file + 128 slice + 4 x 1000)" '[4,4,4,4,4]' "$(j "$R" '[.plan.chunks[].lines]')"
check "chunks: byte-split slices credit every real entry exactly once" "credited '$R' '$CHANGES'"
long_lines 10 1
R=$(POLICY=$POL_B5000 plan)
eq "chunks: chunk_bytes packs whole one-line hunks four to a chunk" '[4,4,2]' "$(j "$R" '[.plan.chunks[].lines]')"

fix '[{"path":"bin/tool","tier":"T2","lines":0}]' t2
CHANGES='{}'
R=$(plan)
eq "chunks: a target with no changed lines gets one header-only chunk" '[{"id":"c1","path":"bin/tool","slices":[],"lines":0}]' "$(j "$R" '.plan.chunks')"
eq "chunks: its target line count is zero" 0 "$(jr "$R" '.plan.targets[0].lines')"
CHANGES='{"bin/tool":[]}'
eq "chunks: an explicit empty entry list is the same" '[{"id":"c1","path":"bin/tool","slices":[],"lines":0}]' "$(j "$(plan)" '.plan.chunks')"

fix '[{"path":"src/auth/z.ts","tier":"T2","lines":2},{"path":"src/auth/a.ts","tier":"T2","lines":2},{"path":"bin/hdr","tier":"T2","lines":0}]' t2
CHANGES=$(jq -c '. + {"src/auth/a.ts": [["+",1,"x"],["+",2,"y"],["+",20,"z"]]}' <<< "$CHANGES")
FILES=$(jq -c '.[1].added = 3 | .[1].lines_changed = 3' <<< "$FILES")
LEDGER=$(jq -c '.files[1].lines_changed = 3' <<< "$LEDGER")
R=$(plan)
eq "chunks: ids run in path order then hunk order" '[["c1","bin/hdr"],["c2","src/auth/a.ts"],["c3","src/auth/z.ts"]]' "$(j "$R" '[.plan.chunks[] | [.id, .path]]')"
eq "chunks: two hunks of one file are two slices in line order" '[[[0,0],[1,2]],[[17,0],[20,1]]]' "$(j "$R" '[.plan.chunks[1].slices[] | [.old, .new]]')"
check "chunks: a header-only chunk beside real ones still credits the others exactly once" "credited '$R' '$CHANGES'"

many_files 11
R=$(plan)
eq "batches: 11 chunks make b1 b2 b3 holding 5, 5 and 1" '[["b1",["c1","c2","c3","c4","c5"]],["b2",["c6","c7","c8","c9","c10"]],["b3",["c11"]]]' "$(j "$R" '[.plan.batches[] | [.id, .chunks]]')"
eq "batches: max_turns is base_turns + turns_per_chunk * chunks" '[25,25,13]' "$(j "$R" '[.plan.batches[].max_turns]')"
eq "batches: batch_chunks from the policy is honoured" '[[2,2,2,2,2,1]]' "$(j "$(POLICY=$(policy_with '.second_check.batch_chunks = 2') plan)" '[[.plan.batches[].chunks | length]]')"
eq "batches: turns from the policy are honoured" '[24,24,12]' "$(j "$(POLICY=$(policy_with '.second_check.base_turns = 9') plan)" '[.plan.batches[].max_turns]')"
eq "batches: zero turns_per_chunk is allowed" '[10,10,10]' "$(j "$(POLICY=$(policy_with '.second_check.turns_per_chunk = 0') plan)" '[.plan.batches[].max_turns]')"
many_files 80
R=$(plan)
eq "batches: 80 chunks give b1 to b16" '["b1","b16"]' "$(j "$R" '[.plan.batches[0].id, .plan.batches[-1].id]')"
eq "batches: every chunk is in exactly one batch" 80 "$(jr "$R" '[.plan.batches[].chunks[]] | unique | length')"

fix "$T2_ONE" t2
write_record() {
  jq -n -c --arg d "$1" --argjson p "$2" --argjson t "$3" '{config_digest: $d, passed: $p, total: $t, run_id: "123", date: "2026-12-20"}' > "$ROOT/scripts/claude-review-lib/second-check-eval.json"
}
DIGEST=$(second_config_digest "$ROOT")
ENF=$(policy_with '.second_check.mode = "enforce"')
write_record "$DIGEST" 21 21
R=$(POLICY=$ENF plan)
eq "mode: shadow stays shadow with a matching record" shadow "$(jr "$(plan)" .mode)"
eq "mode: enforce with a matching record is enforce" 'enforce,enforce' "$(jr "$R" '[.mode, .plan.mode] | join(",")')"
eq "mode: a verified enforce carries no reasons" '[[],[]]' "$(j "$R" '[.reasons, .plan.reasons]')"
unverified() {
  local r
  r=$(POLICY=$ENF plan)
  [ "$(jr "$r" '[.mode, .plan.mode, .reasons[0].code, (.plan.reasons | join(","))] | join(",")')" = 'shadow,shadow,enforce_unverified,enforce_unverified' ]
}
echo '{}' > "$ROOT/scripts/claude-review-lib/second-check-eval.json"
check "mode: enforce with an empty record runs as shadow with enforce_unverified" unverified
write_record "0000000000000000000000000000000000000000000000000000000000000000" 21 21
check "mode: enforce with another configuration's digest runs as shadow" unverified
write_record "$DIGEST" 20 21
check "mode: enforce with passed below total runs as shadow" unverified
write_record "$DIGEST" 0 0
check "mode: enforce with an empty run (0 of 0) runs as shadow" unverified
write_record "$DIGEST" 22 21
check "mode: enforce with passed above total runs as shadow" unverified
rm "$ROOT/scripts/claude-review-lib/second-check-eval.json"
check "mode: enforce with no record file runs as shadow" unverified
echo 'not json' > "$ROOT/scripts/claude-review-lib/second-check-eval.json"
check "mode: enforce with an unreadable record runs as shadow" unverified
echo '[]' > "$ROOT/scripts/claude-review-lib/second-check-eval.json"
check "mode: enforce with a record that is not an object runs as shadow" unverified
echo '{"config_digest":"'"$DIGEST"'","passed":"21","total":"21"}' > "$ROOT/scripts/claude-review-lib/second-check-eval.json"
check "mode: enforce with string counts runs as shadow" unverified
write_record "$DIGEST" 21 21
check "mode: the enforce_unverified line says enforce was requested but is unverified" "[[ \"\$(jr \"\$(POLICY=\$(policy_with '.second_check.mode = \"enforce\"') CR_TOOLS_ROOT='$TMP/none' plan)\" '.reasons[0].text')\" == *'enforce requested'*'no passing adversarial record'* ]]"
NOJOB="$TMP/nojob"
mkroot "$NOJOB"
grep -v '^  second-analyze:' "$NOJOB/.github/workflows/claude-review.yml" > "$NOJOB/wf" && mv "$NOJOB/wf" "$NOJOB/.github/workflows/claude-review.yml"
R=$(CR_TOOLS_ROOT=$NOJOB POLICY=$ENF plan)
eq "mode: a workflow with no second-analyze job cannot verify enforce" 'shadow,enforce_unverified,null' "$(jr "$R" '[.mode, .reasons[0].code, (.plan.config_digest | tostring)] | join(",")')"
eq "mode: with no digest, shadow still plans" shadow "$(jr "$(CR_TOOLS_ROOT=$NOJOB plan)" .mode)"
eq "mode: a missing tools root cannot verify enforce either" 'shadow,enforce_unverified' "$(jr "$(CR_TOOLS_ROOT=$TMP/none POLICY=$ENF plan)" '[.mode, .reasons[0].code] | join(",")')"

D0=$(second_config_digest "$ROOT")
check "digest: it is a sha256 hex" "[[ '$D0' =~ ^[0-9a-f]{64}\$ ]]"
eq "digest: it is stable" "$D0" "$(second_config_digest "$ROOT")"
eq "digest: the root defaults to CR_TOOLS_ROOT" "$D0" "$(second_config_digest)"
cp -R "$ROOT" "$TMP/copy"
eq "digest: another checkout with the same bytes has the same digest" "$D0" "$(second_config_digest "$TMP/copy")"
sed 's/echo gate/echo gate changed/' "$ROOT/.github/workflows/claude-review.yml" > "$TMP/copy/.github/workflows/claude-review.yml"
eq "digest: editing another job does not change it" "$D0" "$(second_config_digest "$TMP/copy")"
sed 's/echo check/echo check changed/' "$ROOT/.github/workflows/claude-review.yml" > "$TMP/copy/.github/workflows/claude-review.yml"
eq "digest: editing the job after second-analyze does not change it" "$D0" "$(second_config_digest "$TMP/copy")"
{ echo '# header comment'; cat "$ROOT/.github/workflows/claude-review.yml"; } > "$TMP/copy/.github/workflows/claude-review.yml"
eq "digest: editing outside any job does not change it" "$D0" "$(second_config_digest "$TMP/copy")"
sed 's/echo second/echo second changed/' "$ROOT/.github/workflows/claude-review.yml" > "$TMP/copy/.github/workflows/claude-review.yml"
check "digest: editing the second-analyze job changes it" "[ '$D0' != \"\$(second_config_digest '$TMP/copy')\" ]"
sed 's/runs-on: ubuntu-latest/runs-on: ubuntu-latest/' "$ROOT/.github/workflows/claude-review.yml" > "$TMP/copy/.github/workflows/claude-review.yml"
cp "$LIB/default-policy.json" "$TMP/copy/scripts/claude-review-lib/default-policy.json"
jq '.second_check.model = "claude-opus-5-6"' "$LIB/default-policy.json" > "$TMP/copy/scripts/claude-review-lib/default-policy.json"
check "digest: changing second_check.model changes it" "[ '$D0' != \"\$(second_config_digest '$TMP/copy')\" ]"
for edit in '.second_check.chunk_lines = 200' '.second_check.chunk_bytes = 10000' '.second_check.batch_chunks = 4' '.second_check.max_batches = 17' \
  '.second_check.turns_per_chunk = 4' '.second_check.base_turns = 11' '.second_check.resolvable += ["important"]' \
  '.second_check.resolvable = ["t2", "unseen"]' '.second_check.resolvable = ["size", "unseen", "t2"]' '.second_check.extra = 1'; do
  jq "$edit" "$LIB/default-policy.json" > "$TMP/copy/scripts/claude-review-lib/default-policy.json"
  check "digest: the policy edit '$edit' changes it" "[ '$D0' != \"\$(second_config_digest '$TMP/copy')\" ]"
done
jq '.second_check.mode = "enforce"' "$LIB/default-policy.json" > "$TMP/copy/scripts/claude-review-lib/default-policy.json"
eq "digest: the mode, which a repo sets, does not change it" "$D0" "$(second_config_digest "$TMP/copy")"
jq '.max_changed_lines = 5 | .t2 += ["x/**"]' "$LIB/default-policy.json" > "$TMP/copy/scripts/claude-review-lib/default-policy.json"
eq "digest: keys outside second_check do not change it" "$D0" "$(second_config_digest "$TMP/copy")"
jq '.second_check |= (to_entries | reverse | from_entries)' "$LIB/default-policy.json" > "$TMP/copy/scripts/claude-review-lib/default-policy.json"
eq "digest: the reordered policy really lists second_check keys backwards" '"base_turns"' "$(jq -c '.second_check | keys_unsorted | .[0]' "$TMP/copy/scripts/claude-review-lib/default-policy.json")"
eq "digest: the order of second_check keys does not change it" "$D0" "$(second_config_digest "$TMP/copy")"
cp "$LIB/default-policy.json" "$TMP/copy/scripts/claude-review-lib/default-policy.json"
for f in second-plan.sh second-plan.jq; do
  { cat "$ROOT/scripts/claude-review-lib/$f"; echo; } > "$TMP/copy/scripts/claude-review-lib/$f"
  check "digest: editing the planner file $f changes it" "[ '$D0' != \"\$(second_config_digest '$TMP/copy')\" ]"
  check "digest: with $f missing there is no digest" "mv '$TMP/copy/scripts/claude-review-lib/$f' '$TMP/$f.gone' && ! second_config_digest '$TMP/copy' > /dev/null"
  cp "$ROOT/scripts/claude-review-lib/$f" "$TMP/copy/scripts/claude-review-lib/$f"
done
eq "digest: restoring the planner files restores it" "$D0" "$(second_config_digest "$TMP/copy")"
printf '#!/bin/bash\necho show changed\n' > "$TMP/copy/scripts/claude-review-show.sh"
check "digest: changing the show script changes it" "[ '$D0' != \"\$(second_config_digest '$TMP/copy')\" ]"
check "digest: no second-analyze job means no digest" "! second_config_digest '$NOJOB' > /dev/null"
rm "$TMP/copy/scripts/claude-review-show.sh"
check "digest: no show script means no digest" "! second_config_digest '$TMP/copy' > /dev/null"
check "digest: a missing root means no digest" "! second_config_digest '$TMP/none' > /dev/null"
jq 'del(.second_check.model)' "$LIB/default-policy.json" > "$TMP/copy/scripts/claude-review-lib/default-policy.json"
printf '#!/bin/bash\n' > "$TMP/copy/scripts/claude-review-show.sh"
check "digest: no model means no digest" "! second_config_digest '$TMP/copy' > /dev/null"
sed 's/^  second-analyze:/  second-analyze-x:/' "$ROOT/.github/workflows/claude-review.yml" > "$TMP/nojob/.github/workflows/claude-review.yml"
check "digest: a job whose name merely starts with second-analyze is not the job" "! second_config_digest '$TMP/nojob' > /dev/null"
sed 's/^  second-analyze:/  second-analyze: # note/' "$ROOT/.github/workflows/claude-review.yml" > "$TMP/nojob/.github/workflows/claude-review.yml"
check "digest: a trailing comment on the job key still finds the job" "second_config_digest '$TMP/nojob' > /dev/null"

write_record "$D0" 21 21
check "eval_ok: a matching record with passed == total > 0 holds" "second_eval_ok '$ROOT'"
check "eval_ok: the root defaults to CR_TOOLS_ROOT" "second_eval_ok"
STALE_N=0
for edit in '.second_check.resolvable += ["important"]' '.second_check.chunk_lines = 301' '.second_check.max_batches = 17'; do
  STALE_N=$((STALE_N + 1))
  STALE="$TMP/stale$STALE_N"
  cp -R "$ROOT" "$STALE"
  jq "$edit" "$LIB/default-policy.json" > "$STALE/scripts/claude-review-lib/default-policy.json"
  check "eval_ok: a record made before the policy edit '$edit' no longer holds" "! second_eval_ok '$STALE'"
  eq "mode: enforce with a record made before '$edit' runs as shadow" 'shadow,enforce_unverified' \
    "$(jr "$(CR_TOOLS_ROOT=$STALE POLICY=$ENF plan)" '[.mode, .reasons[0].code] | join(",")')"
done
write_record "$D0" 20 21
check "eval_ok: passed below total does not hold" "! second_eval_ok '$ROOT'"
write_record "$D0" 0 0
check "eval_ok: zero of zero does not hold" "! second_eval_ok '$ROOT'"
write_record "bad" 21 21
check "eval_ok: another digest does not hold" "! second_eval_ok '$ROOT'"
echo '{}' > "$ROOT/scripts/claude-review-lib/second-check-eval.json"
check "eval_ok: an empty record does not hold" "! second_eval_ok '$ROOT'"
write_record "$D0" 21 21
check "eval_ok: no digest for the root means it does not hold" "! second_eval_ok '$NOJOB'"
eq "the committed record is empty until a live adversarial run lands one" '{}' "$(jq -c . "$LIB/second-check-eval.json")"

G="$TMP/repo"
mkdir -p "$G"
(
  cd "$G" || exit 1
  git init -q -b main .
  git config user.email t@example.invalid
  git config user.name t
  mkdir -p src/auth
  for f in ins_start ins_mid ins_end del_start del_mid del_end repl_more repl_less multi apart gone modeonly; do
    seq 1 40 | sed 's/^/l/' > "$f.txt"
  done
  printf 'a\nb\nlast' > nonl.txt
  seq 1 5 | sed 's/^/v/' > vouched.ts
  echo '{}' > package-lock.json
  seq 1 6 | sed 's/^/auth/' > src/auth/login.ts
  git add .
  git commit -qm base
  git checkout -q -b feature
  { printf 'n1\nn2\n'; cat ins_start.txt; } > t && mv t ins_start.txt
  awk '{print} NR==20{print "x1"; print "x2"; print "x3"}' ins_mid.txt > t && mv t ins_mid.txt
  printf 'e1\ne2\n' >> ins_end.txt
  awk 'NR>2' del_start.txt > t && mv t del_start.txt
  awk 'NR<20 || NR>23' del_mid.txt > t && mv t del_mid.txt
  awk 'NR<39' del_end.txt > t && mv t del_end.txt
  awk 'NR==10{print "r1"; print "r2"; print "r3"; print "r4"; next} {print}' repl_more.txt > t && mv t t2 && mv t2 repl_more.txt
  awk 'NR==10{print "r1"; print "r2"} NR>=10 && NR<=15{next} {print}' repl_less.txt > t && mv t repl_less.txt
  awk 'NR==3{next} NR==6{print "m1";print "m2";print "m3";print "m4";print "m5";next} NR==7{next} NR==14{next} {print} NR==12{print "ins"}' multi.txt > t && mv t multi.txt
  awk 'NR==10{next} {print} NR==11{print "after11"}' apart.txt > t && mv t apart.txt
  git rm -q gone.txt
  seq 1 12 | sed 's/^/new/' > brand_new.txt
  printf 'a\nb\nlastX' > nonl.txt
  chmod +x modeonly.txt
  echo "vouched changed" >> vouched.ts
  echo "{\"a\":1}" > package-lock.json
  echo "auth changed" >> src/auth/login.ts
  git add -A
  git commit -qm change
) > /dev/null 2>&1
HEAD_SHA=$(cd "$G" && git rev-parse feature)
CHG=$(cd "$G" && diff_changes_json main feature)
CHF=$(cd "$G" && changed_files_json main feature "$CHG")
CLS=$(classify_files "$CHF" "$P0")
SHOWN=$(jq -c '{"vouched.ts": .["vouched.ts"], "src/auth/login.ts": .["src/auth/login.ts"]}' <<< "$CHG")
EXECF=$(jq -n -c --argjson s "$SHOWN" '{state: "ok", reads: [], greps: [], shown: $s, headers: ["vouched.ts", "src/auth/login.ts"]}')
LG=$(ledger_build "$CLS" "$EXECF" '[]' '[]' "$P0" "s" o/r 7 "$HEAD_SHA" main "$CHG")
OUTC=$(printf '%s' "$LG" | outcome_compute)
LG=$(jq -c --argjson o "$OUTC" '. + {outcome: $o}' <<< "$LG")
eq "git: the real first-pass reasons are t2 and unseen" 't2,unseen' "$(jr "$LG" '[.outcome.reasons[].code] | join(",")')"
BIG=$(policy_with '.second_check.chunk_lines = 100000 | .second_check.chunk_bytes = 100000000')
GR=$(FIRST_MODEL=claude-sonnet-5-5 SECOND_CHECK_WORKFLOW=1 second_plan "$LG" "$CLS" "$BIG" "$CHG")
eq "git: a real ledger and classification plan in shadow" shadow "$(jr "$GR" .mode)"
eq "git: the covered file is vouched for, the lockfile and nobody else" '["vouched.ts"]' "$(j "$GR" '.plan.first_pass.vouched')"
eq "git: a covered T2 file is a t2 target" '["t2"]' "$(j "$GR" '.plan.targets[] | select(.path == "src/auth/login.ts") | .reasons')"
eq "git: the lockfile is skipped, not targeted" 0 "$(jr "$GR" '[.plan.targets[] | select(.path == "package-lock.json")] | length')"
eq "git: the mode-only file is a header-only target" '[]' "$(j "$GR" '.plan.chunks[] | select(.path == "modeonly.txt") | .slices')"
eq "git: the plan head is the real head commit" "$HEAD_SHA" "$(jr "$GR" .plan.head_sha)"

real_headers() {
  (cd "$G" && git diff --unified=0 --text --no-renames main...feature -- "$1") |
    jq -R -s -r 'split("\n")[] | select(startswith("@@ "))
      | capture("^@@ -(?<os>[0-9]+)(,(?<oc>[0-9]+))? \\+(?<ns>[0-9]+)(,(?<nc>[0-9]+))? @@")
      | "@@ -\(.os),\(.oc // "1") +\(.ns),\(.nc // "1") @@"'
}
plan_headers() {
  jq -r --arg p "$2" '.plan.chunks[] | select(.path == $p) | .slices[] | "@@ -\(.old[0]),\(.old[1]) +\(.new[0]),\(.new[1]) @@"' <<< "$1"
}
for f in ins_start ins_mid ins_end del_start del_mid del_end repl_more repl_less multi apart gone nonl brand_new; do
  eq "git: planned slices reproduce git's own hunk headers for $f.txt (counts and count-0 starts)" "$(real_headers "$f.txt")" "$(plan_headers "$GR" "$f.txt")"
done
eq "git: the multi-hunk file really has four hunks" 4 "$(real_headers multi.txt | wc -l | tr -d ' ')"
eq "git: the delete-then-insert file really has two hunks" 2 "$(real_headers apart.txt | wc -l | tr -d ' ')"
check "git: the whole real plan credits every real entry exactly once" "credited '$GR' '$CHG'"

TINY=$(policy_with '.second_check.chunk_lines = 2')
GT=$(FIRST_MODEL=claude-sonnet-5-5 SECOND_CHECK_WORKFLOW=1 second_plan "$LG" "$CLS" "$TINY" "$CHG")
check "git: two-line chunks credit every real entry exactly once" "credited '$GT' '$CHG'"
eq "git: no two-line chunk holds more than two changed lines" true "$(jr "$GT" '[.plan.chunks[].lines] | all(. <= 2)')"
within_one_hunk() {
  local f="$1" real
  real=$(cd "$G" && git diff --unified=0 --text --no-renames main...feature -- "$f" |
    jq -R -s -c '[split("\n")[] | select(startswith("@@ "))
      | capture("^@@ -(?<os>[0-9]+)(,(?<oc>[0-9]+))? \\+(?<ns>[0-9]+)(,(?<nc>[0-9]+))? @@")
      | {os: (.os | tonumber), oc: ((.oc // "1") | tonumber), ns: (.ns | tonumber), nc: ((.nc // "1") | tonumber)}]')
  jq -e --arg p "$f" --argjson real "$real" '
    [.plan.chunks[] | select(.path == $p) | .slices[]]
    | all(. as $s | any($real[];
        . as $h
        | ($s.old[1] == 0 or ($s.old[0] >= $h.os and $s.old[0] + $s.old[1] <= $h.os + $h.oc))
        and ($s.new[1] == 0 or ($s.new[0] >= $h.ns and $s.new[0] + $s.new[1] <= $h.ns + $h.nc))))' <<< "$GT" > /dev/null
}
for f in ins_start ins_mid ins_end del_start del_mid del_end repl_more repl_less multi apart gone nonl brand_new; do
  check "git: every two-line slice of $f.txt sits inside one real hunk" "within_one_hunk '$f.txt'"
done
chunk_bytes_ok() {
  local f="$1" lim="$2"
  jq -e -r --arg p "$f" --argjson lim "$lim" -n --slurpfile plan <(printf '%s' "$GT") --slurpfile ch <(printf '%s' "$CHG") '
    $plan[0].plan.chunks[] | select(.path == $p) | . as $c
    | ($ch[0][$p] // []) as $e
    | ([$c.slices[] | . as $s | 20
         + ([$e[] | select((.[0] == "-" and .[1] >= $s.old[0] and .[1] < $s.old[0] + $s.old[1]) or (.[0] == "+" and .[1] >= $s.new[0] and .[1] < $s.new[0] + $s.new[1])) | (.[2] | utf8bytelength) + 2] | add // 0)] | add // 0)
      + (2 * ($p | utf8bytelength) + 14 + 80) <= $lim' > /dev/null
}
check "git: a chunk's real wrapper output is well under chunk_bytes" "chunk_bytes_ok multi.txt 20000"

fix '[{"path":"src/auth/a.ts","tier":"T2","lines":3}]' t2
CHANGES=$(jq -n -c '{"src/auth/a.ts": [range(0; 20000) | ["+", (. + 1), "line"]]}')
FILES=$(jq -c '.[0].added = 20000 | .[0].lines_changed = 20000' <<< "$FILES")
LEDGER=$(jq -c '.files[0].lines_changed = 20000' <<< "$LEDGER")
START=$(date +%s)
R=$(plan)
END=$(date +%s)
eq "perf: 20000 changed lines plan into 67 chunks" 67 "$(jr "$R" '.plan.chunks | length')"
check "perf: planning 20000 lines takes under 20 seconds" "[ $((END - START)) -lt 20 ]"

exit $fail

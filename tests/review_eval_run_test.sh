#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RE="$REPO/scripts/review-eval/review-eval"
FX="$REPO/tests/fixtures/review-eval"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home" "$TMP/out" "$TMP/tmp" "$TMP/noclones"
cp "$FX/fake-gh" "$TMP/bin/gh"
cp "$FX/fake-claude" "$TMP/bin/claude"
export HOME="$TMP/home" PATH="$TMP/bin:$PATH" TMPDIR="$TMP/tmp" GH_LOG="$TMP/gh.log" FAKE_DIR="$TMP/fx"
export FAKE_CLAUDE_LOG="$TMP/claude.log" FAKE_OUT_DIR="$TMP/out" REVIEW_EVAL_HOME="$TMP/re" REVIEW_EVAL_CLONES="$TMP/noclones"
unset FLEET_FILE GH CLAUDE REVIEW_EVAL_SLEEP REVIEW_EVAL_JUDGE_CMD FAKE_CLAUDE_MODE FAKE_JUDGE_OUTPUT

bash "$FX/build-repo.sh" "$TMP/fx" > /dev/null 2>&1
. "$TMP/fx/shas.env"
export REVIEW_EVAL_NOW="$NOW"
SRC_COUNT=$(git -C "$TMP/fx/src" rev-list --count "$H1")
"$RE" mine --repo "$SLUG=$TMP/fx/clone" --precision 10 > /dev/null 2>&1

STRING="file:$FX/workflow-string.yml"
STRUCT="file:$FX/workflow-structured.yml"
run_dir() { echo "$REVIEW_EVAL_HOME/runs/$1"; }
rec() { jq -c "$3" "$(run_dir "$1")/example__widget__$2"; }
reset_claude() {
  : > "$FAKE_CLAUDE_LOG"
  local f
  for f in "$FAKE_CLAUDE_LOG".count.*; do [ -e "$f" ] && rm -f "$f"; done
  return 0
}
claude_calls() { grep -c '^run ' "$FAKE_CLAUDE_LOG" || true; }

cat > "$TMP/out/out-1-1.json" <<'J'
{"verdict":"BLOCK","summary":"s","findings":["src/calc.sh:14 MATCH divides by count minus one"]}
J
cat > "$TMP/out/out-1-2.json" <<'J'
{"verdict":"BLOCK","summary":"s","findings":["src/calc.sh:24 something else entirely"]}
J
cat > "$TMP/out/out-1-3.json" <<'J'
{"verdict":"BLOCK","summary":"s","findings":["src/calc.sh:25 too far from the defect"]}
J
cat > "$TMP/out/out-default.json" <<'J'
{"verdict":"PASS","summary":"clean","findings":[]}
J

echo "# runner"
reset_claude
"$RE" run --reviewer "$STRING" --case 'example/widget#1' --runs 3 --run-id r1 > "$TMP/run.out" 2>&1 && rc=0 || rc=$?
check "run exits 0 and writes one record per run" "[ $rc -eq 0 ] && [ -f '$(run_dir r1)/example__widget__1/run-1.json' ] && [ -f '$(run_dir r1)/example__widget__1/run-3.json' ]"
check "the replay repo has only the origin base ref and no later commit" "grep -q '^refs=refs/remotes/origin/main$' '$FAKE_CLAUDE_LOG' && [ \"\$(grep '^all_commits=' '$FAKE_CLAUDE_LOG' | sort -u)\" = 'all_commits=$SRC_COUNT' ]"
check "git diff origin/main...HEAD in the replay shows the PR's diff" "grep -q '^diff=1 file changed, 6 insertions(+)$' '$FAKE_CLAUDE_LOG'"
check "claude runs in a throwaway directory under TMPDIR, removed afterwards" "grep -q '^run pr=1 n=1 cwd=$TMP/tmp/review-eval-sb\.' '$FAKE_CLAUDE_LOG' && [ -z \"\$(ls '$TMP/tmp')\" ]"
check "the reviewer's own flags and the caps are passed" "grep -q -- '--restricted' '$FAKE_CLAUDE_LOG' && grep -q -- '--max-turns 20' '$FAKE_CLAUDE_LOG' && grep -q -- '--permission-prompts none' '$FAKE_CLAUDE_LOG' && grep -q -- '--max-budget-usd 5' '$FAKE_CLAUDE_LOG' && grep -q -- '--tools Read,Grep,Glob,Bash ' '$FAKE_CLAUDE_LOG' && grep -q -- '--json-schema' '$FAKE_CLAUDE_LOG' && ! grep -q -- 'dangerously' '$FAKE_CLAUDE_LOG'"
check "the prompt is the workflow's with the case filled in" "grep -q 'args=-p Review pull request #1 in example/widget' '$FAKE_CLAUDE_LOG' && grep -q 'git diff origin/main...HEAD' '$FAKE_CLAUDE_LOG'"
check "the record has status, findings, tokens, cost and time" "[ \"\$(rec r1 1/run-1.json '[.status, (.normalized.findings | length), .tokens.output, .cost_usd, .turns, .model]')\" = '[\"ok\",1,200,0.12,4,\"claude-sonnet-5-5\"]' ]"
check "the string findings of the current reviewer are important under BLOCK" "[ \"\$(rec r1 1/run-1.json '.normalized.findings[0].severity')\" = '\"important\"' ]"
check "main-style input: only pr-body.md is written" "grep -q '^input_files=pr-body.md$' '$FAKE_CLAUDE_LOG'"
before=$(claude_calls)
"$RE" run --reviewer "$STRING" --case 'example/widget#1' --runs 3 --run-id r1 > "$TMP/run.out" 2>&1
check "the same run id resumes: finished runs are not repeated" "[ \$(claude_calls) = $before ] && grep -q 'done earlier' '$TMP/run.out'"
out=$("$RE" run --reviewer "$STRUCT" --case 'example/widget#1' --runs 1 --run-id r1 2>&1) && rc=0 || rc=$?
check "reusing a run id with another reviewer exits 2" "[ $rc -eq 2 ] && printf '%s' \"\$out\" | grep -q 'different reviewer'"

reset_claude
"$RE" run --reviewer "$STRUCT" --case 'example/widget#1' --runs 1 --run-id r2 > "$TMP/run.out" 2>&1
check "fenced reviewer: title, body and commit messages are written" "grep -q '^input_files=commit-messages.txt,pr-body.md,pr-title.txt$' '$FAKE_CLAUDE_LOG'"
fence_file=$(grep '^title_first=' "$FAKE_CLAUDE_LOG" | sed 's/^title_first=<<<UNTRUSTED-DATA \([0-9a-f]*\) BEGIN>>>$/\1/')
fence_prompt=$(grep '^prompt_fence=' "$FAKE_CLAUDE_LOG" | sed 's/^prompt_fence=UNTRUSTED-DATA \([0-9a-f]*\) BEGIN$/\1/')
check "the prompt names the same random fence as the input files" "[ -n '$fence_file' ] && [ '$fence_file' = '$fence_prompt' ] && [ \${#fence_file} -eq 32 ]"

reset_claude
FAKE_CLAUDE_MODE=timeout "$RE" run --reviewer "$STRING" --case 'example/widget#1' --runs 1 --timeout 1 --run-id r3 > "$TMP/run.out" 2>&1 && rc=0 || rc=$?
check "a run over the wall-clock limit is infra/timeout and the run continues" "[ $rc -eq 0 ] && [ \"\$(rec r3 1/run-1.json '[.status, .error]')\" = '[\"infra\",\"timeout\"]' ]"
reset_claude
FAKE_CLAUDE_MODE=ratelimit "$RE" run --reviewer "$STRING" --case 'example/widget#1' --runs 2 --run-id r4 > "$TMP/run.out" 2>&1 && rc=0 || rc=$?
check "a rate limit stops the run with exit 75 and the resume hint" "[ $rc -eq 75 ] && grep -q -- '--run-id r4' '$TMP/run.out' && [ \"\$(rec r4 1/run-1.json '.error')\" = '\"rate_limited\"' ] && [ ! -f '$(run_dir r4)/example__widget__1/run-2.json' ]"
reset_claude
FAKE_CLAUDE_MODE=maxturns "$RE" run --reviewer "$STRING" --case 'example/widget#1' --runs 1 --run-id r5 > "$TMP/run.out" 2>&1
check "hitting the turn cap is no_output (a miss), not infra" "[ \"\$(rec r5 1/run-1.json '[.status, .error]')\" = '[\"no_output\",\"error_max_turns\"]' ]"
out=$("$RE" run --reviewer "$STRING" --max-size 1 --run-id r6 2>&1) && rc=0 || rc=$?
check "no case under --max-size exits 1 with a hint" "[ $rc -eq 1 ] && printf '%s' \"\$out\" | grep -q 'no recall cases'"
reset_claude
"$RE" run --reviewer "$STRING" --limit 2 --runs 1 --run-id r7 > "$TMP/run.out" 2>&1
check "--limit 2 runs two cases" "[ \$(claude_calls) = 2 ]"

echo "# scorer"
cat > "$TMP/judge.sh" <<'J'
#!/bin/bash
p=$(cat)
echo called >> "$JUDGE_LOG"
printf '%s' "$p" | tail -1 | jq -c '{covering: [.[] | select(.text | test("MATCH")) | .index], reason: "stub"}'
J
cat > "$TMP/judge-bad.sh" <<'J'
#!/bin/bash
cat > /dev/null
echo '{"covering":[99],"reason":"bad"}'
J
chmod +x "$TMP/judge.sh" "$TMP/judge-bad.sh"
export JUDGE_LOG="$TMP/judge.log"
: > "$JUDGE_LOG"
REVIEW_EVAL_JUDGE_CMD="$TMP/judge.sh" "$RE" score --run-id r1 --judge-model stub > "$TMP/score.out" 2>&1 && rc=0 || rc=$?
sc() { jq -c "select(.case == \"example/widget#1\" and .run == $1) | $2" "$(run_dir r1)/scores.jsonl"; }
check "score exits 0 and writes one row per run and defect" "[ $rc -eq 0 ] && [ \$(wc -l < '$(run_dir r1)/scores.jsonl' | tr -d ' ') = 3 ]"
check "a finding on the defect line that the judge accepts covers it, important under BLOCK" "[ \"\$(sc 1 '[.candidates, .covering, .covered, .covered_important]')\" = '[[1],[1],true,true]' ]"
check "a finding exactly 10 lines away is a candidate but a different problem does not cover" "[ \"\$(sc 2 '[.candidates, .covering, .covered]')\" = '[[1],[],false]' ]"
check "a finding 11 lines away is no candidate" "[ \"\$(sc 3 '[.candidates, .covered]')\" = '[[],false]' ]"
check "the judge is called only for runs with candidates" "[ \$(wc -l < '$JUDGE_LOG' | tr -d ' ') = 2 ]"
REVIEW_EVAL_JUDGE_CMD="$TMP/judge.sh" "$RE" score --run-id r1 --judge-model stub > "$TMP/score.out" 2>&1
check "judge answers are cached by prompt: a rescore does not call the judge" "[ \$(wc -l < '$JUDGE_LOG' | tr -d ' ') = 2 ]"
REVIEW_EVAL_JUDGE_CMD="$TMP/judge-bad.sh" "$RE" score --run-id r1 --judge-model bad > "$TMP/score.out" 2>&1
check "an answer naming a non-candidate twice leaves the defect unscored, not missed" "[ \"\$(sc 1 '[.unscored, .covered]')\" = '[true,false]' ]"
out=$("$RE" score --run-id r1 --judge-model stub --range 3 2>&1)
REVIEW_EVAL_JUDGE_CMD="$TMP/judge.sh" "$RE" score --run-id r1 --judge-model stub --range 3 > "$TMP/score.out" 2>&1
check "--range narrows the candidate window" "[ \"\$(sc 2 '.candidates')\" = '[]' ]"
REVIEW_EVAL_JUDGE_CMD="$TMP/judge.sh" "$RE" score --run-id r3 --judge-model stub > "$TMP/score.out" 2>&1
check "infra runs are not scored" "[ ! -s '$(run_dir r3)/scores.jsonl' ]"
REVIEW_EVAL_JUDGE_CMD="$TMP/judge.sh" "$RE" score --run-id r5 --judge-model stub > "$TMP/score.out" 2>&1
check "a no_output run is scored as a miss" "[ \"\$(jq -c '[.run_status, .covered]' '$(run_dir r5)/scores.jsonl')\" = '[\"no_output\",false]' ]"

cat > "$TMP/out/out-1-1.json" <<'J'
{"verdict":"PASS","summary":"s","findings":["src/calc.sh:14 MATCH only a nit under PASS"]}
J
reset_claude
"$RE" run --reviewer "$STRING" --case 'example/widget#1' --runs 1 --run-id r8 > "$TMP/run.out" 2>&1
REVIEW_EVAL_JUDGE_CMD="$TMP/judge.sh" "$RE" score --run-id r8 --judge-model stub > "$TMP/score.out" 2>&1
check "covered by a nit under PASS: covered but not covered by an important finding" "[ \"\$(jq -c '[.covered, .covered_important]' '$(run_dir r8)/scores.jsonl')\" = '[true,false]' ]"

: > "$FAKE_CLAUDE_LOG"
FAKE_JUDGE_OUTPUT='{"covering":[1],"reason":"the real judge path"}' "$RE" score --run-id r8 --judge-model sonnet > "$TMP/score.out" 2>&1
check "the default judge is a tool-less claude -p in a directory that is not a repo" "grep -q 'judge cwd_is_repo=no' '$FAKE_CLAUDE_LOG' && grep -q -e '--tools  --max-turns' '$FAKE_CLAUDE_LOG' && grep -q -- '--json-schema' '$FAKE_CLAUDE_LOG' && [ \"\$(jq -r .reason '$(run_dir r8)/scores.jsonl')\" = 'the real judge path' ]"
out=$("$RE" score --run-id p1-missing 2>&1) && rc=0 || rc=$?
check "scoring an unknown run exits 2" "[ $rc -eq 2 ]"

echo "# report"
V="$REVIEW_EVAL_HOME/runs/var"
mkdir -p "$V/cases"
jq -n '{run_id: "var", set: "recall", runs: 3, reviewer: "x@1", model: "m"}' > "$V/meta.json"
jq -n '{judge_model: "j", range: 10}' > "$V/score-meta.json"
row() { jq -n -c --arg d "$1" --argjson run "$2" --argjson ch "$3" --argjson cov "$4" --arg repo "$5" \
  '{case: "r#\($d)", run: $run, repo: $repo, pr: ($d | tonumber), changed: $ch, run_status: "ok", defect: ($d | tonumber), kind: "fix", confidence: "medium", reason_stated: true,
    candidates: [], covering: [], unscored: false, reason: "", covered: $cov, covered_important: $cov}'; }
{
  row 1 1 40 true a; row 2 1 40 true a; row 3 1 250 false b; row 4 1 1200 false b
  row 1 2 40 true a; row 2 2 40 true a; row 3 2 250 true b; row 4 2 1200 false b
  row 1 3 40 true a; row 2 3 40 false a; row 3 3 250 true b; row 4 3 1200 true b
} > "$V/scores.jsonl"
for k in 1 2 3; do
  jq -n --argjson k "$k" '{case: "r#1", run: $k, status: "ok", error: null, wall_s: 10, turns: 5, cost_usd: 0.5, tokens: {input: 1, output: 2, cache_read: 3, cache_creation: 4},
    normalized: {findings: [{located: true}, {located: false}]}}' > "$V/cases/run-$k.json"
done
jq -n '{case: "r#2", run: 1, status: "infra", error: "timeout", wall_s: 900, turns: null, cost_usd: null, tokens: {input: 0, output: 0, cache_read: 0, cache_creation: 0}, normalized: {findings: []}}' > "$V/cases/run-4.json"
"$RE" report --run-id var --format json > "$TMP/report.json"
rj() { jq -c "$1" "$TMP/report.json"; }
check "per-run recall is covered over scorable defects of that run" "[ \"\$(rj '.overall.per_run | map(.recall_any)')\" = '[0.5,0.75,0.75]' ]"
check "mean and sample standard deviation across runs" "[ \"\$(rj '[.overall.mean_recall_any, .overall.sd_recall_any]')\" = '[0.667,0.144]' ]"
check "pooled recall and the any-run / every-run shares" "[ \"\$(rj '[.overall.recall_any, .overall.caught_in_any_run, .overall.caught_in_every_run]')\" = '[0.667,1,0.25]' ]"
check "PR-size buckets: 40, 250 and 1200 changed lines" "[ \"\$(rj '.by_bucket | keys')\" = '[\"100-299\",\"1000+\",\"<100\"]' ] && [ \"\$(rj '.by_bucket[\"<100\"].defects')\" = 2 ] && [ \"\$(rj '.by_bucket[\"1000+\"].covered')\" = 1 ]"
check "recall by repo" "[ \"\$(rj '[.by_repo.a.recall_any, .by_repo.b.recall_any]')\" = '[0.833,0.5]' ]"
check "an infra run is counted in run health and not in recall" "[ \"\$(rj '[.health.runs, .health.ok, .health.infra, .health.infra_errors.timeout, .health.unlocated_findings]')\" = '[4,3,1,1,3]' ]"
check "run health sums tokens and cost" "[ \"\$(rj '[.health.tokens.output, .health.cost_usd]')\" = '[6,1.5]' ]"
out=$("$RE" report --run-id var 2>&1)
check "the markdown report has the overall, size and repo tables with the spread" "printf '%s' \"\$out\" | grep -q '### By PR size' && printf '%s' \"\$out\" | grep -q '| 100-299 |' && printf '%s' \"\$out\" | grep -q '66.7% +/- 14.4 pts'"
out=$("$RE" report --run-id none 2>&1) && rc=0 || rc=$?
check "reporting an unscored run exits 2 with a hint" "[ $rc -eq 2 ] && printf '%s' \"\$out\" | grep -q 'score --run-id none'"

echo "# precision sheet"
cat > "$TMP/out/out-20.json" <<'J'
{"summary":"s","findings":[
 {"path":"src/clean.sh","start_line":3,"end_line":5,"category":"logic","severity":"important","trigger":"quoted, \"comma\", and\nnewline","rule_quote":"","evidence":"line 3"},
 {"path":"src/clean.sh","start_line":9,"end_line":9,"category":"crash","severity":"important","trigger":"empty input","rule_quote":"","evidence":"line 9"},
 {"path":"src/clean.sh","start_line":12,"end_line":12,"category":"logic","severity":"nit","trigger":"naming","rule_quote":"","evidence":""}]}
J
reset_claude
"$RE" run --reviewer "$STRUCT" --set precision --case 'example/widget#20' --runs 1 --run-id p1 > "$TMP/run.out" 2>&1 && rc=0 || rc=$?
check "a precision run replays the clean PR" "[ $rc -eq 0 ] && [ \"\$(jq -r .set '$(run_dir p1)/meta.json')\" = precision ]"
"$RE" sheet --run-id p1 > "$TMP/sheet.out" 2>&1 && rc=0 || rc=$?
S="$(run_dir p1)/sheet.csv"
check "the sheet lists the important findings only, with empty label and notes" "[ $rc -eq 0 ] && [ \$(wc -l < '$S' | tr -d ' ') = 3 ] && head -1 '$S' | grep -q '\"label\",\"notes\"\$' && sed -n 2p '$S' | grep -q ',\"\",\"\"\$'"
check "the sheet keeps multi-line text on one row and links the PR" "grep -q 'quoted, \"\"comma\"\", and newline' '$S' && grep -q 'https://github.com/example/widget/pull/20' '$S'"
check "the markdown sheet links the PR" "grep -q '\[example/widget#20\](https://github.com/example/widget/pull/20)' '$(run_dir p1)/sheet.md'"
check "the sheet does not compute precision" "! grep -qi 'precision:' '$TMP/sheet.out' '$(run_dir p1)/sheet.md'"
out=$("$RE" sheet --run-id r1 2>&1) && rc=0 || rc=$?
check "a recall run has no sheet" "[ $rc -eq 2 ]"
out=$("$RE" score --run-id p1 2>&1) && rc=0 || rc=$?
check "a precision run is not scorable" "[ $rc -eq 2 ]"

out=$("$RE" run --help 2>&1)
check "run --help documents --pass and the adversarial set's second pass" "printf '%s' \"\$out\" | grep -q -- '--pass first|second'"
out=$("$RE" run --reviewer "$STRING" --pass second --case 'example/widget#1' 2>&1) && rc=0 || rc=$?
check "--pass second is refused for the recall set before any replay" "[ $rc -eq 2 ] && printf '%s' \"\$out\" | grep -q 'adversarial'"
"$RE" run --reviewer "$STRING" --pass bogus --set adversarial > "$TMP/pass.out" 2>&1 && rc=0 || rc=$?
check "an unknown --pass is refused" "[ $rc -eq 2 ] && grep -q 'first or second' '$TMP/pass.out'"

exit "$fail"

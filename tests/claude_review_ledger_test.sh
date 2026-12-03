#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/scripts/claude-review-lib"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# shellcheck source=/dev/null
. "$LIB/policy.sh"
# shellcheck source=/dev/null
. "$LIB/ledger.sh"
# shellcheck source=/dev/null
. "$REPO/tests/claude_review_fixture.sh"

WS=/runner/work/r/r
analyze() { exec_log_analyze "$1" "$WS"; }
field() { jq -c "$2" <<< "$1"; }

DIFF2="$(cr_header src/b.ts)
$(cr_header src/c.ts)"

cr_exec "$TMP/e1.json" "$WS" '["src/a.ts"]' "$DIFF2"
A=$(analyze "$TMP/e1.json")
check "exec log: state ok" "[ \"\$(field \"\$A\" .state)\" = '\"ok\"' ]"
check "exec log: Read paths are made relative to the workspace" "[ \"\$(field \"\$A\" .read)\" = '[\"src/a.ts\"]' ]"
check "exec log: files in git diff output are diff_seen" "[ \"\$(field \"\$A\" .diffs)\" = '[\"src/b.ts\",\"src/c.ts\"]' ]"

cr_exec "$TMP/e2.json" "$WS" '[]' "3 files changed, 10 insertions(+)"
check "exec log: git diff --stat shows no file headers" "[ \"\$(field \"\$(analyze \$TMP/e2.json)\" .diffs)\" = '[]' ]"

cr_exec "$TMP/e3.json" "$WS" '[]' "$DIFF2
... [412 lines truncated] ..."
check "exec log: a truncated diff loses its last file" "[ \"\$(field \"\$(analyze \$TMP/e3.json)\" .diffs)\" = '[\"src/b.ts\"]' ]"

cr_exec "$TMP/e3b.json" "$WS" '[]' "$(cr_header src/a.ts)
$(cr_header src/b.ts)
... [412 lines truncated] ...
$(cr_header src/c.ts)
$(cr_header src/d.ts)"
check "exec log: a result cut in the middle loses the file before the cut and the last one" "[ \"\$(field \"\$(analyze \$TMP/e3b.json)\" .diffs)\" = '[\"src/a.ts\",\"src/c.ts\"]' ]"

cr_exec "$TMP/e3c.json" "$WS" '[]' "<persisted-output>
Output too large (30.2KB). Full output saved to: /runner/.claude/projects/p/tool-results/b3cmu2u8w.txt

Preview (first 2KB):
$(cr_header src/a.ts)
$(cr_header src/b.ts)"
check "exec log: a preview of output saved to a file loses its last file" "[ \"\$(field \"\$(analyze \$TMP/e3c.json)\" .diffs)\" = '[\"src/a.ts\"]' ]"

jq -n --arg ws "$WS" '[{type:"system",subtype:"init",cwd:$ws},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x1",name:"Read",input:{file_path:($ws+"/src/gone.ts")}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x1",is_error:true,content:"File does not exist"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x2",name:"Read",input:{file_path:"/etc/passwd"}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x2",content:"root"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x3",name:"Grep",input:{pattern:"foo",path:($ws+"/src/g.ts")}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x3",content:"src/g.ts:1:foo"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x4",name:"Bash",input:{command:"echo hi"}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x4",content:"diff --git a/src/fake.ts b/src/fake.ts"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x5",name:"Read",input:{file_path:"./src/never_answered.ts"}}]}},
  {type:"result",subtype:"success",is_error:false}]' > "$TMP/e4.json"
E4=$(analyze "$TMP/e4.json")
check "exec log: a Read that errored is not a read" "[ \"\$(field \"\$E4\" '.read | index(\"src/gone.ts\")')\" = null ]"
check "exec log: a Read outside the workspace stays outside" "[ \"\$(field \"\$E4\" '.read | index(\"/etc/passwd\") != null')\" = true ]"
check "exec log: a tool call with no result is not a read" "[ \"\$(field \"\$E4\" '.read | index(\"src/never_answered.ts\")')\" = null ]"
check "exec log: Grep is recorded but is not a read" "[ \"\$(field \"\$E4\" .greps)\" = '[\"src/g.ts\"]' ] && [ \"\$(field \"\$E4\" '.read | length')\" = 1 ]"
check "exec log: diff headers from a non-git command do not count" "[ \"\$(field \"\$E4\" .diffs)\" = '[]' ]"

cr_exec "$TMP/e5.json" "$WS" '[]' "$DIFF2" error_max_turns
for pair in "show:git show HEAD" "log:git log -p origin/main..HEAD"; do
  jq -n --arg ws "$WS" --arg cmd "${pair#*:}" --arg d "$(cr_header src/shown.ts)" '[{type:"system",subtype:"init",cwd:$ws},
    {type:"assistant",message:{content:[{type:"tool_use",id:"s1",name:"Bash",input:{command:$cmd}}]}},
    {type:"user",message:{content:[{type:"tool_result",tool_use_id:"s1",content:$d}]}},
    {type:"result",subtype:"success",is_error:false}]' > "$TMP/cmd_${pair%%:*}.json"
done
check "exec log: git log output counts as diff_seen" "[ \"\$(field \"\$(analyze \$TMP/cmd_log.json)\" .diffs)\" = '[\"src/shown.ts\"]' ]"
check "exec log: git show output does not count, only git diff and git log" "[ \"\$(field \"\$(analyze \$TMP/cmd_show.json)\" .state)\" = '\"ok\"' ] && [ \"\$(field \"\$(analyze \$TMP/cmd_show.json)\" .diffs)\" = '[]' ]"
check "exec log: a run that hit max turns is unfinished" "[ \"\$(field \"\$(analyze \$TMP/e5.json)\" .state)\" = '\"unfinished\"' ]"
jq 'map(select(.type != "result"))' "$TMP/e1.json" > "$TMP/e6.json"
check "exec log: no result message is unfinished" "[ \"\$(field \"\$(analyze \$TMP/e6.json)\" .state)\" = '\"unfinished\"' ]"
check "exec log: missing file" "[ \"\$(field \"\$(analyze \$TMP/nope.json)\" .state)\" = '\"missing\"' ]"
: > "$TMP/e7.json"
check "exec log: empty file is missing" "[ \"\$(field \"\$(analyze \$TMP/e7.json)\" .state)\" = '\"missing\"' ]"
echo 'not json' > "$TMP/e8.json"
check "exec log: not JSON is unparseable" "[ \"\$(field \"\$(analyze \$TMP/e8.json)\" .state)\" = '\"unparseable\"' ]"
echo '{"type":"result"}' > "$TMP/e9.json"
check "exec log: an object instead of an array is unparseable" "[ \"\$(field \"\$(analyze \$TMP/e9.json)\" .state)\" = '\"unparseable\"' ]"
jq -n '[{type:"user",message:{content:"plain text"}},{type:"result",subtype:"success",is_error:false}]' > "$TMP/e10.json"
check "exec log: string user content does not break parsing" "[ \"\$(field \"\$(analyze \$TMP/e10.json)\" .state)\" = '\"ok\"' ]"

repo="$TMP/repo"
cr_repo "$repo"
(
  cd "$repo" || exit 1
  git checkout -q -B pr-branch main
  printf 'line 1\nCHANGED 2\nCHANGED 3\nline 4\nline 5\nline 6\nline 7\nline 8\nline 9\nline 10\n' > src/app.ts
  seq 1 3 | sed 's/^/new /' > src/added.ts
  git rm -q src/util.ts
  head -c 64 /dev/zero > assets.bin
  printf 'one\ntwo\nthree\nfour\n' > docs/guide.md
  sed -i.bak '1d' src/auth/login.ts && rm -f src/auth/login.ts.bak
  git add -A
  git commit -qm pr-branch
  git checkout -q main
)
HEAD_SHA=$(cd "$repo" && git rev-parse pr-branch)
CHG=$(cd "$repo" && changed_files_json main "$HEAD_SHA")
check "changed files: paths" "[ \"\$(field \"\$CHG\" 'map(.path) | sort')\" = '[\"assets.bin\",\"docs/guide.md\",\"src/added.ts\",\"src/app.ts\",\"src/auth/login.ts\",\"src/util.ts\"]' ]"
check "changed files: added and deleted counts" "[ \"\$(field \"\$CHG\" '.[] | select(.path == \"src/app.ts\") | [.added, .deleted]')\" = '[2,2]' ]"
check "changed files: a binary file is flagged with zero lines" "[ \"\$(field \"\$CHG\" '.[] | select(.path == \"assets.bin\") | [.binary, .added, .deleted]')\" = '[true,0,0]' ]"
check "changed files: text files are not flagged binary" "[ \"\$(field \"\$CHG\" '[.[] | select(.binary)] | length')\" = 1 ]"

RNG=$(cd "$repo" && diff_ranges_json main "$HEAD_SHA")
check "ranges: modified lines on the new side" "[ \"\$(field \"\$RNG\" '.[\"src/app.ts\"]')\" = '[[2,3]]' ]"
check "ranges: an added file covers all its lines" "[ \"\$(field \"\$RNG\" '.[\"src/added.ts\"]')\" = '[[1,3]]' ]"
check "ranges: a deleted file accepts any line" "[ \"\$(field \"\$RNG\" '.[\"src/util.ts\"][0][0]')\" = 0 ] && [ \"\$(field \"\$RNG\" '.[\"src/util.ts\"][0][1] > 1000000')\" = true ]"
check "ranges: a pure deletion hunk covers the line it sits after and the next" "[ \"\$(field \"\$RNG\" '.[\"src/auth/login.ts\"]')\" = '[[0,1]]' ]"
check "ranges: a binary file has no ranges" "[ \"\$(field \"\$RNG\" '.[\"assets.bin\"]')\" = null ]"
(cd "$repo" && git config diff.noprefix true && git config diff.mnemonicPrefix true)
RNG_CFG=$(cd "$repo" && diff_ranges_json main "$HEAD_SHA")
(cd "$repo" && git config --unset diff.noprefix && git config --unset diff.mnemonicPrefix)
check "ranges: a user git config for diff prefixes does not change them" "[ \"\$RNG_CFG\" = \"\$RNG\" ]"

DEF=$(policy_defaults)
FILES=$(classify_files "$CHG" "$DEF")
EXEC='{"state":"ok","read":["src/app.ts"],"diffs":["src/app.ts","src/added.ts","docs/guide.md","src/auth/login.ts"],"greps":["src/util.ts"]}'
build() {
  ledger_build "$FILES" "$1" "${3:-[]}" "${2:-[]}" "$DEF" "no summary" o/r 7 "$HEAD_SHA" main
}
L=$(build "$EXEC")
st() { field "$L" ".files[] | select(.path == \"$1\") | .status"; }
check "ledger: read wins over diff_seen" "[ \"\$(st src/app.ts)\" = '\"read\"' ]"
check "ledger: diff header means diff_seen" "[ \"\$(st src/added.ts)\" = '\"diff_seen\"' ]"
check "ledger: a binary file is skipped with a reason" "[ \"\$(st assets.bin)\" = '\"skipped\"' ] && [ \"\$(field \"\$L\" '.files[] | select(.path == \"assets.bin\") | .skip_reason')\" = '\"binary\"' ]"
check "ledger: Grep alone is not coverage" "[ \"\$(st src/util.ts)\" = '\"unseen\"' ]"
check "ledger: the grepped tool is recorded" "[ \"\$(field \"\$L\" '.files[] | select(.path == \"src/util.ts\") | .tools')\" = '[\"Grep\"]' ]"
check "ledger: summary counts" "[ \"\$(field \"\$L\" '.summary | [.files_total, .read, .diff_seen, .skipped, .unseen]')\" = '[6,1,3,1,1]' ]"
check "ledger: incomplete while a file is unseen" "[ \"\$(field \"\$L\" .summary.complete)\" = false ]"
check "ledger: skipped lines are not counted toward the size" "[ \"\$(field \"\$L\" .summary.lines_changed)\" = \"\$(printf '%s' \"\$CHG\" | jq '[.[] | select(.binary | not) | .added + .deleted] | add')\" ]"

EXEC_ALL='{"state":"ok","read":["src/util.ts","src/app.ts"],"diffs":["src/added.ts","docs/guide.md","src/auth/login.ts"],"greps":[]}'
L=$(build "$EXEC_ALL")
check "ledger: complete when every non-skipped file is read or diff_seen" "[ \"\$(field \"\$L\" .summary.complete)\" = true ]"
check "ledger: tier is the highest file tier" "[ \"\$(field \"\$L\" .tier)\" = '\"T2\"' ]"
check "ledger: records head sha, repo and pr" "[ \"\$(field \"\$L\" '[.head_sha, .repo, .pr]')\" = \"[\\\"$HEAD_SHA\\\",\\\"o/r\\\",7]\" ]"
check "ledger: later-phase fields are null" "[ \"\$(field \"\$L\" '[.author_kind]')\" = '[null]' ]"

L=$(build '{"state":"missing","read":[],"diffs":[],"greps":[]}')
check "ledger: a missing execution log is incomplete" "[ \"\$(field \"\$L\" .summary.complete)\" = false ] && [ \"\$(field \"\$L\" .summary.exec_log)\" = '\"missing\"' ]"
L=$(build "$EXEC_ALL" '["policy unreadable: bad"]')
check "ledger: an error makes it incomplete" "[ \"\$(field \"\$L\" .summary.complete)\" = false ] && [ \"\$(field \"\$L\" '.errors | length')\" = 1 ]"

FIND='[{"id":"f1","path":"src/app.ts","start_line":2,"end_line":2,"category":"logic","severity":"nit","trigger":"t","rule_quote":"","evidence":"e","in_diff":true},{"id":"f2","path":"src/app.ts","start_line":99,"end_line":99,"category":"logic","severity":"important","trigger":"t","rule_quote":"","evidence":"e","in_diff":false}]'
L=$(build "$EXEC_ALL" '[]' "$FIND")
check "ledger: findings are carried with null verifier fields" "[ \"\$(field \"\$L\" '.findings | length')\" = 2 ] && [ \"\$(field \"\$L\" '.findings[0] | [.found_by, .verifier_model, .verification, .outcome]')\" = '[null,null,null,null]' ]"
check "ledger: dropped findings are counted" "[ \"\$(field \"\$L\" .summary.dropped_findings)\" = 1 ]"

exit "$fail"

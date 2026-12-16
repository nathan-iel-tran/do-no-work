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

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# shellcheck source=/dev/null
. "$LIB/policy.sh"
# shellcheck source=/dev/null
. "$LIB/ledger.sh"
# shellcheck source=/dev/null
. "$LIB/outcome.sh"
# shellcheck source=/dev/null
. "$REPO/tests/claude_review_fixture.sh"

WS=/runner/work/r/r
analyze() { exec_log_analyze "$1" "$WS"; }
field() { jq -c "$2" <<< "$1"; }

exec_for() {
  local name="$1" diff="$2" cmd="${3:-.claude-review-tools/scripts/claude-review-show.sh diff}" reads="${4:-[]}"
  cr_exec "$TMP/$name.json" "$WS" "$reads" "$diff" success "$cmd"
  analyze "$TMP/$name.json"
}

A_DIFF="$(cr_header src/a.ts)"
B_DIFF="$(cr_header src/b.ts)"

R=$(exec_for plain "$A_DIFF
$B_DIFF" ".claude-review-tools/scripts/claude-review-show.sh diff" '["src/r.ts"]')
eq "exec log: state ok" '"ok"' "$(field "$R" .state)"
eq "exec log: Read paths are made relative to the workspace" '"src/r.ts"' "$(field "$R" '.reads[0].path')"
eq "exec log: a Read with no window covers the first 2000 lines" '[1,2000]' "$(field "$R" '.reads[0] | [.start, .end]')"
eq "exec log: changed lines of a git diff are recorded with their line numbers" '[["+",1,"new"],["-",1,"old"]]' "$(field "$R" '.shown["src/a.ts"]')"
eq "exec log: every file shown is recorded" '["src/a.ts","src/b.ts"]' "$(field "$R" '.shown | keys')"
eq "exec log: headers are recorded" '["src/a.ts","src/b.ts"]' "$(field "$R" .headers)"

R=$(exec_for win "" "" '[{"path":"a.ts","offset":50,"limit":10},{"path":"b.ts","offset":0,"limit":99999},{"path":"c.ts","limit":3}]')
eq "exec log: a Read window is offset to offset+limit-1" '[50,59]' "$(field "$R" '.reads[0] | [.start, .end]')"
eq "exec log: a limit past 2000 lines is capped" '[1,2000]' "$(field "$R" '.reads[1] | [.start, .end]')"
eq "exec log: a limit with no offset starts at line 1" '[1,3]' "$(field "$R" '.reads[2] | [.start, .end]')"

R=$(exec_for stat "3 files changed, 10 insertions(+)")
eq "exec log: git diff --stat shows no changed lines" '{}' "$(field "$R" .shown)"
eq "exec log: git diff --stat shows no headers" '[]' "$(field "$R" .headers)"

R=$(exec_for cut "$A_DIFF
diff --git a/src/b.ts b/src/b.ts
--- a/src/b.ts
+++ b/src/b.ts
@@ -1,3 +1,3 @@
 context
... [412 lines truncated] ...
 context two
-tail old
+tail new")
eq "exec log: lines after a truncation marker belong to no file" '["src/a.ts"]' "$(field "$R" '.shown | keys')"

R=$(exec_for persisted "<persisted-output>
Output too large (30.2KB). Full output saved to: /runner/.claude/projects/p/tool-results/b3cmu2u8w.txt

Preview (first 2KB):
$A_DIFF
diff --git a/src/b.ts b/src/b.ts
--- a/src/b.ts
+++ b/src/b.ts
@@ -1,2 +1,2 @@
-old")
eq "exec log: a preview of saved output credits only the lines it shows" '[["-",1,"old"]]' "$(field "$R" '.shown["src/b.ts"]')"
eq "exec log: the complete file in the preview is recorded in full" '[["+",1,"new"],["-",1,"old"]]' "$(field "$R" '.shown["src/a.ts"]')"

R=$(exec_for extra "$A_DIFF
+not part of the hunk
-neither is this")
eq "exec log: lines after a hunk's counted lines are not changed lines" '[["+",1,"new"],["-",1,"old"]]' "$(field "$R" '.shown["src/a.ts"]')"

R=$(exec_for restart "diff --git a/src/a.ts b/src/a.ts
--- a/src/a.ts
+++ b/src/a.ts
@@ -1,3 +1,3 @@
-only one line shown
$B_DIFF")
eq "exec log: a new header ends an unfinished hunk and starts its file" '[["+",1,"new"],["-",1,"old"]]' "$(field "$R" '.shown["src/b.ts"]')"
eq "exec log: the unfinished hunk's lines stay with their own file" '[["-",1,"only one line shown"]]' "$(field "$R" '.shown["src/a.ts"]')"

R=$(exec_for rename "diff --git a/src/old.ts b/src/new.ts
similarity index 90%
rename from src/old.ts
rename to src/new.ts
--- a/src/old.ts
+++ b/src/new.ts
@@ -1 +1 @@
-x
+y")
eq "exec log: a rename header names no file, so its lines credit nothing" '{}' "$(field "$R" .shown)"

R=$(exec_for spaced "diff --git a/src/x b/y.ts b/src/x b/y.ts
--- a/src/x b/y.ts
+++ b/src/x b/y.ts
@@ -1 +1 @@
-x
+y")
eq "exec log: a path containing ' b/' is read whole from the header" '["src/x b/y.ts"]' "$(field "$R" '.shown | keys')"

W=.claude-review-tools/scripts/claude-review-show.sh
for pair in "pipe:$W diff | head -50" "grep:$W diff | grep '^diff --git'" "chain:$W diff; echo hi" "and:$W diff && echo hi" \
  "subshell:$W diff \$(echo src/a.ts)" "backtick:$W diff \`echo src/a.ts\`" "redirect:$W diff > /tmp/x" "stat:$W stat" "other:$W show" \
  "plaingitdiff:git diff origin/main...HEAD" "plaingitlog:git log -p origin/main..HEAD" "plaingitlogb:git log --format=%B origin/main..HEAD" "show:git show HEAD" \
  "diffnoindex:git diff --no-index /dev/null src/a.ts" "cat:cat patch.diff" "echo:echo hi" "cd:cd /tmp && $W diff" "otherdir:scripts/claude-review-show.sh diff"; do
  R=$(exec_for "cmd_${pair%%:*}" "$A_DIFF" "${pair#*:}")
  eq "exec log: ${pair#*:} is not credited" '{}' "$(field "$R" .shown)"
done
for pair in "diff:$W diff" "path:$W diff src/a.ts" "log:$W log" "quoted:$W diff 'src/a.ts' \"src/b.ts\"" "dotslash:./$W diff"; do
  R=$(exec_for "ok_${pair%%:*}" "$A_DIFF" "${pair#*:}")
  eq "exec log: ${pair#*:} is credited" '["src/a.ts"]' "$(field "$R" '.shown | keys')"
done

jq -n --arg ws "$WS" '[{type:"system",subtype:"init",cwd:$ws},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x1",name:"Read",input:{file_path:($ws+"/src/gone.ts")}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x1",is_error:true,content:"File does not exist"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x2",name:"Read",input:{file_path:"/etc/passwd"}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x2",content:"root"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x3",name:"Grep",input:{pattern:"foo",path:($ws+"/src/g.ts")}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x3",content:"src/g.ts:1:foo"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x4",name:"Bash",input:{command:".claude-review-tools/scripts/claude-review-show.sh diff src/zzz.ts"}}]}},
  {type:"user",message:{content:[{type:"tool_result",tool_use_id:"x4",is_error:true,content:"claude-review-show: not a file this pull request changes: src/zzz.ts"}]}},
  {type:"assistant",message:{content:[{type:"tool_use",id:"x5",name:"Read",input:{file_path:"./src/never_answered.ts"}}]}},
  {type:"result",subtype:"success",is_error:false}]' > "$TMP/e4.json"
E4=$(analyze "$TMP/e4.json")
eq "exec log: a Read that errored is not a read" '["/etc/passwd"]' "$(field "$E4" '[.reads[].path]')"
eq "exec log: a Read outside the workspace stays outside" '"/etc/passwd"' "$(field "$E4" '.reads[0].path')"
eq "exec log: Grep is recorded but is not a read" '["src/g.ts"]' "$(field "$E4" .greps)"
eq "exec log: a wrapper call that errored shows nothing" '{}' "$(field "$E4" .shown)"

cr_exec "$TMP/e5.json" "$WS" '[]' "$A_DIFF" error_max_turns
eq "exec log: a run that hit max turns is unfinished" '"unfinished"' "$(field "$(analyze "$TMP/e5.json")" .state)"
jq 'map(select(.type != "result"))' "$TMP/e5.json" > "$TMP/e6.json"
eq "exec log: no result message is unfinished" '"unfinished"' "$(field "$(analyze "$TMP/e6.json")" .state)"
eq "exec log: missing file" '"missing"' "$(field "$(analyze "$TMP/nope.json")" .state)"
: > "$TMP/e7.json"
eq "exec log: empty file is missing" '"missing"' "$(field "$(analyze "$TMP/e7.json")" .state)"
echo 'not json' > "$TMP/e8.json"
eq "exec log: not JSON is unparseable" '"unparseable"' "$(field "$(analyze "$TMP/e8.json")" .state)"
echo '{"type":"result"}' > "$TMP/e9.json"
eq "exec log: an object instead of an array is unparseable" '"unparseable"' "$(field "$(analyze "$TMP/e9.json")" .state)"
jq -n '[{type:"user",message:{content:"plain text"}},{type:"result",subtype:"success",is_error:false}]' > "$TMP/e10.json"
eq "exec log: string user content does not break parsing" '"ok"' "$(field "$(analyze "$TMP/e10.json")" .state)"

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
  seq 1 5 | sed 's/^/evil /' > legacy/evil.ts
  printf 'legacy/** -diff\n' > legacy/.gitattributes
  ln -s docs shortcut
  git add -A
  git commit -qm pr-branch
  git checkout -q -B quoted main
  mkdir -p auth
  echo "x" > "auth/login	tab.ts"
  git add -A
  git commit -qm quoted
  git checkout -q main
)
HEAD_SHA=$(cd "$repo" && git rev-parse pr-branch)
CHG=$(cd "$repo" && changed_files_json main "$HEAD_SHA")
file_of() { field "$CHG" ".[] | select(.path == \"$1\") | $2"; }
eq "changed files: paths" '["assets.bin","docs/guide.md","legacy/.gitattributes","legacy/evil.ts","shortcut","src/added.ts","src/app.ts","src/auth/login.ts","src/util.ts"]' "$(field "$CHG" 'map(.path) | sort')"
eq "changed files: added and deleted counts come from the diff" '[2,2]' "$(file_of src/app.ts '[.added, .deleted]')"
eq "changed files: a deleted file counts its lines" '[0,10]' "$(file_of src/util.ts '[.added, .deleted]')"
eq "changed files: a file with NUL bytes is binary" 'true' "$(file_of assets.bin .binary)"
eq "changed files: text files are not binary" '1' "$(field "$CHG" '[.[] | select(.binary)] | length')"
eq "changed files: a PR-controlled -diff attribute does not make a file binary" 'false' "$(file_of legacy/evil.ts .binary)"
eq "changed files: a -diff file still has its lines counted" '[5,0]' "$(file_of legacy/evil.ts '[.added, .deleted]')"
eq "changed files: a new symlink carries its mode" '["000000","120000"]' "$(file_of shortcut '[.mode_old, .mode_new]')"
eq "changed files: a regular file carries its mode" '["100644","100644"]' "$(file_of src/app.ts '[.mode_old, .mode_new]')"
FILES0=$(classify_files "$CHG" "$(policy_defaults)")
tier_of_file() { field "$FILES0" ".[] | select(.path == \"$1\") | .tier"; }
eq "classify: a new symlink is T2 whatever its name" '"T2"' "$(tier_of_file shortcut)"
QUOTED=$(cd "$repo" && changed_files_json main quoted)
QFILES=$(classify_files "$QUOTED" "$(policy_defaults)")
eq "changed files: git quotes a path with a control character" '["\"auth/login\\ttab.ts\""]' "$(field "$QUOTED" 'map(.path)')"
eq "classify: a path git quotes is T2 although it sits under auth/" '"T2"' "$(field "$QFILES" '.[0].tier')"
QFILES_NO_AUTH=$(classify_files '[{"path":"\"src/a\\tb.ts\"","added":1,"deleted":0,"binary":false}]' "$(policy_defaults)")
eq "classify: a quoted path matching no glob is T2 all the same" '"T2"' "$(field "$QFILES_NO_AUTH" '.[0].tier')"
eq "classify: a -diff file is not skipped as binary" 'null' "$(field "$FILES0" '.[] | select(.path == "legacy/evil.ts") | .skip_reason')"
eq "classify: a real binary file is skipped as binary" '"binary"' "$(field "$FILES0" '.[] | select(.path == "assets.bin") | .skip_reason')"

CHGS=$(cd "$repo" && diff_changes_json main "$HEAD_SHA")
eq "changes: an added line carries its new line number" '[["+",2,"CHANGED 2"],["+",3,"CHANGED 3"],["-",2,"line 2"],["-",3,"line 3"]]' "$(field "$CHGS" '.["src/app.ts"] | sort_by([.[1], .[0]]) | sort')"
eq "changes: a -diff file's lines are still listed" '5' "$(field "$CHGS" '.["legacy/evil.ts"] | length')"
eq "changes: a deleted file lists every line as deleted" '10' "$(field "$CHGS" '.["src/util.ts"] | map(select(.[0] == "-")) | length')"

RNG=$(cd "$repo" && diff_ranges_json main "$HEAD_SHA")
eq "ranges: modified lines on the new side" '[[2,3]]' "$(field "$RNG" '.["src/app.ts"]')"
eq "ranges: an added file covers all its lines" '[[1,3]]' "$(field "$RNG" '.["src/added.ts"]')"
eq "ranges: a deleted file accepts any line" '[0,true]' "$(field "$RNG" '.["src/util.ts"][0] | [.[0], (.[1] > 1000000)]')"
eq "ranges: a pure deletion hunk covers the line it sits after and the next" '[[0,1]]' "$(field "$RNG" '.["src/auth/login.ts"]')"
eq "ranges: a -diff file has ranges" '[[1,5]]' "$(field "$RNG" '.["legacy/evil.ts"]')"
(cd "$repo" && git config diff.noprefix true && git config diff.mnemonicPrefix true)
RNG_CFG=$(cd "$repo" && diff_ranges_json main "$HEAD_SHA")
CHGS_CFG=$(cd "$repo" && diff_changes_json main "$HEAD_SHA")
(cd "$repo" && git config --unset diff.noprefix && git config --unset diff.mnemonicPrefix)
eq "ranges: a user git config for diff prefixes does not change them" "$RNG" "$RNG_CFG"
eq "changes: a user git config for diff prefixes does not change them" "$CHGS" "$CHGS_CFG"

marker="$TMP/fsmonitor-ran"
printf '#!/bin/bash\ntouch "%s"\nexit 0\n' "$marker" > "$TMP/fsmon.sh"
chmod +x "$TMP/fsmon.sh"
(cd "$repo" && git config core.fsmonitor "$TMP/fsmon.sh" && git config core.hooksPath "$TMP/nohooks")
(cd "$repo" && git status > /dev/null 2>&1)
eq "poisoned repo: a plain git status runs the planted fsmonitor" 'yes' "$([ -e "$marker" ] && echo yes || echo no)"
: > /dev/null
rm -f "$marker"
(cd "$repo" && cr_git status > /dev/null 2>&1)
eq "poisoned repo: the review's git wrapper does not run it" 'no' "$([ -e "$marker" ] && echo yes || echo no)"
(cd "$repo" && changed_files_json main "$HEAD_SHA" > /dev/null && diff_changes_json main "$HEAD_SHA" > /dev/null && diff_ranges_json main "$HEAD_SHA" > /dev/null && policy_load main .github/review-policy.json > /dev/null)
eq "poisoned repo: the review's own git calls do not run it" 'no' "$([ -e "$marker" ] && echo yes || echo no)"
(cd "$repo" && git config --unset core.fsmonitor && git config --unset core.hooksPath)

DEF=$(policy_defaults)
FILES=$(classify_files "$CHG" "$DEF")
build() {
  ledger_build "$FILES" "$1" "${3:-[]}" "${2:-[]}" "$DEF" "no summary" o/r 7 "$HEAD_SHA" main "$CHGS"
}
status_of() { field "$1" ".files[] | select(.path == \"$2\") | .status"; }
full_exec() {
  jq -c -n --argjson ch "$CHGS" --arg state "${1:-ok}" '
    {state: $state, reads: [], greps: [], shown: $ch, headers: ($ch | keys)}'
}
L=$(build "$(full_exec)")
eq "ledger: every changed line shown means diff_seen" '"diff_seen"' "$(status_of "$L" src/app.ts)"
eq "ledger: a binary file is skipped with a reason" '"skipped"' "$(status_of "$L" assets.bin)"
eq "ledger: its skip reason is binary" '"binary"' "$(field "$L" '.files[] | select(.path == "assets.bin") | .skip_reason')"
eq "ledger: complete when every changed line was shown" 'true' "$(field "$L" .summary.complete)"
eq "ledger: tier is the highest file tier" '"T2"' "$(field "$L" .tier)"
eq "ledger: records head sha, repo and pr" "[\"$HEAD_SHA\",\"o/r\",7]" "$(field "$L" '[.head_sha, .repo, .pr]')"
eq "ledger: later-phase fields are null" '[null]' "$(field "$L" '[.author_kind]')"
eq "ledger: skipped lines are not counted toward the size" "$(field "$CHG" '[.[] | select(.binary | not) | .added + .deleted] | add')" "$(field "$L" .summary.lines_changed)"

X=$(jq -c '.shown["src/app.ts"] |= .[:-1]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: one changed line not shown leaves the file unseen" '"unseen"' "$(status_of "$L" src/app.ts)"
eq "ledger: the ledger is then incomplete" 'false' "$(field "$L" .summary.complete)"

X=$(jq -c 'del(.shown["src/app.ts"])' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: headers alone do not cover a file with changed lines" '"unseen"' "$(status_of "$L" src/app.ts)"

X=$(jq -c '.shown["src/app.ts"] |= map(if .[0] == "+" then [.[0], .[1], "forged"] else . end)' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: shown lines that differ from the real diff do not count" '"unseen"' "$(status_of "$L" src/app.ts)"

X=$(jq -c '.shown["src/app.ts"] |= map(if .[0] == "+" then [.[0], (.[1] + 1), .[2]] else . end)' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: shown lines at other line numbers do not count" '"unseen"' "$(status_of "$L" src/app.ts)"

X=$(jq -c 'del(.shown["src/app.ts"]) | .reads = [{"path":"src/app.ts","start":1,"end":2000}]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: a Read cannot show deleted lines" '"unseen"' "$(status_of "$L" src/app.ts)"

X=$(jq -c 'del(.shown["src/added.ts"]) | .reads = [{"path":"src/added.ts","start":1,"end":2000}]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: a Read of a file with only added lines is read coverage" '"read"' "$(status_of "$L" src/added.ts)"
eq "ledger: the Read is a tool of that file" 'true' "$(field "$L" '.files[] | select(.path == "src/added.ts") | .tools | index("Read") != null')"

X=$(jq -c 'del(.shown["src/added.ts"]) | .reads = [{"path":"src/added.ts","start":1,"end":2}]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: a Read window that stops short is not coverage" '"unseen"' "$(status_of "$L" src/added.ts)"

X=$(jq -c 'del(.shown["src/added.ts"]) | .reads = [{"path":"src/added.ts","start":1,"end":2},{"path":"src/added.ts","start":3,"end":9}]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: Read windows add up" '"read"' "$(status_of "$L" src/added.ts)"

X=$(jq -c '.shown["src/app.ts"] |= map(select(.[0] == "-")) | .reads = [{"path":"src/app.ts","start":1,"end":2000}]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: shown deletions plus a Read of the additions cover a file" '"read"' "$(status_of "$L" src/app.ts)"

X=$(jq -c '.reads = [{"path":"src/app.ts","start":1,"end":2000}]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: a file whose diff was shown is diff_seen even when it was also read" '"diff_seen"' "$(status_of "$L" src/app.ts)"

X=$(jq -c 'del(.shown["legacy/evil.ts"]) | .greps = ["legacy/evil.ts"]' <<< "$(full_exec)")
L=$(build "$X")
eq "ledger: Grep alone is not coverage" '"unseen"' "$(status_of "$L" legacy/evil.ts)"
eq "ledger: the grepped tool is recorded" 'true' "$(field "$L" '.files[] | select(.path == "legacy/evil.ts") | .tools | index("Grep") != null')"
eq "ledger: summary counts the skipped and the unseen" '[1,1]' "$(field "$L" '.summary | [.skipped, .unseen]')"

BIG='{"src/a.ts":[["+",2500,"x"]],"src/b.ts":[]}'
BIGFILES=$(jq -c -n '[{path:"src/a.ts",tier:"T1",skip_reason:null,review_config:false,human_floor:false,lines_changed:1},{path:"src/b.ts",tier:"T1",skip_reason:null,review_config:false,human_floor:false,lines_changed:0}]')
LONG_OK=$(printf 'x%.0s' $(seq 1 2000))
LONG_BAD="${LONG_OK}y"
long_build() {
  ledger_build "$BIGFILES" '{"state":"ok","reads":[{"path":"src/a.ts","start":1,"end":2000}],"greps":[],"shown":{},"headers":["src/b.ts"]}' '[]' '[]' "$DEF" s o/r 7 abc main "$1"
}

big_build() { ledger_build "$BIGFILES" "$1" '[]' '[]' "$DEF" s o/r 7 abc main "$BIG"; }
L=$(long_build "{\"src/a.ts\":[[\"+\",5,\"$LONG_OK\"]],\"src/b.ts\":[]}")
eq "ledger: a Read credits an added line of exactly 2000 characters" '"read"' "$(status_of "$L" src/a.ts)"
L=$(long_build "{\"src/a.ts\":[[\"+\",5,\"$LONG_BAD\"]],\"src/b.ts\":[]}")
eq "ledger: a Read never credits an added line over 2000 characters, which the Read tool cuts" '"unseen"' "$(status_of "$L" src/a.ts)"
L=$(ledger_build "$BIGFILES" "$(jq -c -n --arg t "$LONG_BAD" '{state:"ok",reads:[],greps:[],shown:{"src/a.ts":[["+",5,$t]]},headers:["src/a.ts","src/b.ts"]}')" '[]' '[]' "$DEF" s o/r 7 abc main "{\"src/a.ts\":[[\"+\",5,\"$LONG_BAD\"]],\"src/b.ts\":[]}")
eq "ledger: the same long line is covered when the diff shows it" '"diff_seen"' "$(status_of "$L" src/a.ts)"
L=$(big_build '{"state":"ok","reads":[{"path":"src/a.ts","start":1,"end":2000}],"greps":[],"shown":{},"headers":[]}')
eq "ledger: a Read stopping at line 2000 does not cover line 2500" '"unseen"' "$(status_of "$L" src/a.ts)"
L=$(big_build '{"state":"ok","reads":[{"path":"src/a.ts","start":2400,"end":2599}],"greps":[],"shown":{},"headers":[]}')
eq "ledger: a Read window over line 2500 covers it" '"read"' "$(status_of "$L" src/a.ts)"
eq "ledger: a file with no changed lines needs its header seen" '"unseen"' "$(status_of "$L" src/b.ts)"
L=$(big_build '{"state":"ok","reads":[],"greps":[],"shown":{},"headers":["src/b.ts"]}')
eq "ledger: a file with no changed lines is diff_seen once its header is shown" '"diff_seen"' "$(status_of "$L" src/b.ts)"
L=$(big_build '{"state":"ok","reads":[{"path":"src/b.ts","start":1,"end":5}],"greps":[],"shown":{},"headers":[]}')
eq "ledger: a file with no changed lines is covered by reading it" '"read"' "$(status_of "$L" src/b.ts)"

L=$(build '{"state":"missing","reads":[],"greps":[],"shown":{},"headers":[]}')
eq "ledger: a missing execution log is incomplete" '["false","\"missing\""]' "$(field "$L" '[(.summary.complete | tostring), (.summary.exec_log | tojson)]')"
L=$(build "$(full_exec)" '["policy unreadable: bad"]')
eq "ledger: an error makes it incomplete" '[false,1]' "$(field "$L" '[.summary.complete, (.errors | length)]')"

FIND='[{"id":"f1","path":"src/app.ts","start_line":2,"end_line":2,"category":"logic","severity":"nit","trigger":"t","rule_quote":"","evidence":"e","in_diff":true},{"id":"f2","path":"src/app.ts","start_line":99,"end_line":99,"category":"logic","severity":"important","trigger":"t","rule_quote":"","evidence":"e","in_diff":false}]'
L=$(build "$(full_exec)" '[]' "$FIND")
eq "ledger: findings are carried with null verifier fields" '[2,[null,null,null,null]]' "$(field "$L" '[(.findings | length), (.findings[0] | [.found_by, .verifier_model, .verification, .outcome])]')"
eq "ledger: findings outside the diff are counted" '1' "$(field "$L" .summary.dropped_findings)"

HF_CHG='{"claude/settings.example.json":[["+",1,"x"]],"scripts/claude-review-lib/ledger.jq":[["+",2,"y"]],"src/a.ts":[["+",3,"z"]]}'
HF_FILES=$(classify_files '[{"path":"claude/settings.example.json","added":1,"deleted":0,"binary":false,"mode_old":"100644","mode_new":"100644"},{"path":"scripts/claude-review-lib/ledger.jq","added":1,"deleted":0,"binary":false,"mode_old":"100644","mode_new":"100644"},{"path":"src/a.ts","added":1,"deleted":0,"binary":false,"mode_old":"100644","mode_new":"100644"}]' "$DEF")
HF_EXEC=$(jq -c -n --argjson ch "$HF_CHG" '{state: "ok", reads: [], greps: [], shown: $ch, headers: ($ch | keys)}')
HF_L=$(ledger_build "$HF_FILES" "$HF_EXEC" '[]' '[]' "$DEF" s o/r 7 abc main "$HF_CHG")
eq "ledger: every file entry carries human_floor" '[true,true,true]' "$(field "$HF_L" '[.files[] | has("human_floor")]')"
eq "ledger: a floor file is flagged" 'true' "$(field "$HF_L" '.files[] | select(.path == "claude/settings.example.json") | .human_floor')"
eq "ledger: an ordinary file is not flagged" 'false' "$(field "$HF_L" '.files[] | select(.path == "src/a.ts") | .human_floor')"
eq "ledger: a review config file is flagged as both" '[true,true]' "$(field "$HF_L" '.files[] | select(.path == "scripts/claude-review-lib/ledger.jq") | [.review_config, .human_floor]')"
eq "ledger: the floor flag does not change coverage" '[3,0,true]' "$(field "$HF_L" '[.summary.diff_seen, .summary.unseen, .summary.complete]')"
eq "ledger: the floor flag survives into the outcome reasons" 't2,review_config,human_floor' "$(printf '%s' "$HF_L" | outcome_compute | jq -r '[.reasons[].code] | join(",")')"
HF_ONLY=$(ledger_build "$(jq -c '[.[] | select(.path == "claude/settings.example.json")]' <<< "$HF_FILES")" "$HF_EXEC" '[]' '[]' "$DEF" s o/r 7 abc main "$HF_CHG")
eq "ledger: a floor file alone under the built-in policy is needs-human for human_floor only" '"needs-human" human_floor' "$(printf '%s' "$HF_ONLY" | outcome_compute | jq -r '[(.decision | tojson), ([.reasons[].code] | join(","))] | join(" ")')"

exit "$fail"

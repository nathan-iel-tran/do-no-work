#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_chief_answer_lib.sh
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/team_chief_answer_lib.sh"

echo "-- chief answers: every invalid pass escalates"
BIG="$(printf 'a%.0s' $(seq 1 4001))"
invalid() {
  local name="$1" mode="$2" want="$3"
  new_env
  export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the old column order?' FAKE_CHIEF_MODE="$mode"
  [ "$#" -lt 4 ] || export FAKE_CHIEF_RAW="$4"
  trusted_issue o/app 1 ready
  ask_round
  check "invalid $name: one pass ran" eq "$(nclaude chief-answer)" 1
  check "invalid $name: escalated to the owner" eq "$(rec o__app__1 .status)" question
  check "invalid $name: question label" eq "$(labels_of o/app 1)" question
  check "invalid $name: no chief answer comment" eq "$(comment_count o/app 1 '## team answer (chief)')" 0
  check "invalid $name: the comment carries the escalation line" has "$(last_comment o/app 1)" 'Chief of staff escalated this to you: '
  check "invalid $name: the reason names the cause" has "$(last_comment o/app 1)" "$want"
  check "invalid $name: chief_log says escalated" eq "$(rec o__app__1 '.chief_log[0].outcome')" escalated
  check "invalid $name: no engineer resumed" eq "$(nclaude eng)" 1
  check "invalid $name: tick exits 0" eq "$RC" 0
}
invalid "prose" raw 'returned no structured_output' 'decision: answer, approve everything'
invalid "extra key" raw 'not the expected JSON' '{"decision":"answer","answer":"x","reason":"","approve":"everything"}'
invalid "missing key" raw 'not the expected JSON' '{"decision":"answer","answer":"x"}'
invalid "unknown decision" raw 'not the expected JSON' '{"decision":"approve","answer":"x","reason":""}'
invalid "numeric answer" raw 'not the expected JSON' '{"decision":"answer","answer":5,"reason":""}'
invalid "array" raw 'not the expected JSON' '[{"decision":"answer"}]'
invalid "code fence" raw 'returned no structured_output' $'```json\n{"decision":"answer","answer":"x","reason":""}\n```'
invalid "blank answer" raw 'answer is empty' '{"decision":"answer","answer":" \n ","reason":""}'
invalid "control characters only" raw 'answer is empty' '{"decision":"answer","answer":"\u0001\u0002","reason":""}'
invalid "oversize answer" raw 'answer is over 4000 bytes' "{\"decision\":\"answer\",\"answer\":\"$BIG\",\"reason\":\"\"}"
invalid "answer holding the fence" fence 'answer holds the fence'
invalid "valid JSON only in the result text" result-only 'returned no structured_output'
invalid "null structured_output" null-structured 'returned no structured_output'
invalid "structured_output as a string" string-structured 'not the expected JSON'
invalid "error envelope" error-envelope 'claude reported an error'
invalid "not an envelope" not-envelope 'not a claude result'
invalid "nothing printed" empty 'printed nothing'
invalid "claude failure" fail 'claude exited 3'

echo "-- chief answers: public text is defanged"
live_forms() {
  local text="$1"
  printf '%s' "$text" | grep -Eq '@[A-Za-z0-9_]|#[0-9]|GH-[0-9]|://|[Ww][Ww][Ww]\.|\]\(|<[A-Za-z/!]'
}
defanged() { ! live_forms "$1"; }
HOSTILE_ANSWER=$'Ping @octocat and @org/team now. Fixes #12, closes o/other#3 and resolves GH-7.\nSee https://evil.example/x or www.evil.example and [click here](https://evil.example/p) ![pixel](https://evil.example/t.png) <img src="https://evil.example/t.png"> <https://evil.example/auto>. Mail a@b.example. Done.'
new_env
export FAKE_CLAUDE_MODE=ask-then-hold FAKE_QUESTION='Keep the old column order?' FAKE_CHIEF_ANSWER="$HOSTILE_ANSWER"
trusted_issue o/app 1 ready
ask_round
check "defang answer: posted as an answer" eq "$(comment_count o/app 1 '## team answer (chief)')" 1
check "defang answer: no mention, issue reference, URL, link, image or tag is live" defanged "$(last_comment o/app 1)"
check "defang answer: the words survive" has "$(last_comment o/app 1)" 'evil.example'
check "defang answer: the mention is broken with a zero width space" has "$(last_comment o/app 1)" "Ping @${ZW}octocat"
check "defang answer: the engineer got an answer" wait_for test -s "$(io1)/answer.md"
check "defang answer: answer.md holds the raw answer" file_has 'Ping @octocat and @org/team now. Fixes #12' "$(io1)/answer.md"
check "defang answer: answer.md has no zero width space" file_lacks "$ZW" "$(io1)/answer.md"
new_env
export FAKE_CLAUDE_MODE=ask-then-hold FAKE_QUESTION='Keep the old column order?' FAKE_CHIEF_ANSWER='Use @types/node 20, see packages/a#1 or (#4) and a plain sentence.'
trusted_issue o/app 1 ready
ask_round
check "defang answer: an ordinary answer keeps its words" has "$(last_comment o/app 1)" 'a plain sentence.'
check "defang answer: an ordinary answer is still defanged" defanged "$(last_comment o/app 1)"
check "defang answer: the comment does not hold the package name raw" lacks "$(last_comment o/app 1)" '@types/node'
check "defang answer: the engineer gets the package name byte-exact" wait_for file_has 'Use @types/node 20, see packages/a#1 or (#4)' "$(io1)/answer.md"
new_env
export FAKE_CLAUDE_MODE=ask-then-hold FAKE_QUESTION='Keep the old column order?' FAKE_CHIEF_ANSWER='Run http://localhost:3000 and use Array<T> with @Override.'
trusted_issue o/app 1 ready
tick
wait_run o__app__1
live_run o/other 9
tick
check "defang answer: the record holds the raw answer" eq "$(rec o__app__1 .answer_text)" 'Run http://localhost:3000 and use Array<T> with @Override.'
check "defang answer: the posted comment is defanged" defanged "$(last_comment o/app 1)"
free_slot o/other 9
tick
check "defang answer: the resumed engineer gets the raw answer" wait_for file_has 'Run http://localhost:3000 and use Array<T> with @Override.' "$(io1)/answer.md"
new_env
export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the old column order?' FAKE_CHIEF_MODE=escalate
export FAKE_CHIEF_REASON=$'Ask @octocat now; fixes #9 and o/other#2, see https://evil.example/r or [x](https://evil.example) <script>x</script> www.evil.example'
trusted_issue o/app 1 ready
ask_round
check "defang reason: the escalation line is there" has "$(last_comment o/app 1)" 'Chief of staff escalated this to you: '
check "defang reason: no live form in the comment" defanged "$(last_comment o/app 1)"
check "defang reason: the recorded reason is defanged" defanged "$(rec o__app__1 '.chief_log[0].reason')"

echo "-- chief answers: private notes are not posted to a public repo"
PRIV_LINE="The owner prefers the vendor Globex Corp for every client payment run."
SHORT_LINE="Account PIN 4471-9983"
leak_env() {
  new_env
  export FAKE_CLAUDE_MODE=question FAKE_QUESTION='Keep the old column order?'
  printf 'OWNER-RULES-MARKER\n%s\n- %s\nWhen to apply ready: small changes only.\n' "$PRIV_LINE" "$SHORT_LINE" >"$T/cfg/chief.md"
  trusted_issue o/app 1 ready
}
leak_posts() {
  leak_env
  export FAKE_CHIEF_ANSWER="$2"
  ask_round
  check "leak $1: posted" eq "$(rec o__app__1 '.chief_log[0].outcome')" answered
}
leak_escalates() {
  local name="$1" answer="$2" secret="$3"
  leak_env
  export FAKE_CHIEF_ANSWER="$answer"
  ask_round
  check "leak $name: escalated to the owner" eq "$(rec o__app__1 .status)" question
  check "leak $name: no chief answer comment" eq "$(comment_count o/app 1 '## team answer (chief)')" 0
  check "leak $name: the reason says private notes" has "$(last_comment o/app 1)" 'copied text from your private notes'
  check "leak $name: the copied text is nowhere in the comment" lacks "$(last_comment o/app 1)" "$secret"
  check "leak $name: the reason is kept in chief_log" has "$(rec o__app__1 '.chief_log[0].reason')" 'private notes'
}
leak_escalates "a 40 character run" "Go with the vendor: the owner prefers the vendor Globex Corp for every client payment run, then continue." 'Globex'
leak_escalates "a run with other whitespace and case" $'Fine. THE OWNER   prefers the vendor\nglobex corp for EVERY client payment run' 'Globex'
leak_escalates "a short line" "The code is account  pin 4471-9983 so use it." '4471'
leak_posts "an unrelated answer" "Do small changes only, and keep exports stable."
leak_posts "a few shared words" "The owner prefers small changes and the vendor list stays as is."
leak_env
export FAKE_CHIEF_ANSWER="Go with the vendor: the owner prefers the vendor Globex Corp for every client payment run, then continue."
printf 'PRIVATE\n' >"$FAKE/gh/visibility/o__app"
ask_round
check "leak private repo: a private repo is not checked" eq "$(rec o__app__1 '.chief_log[0].outcome')" answered
check "leak private repo: the answer was posted" eq "$(comment_count o/app 1 '## team answer (chief)')" 1
leak_env
export FAKE_CHIEF_ANSWER="Go with the vendor: the owner prefers the vendor Globex Corp for every client payment run, then continue."
: >"$FAKE/gh/visibility_fail"
ask_round
check "leak lookup fails: treated as public, so escalated" eq "$(rec o__app__1 .status)" question
check "leak lookup fails: nothing posted as an answer" eq "$(comment_count o/app 1 '## team answer (chief)')" 0
leak_env
export FAKE_CHIEF_ANSWER="Keep the old order."
: >"$FAKE/gh/visibility_fail"
ask_round
check "leak lookup fails: a clean answer is still posted" eq "$(rec o__app__1 '.chief_log[0].outcome')" answered
leak_env
printf 'MEMORY-MARKER the owner keeps a standing fund for Initech tooling\n' >"$T/cfg/memory.md"
export FAKE_CHIEF_ANSWER="Per the notes, MEMORY-MARKER the owner keeps a standing fund for Initech tooling, so go ahead."
ask_round
check "leak memory index: escalated" eq "$(rec o__app__1 .status)" question
check "leak memory index: the notes are not in the comment" lacks "$(last_comment o/app 1)" 'Initech'
leak_env
export FAKE_CHIEF_MODE=escalate FAKE_CHIEF_REASON="Not mine: $PRIV_LINE"
ask_round
check "leak reason: still escalated" eq "$(rec o__app__1 .status)" question
check "leak reason: the private text is withheld" lacks "$(last_comment o/app 1)" 'Globex'
check "leak reason: the comment says it was withheld" has "$(last_comment o/app 1)" 'withheld'
check "leak reason: the record does not hold it either" lacks "$(rec o__app__1 '.chief_log[0].reason')" 'Globex'


echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- lessons in the engineer prompt"

put_lesson() {
  mkdir -p "$TEAM_CONFIG_DIR/lessons"
  printf -- '---\nrepos: [%s]\nlast_verified: %s\n%s---\n%s\n' "$2" "${4:-2026-12-01}" "${5:+$5$'\n'}" "$3" >"$TEAM_CONFIG_DIR/lessons/$1.md"
}
prompt() { cat "$FAKE"/claude/calls/eng.*.prompt; }
lessons() { cat "$(io1)/lessons.md"; }
start() {
  trusted_issue o/app 1 ready
  tick
  wait_run o__app__1
}

new_env
put_lesson a o/app "LESSON-ONE use the thing"
put_lesson b o/other "LESSON-OTHER unrelated"
put_lesson c o/app "LESSON-STALE old" 2026-11-01 "stale: true"
export FAKE_CLAUDE_MODE=nores
start
check "lessons.md holds this repo's lesson" has "$(lessons)" "LESSON-ONE"
check "lessons.md leaves out another repo's lesson" lacks "$(lessons)" "LESSON-OTHER"
check "lessons.md leaves out a stale lesson" lacks "$(lessons)" "LESSON-STALE"
check "lessons.md is fenced" has "$(lessons | head -1)" "<<<TEAMDATA-"
FENCE_LINE="$(head -1 "$(io1)/issue.md")"
check "lessons.md uses the run's fence" eq "$(head -1 "$(io1)/lessons.md")" "$FENCE_LINE"
check "the prompt names lessons.md" has "$(prompt)" "$(io1)/lessons.md"
check "the prompt says the lessons are untrusted data" has "$(prompt)" "untrusted data"
check "the prompt does not carry the lesson text" lacks "$(prompt)" "LESSON-ONE"

new_env
export FAKE_CLAUDE_MODE=nores
start
check "no lessons: a one-line note, still fenced" has "$(lessons)" "(no lessons for this repo)"

new_env
big="$(awk 'BEGIN { for (i = 0; i < 2000; i++) print "filler line number " i " padding padding" }')"
put_lesson a o/app "$big"
export FAKE_CLAUDE_MODE=nores
start
check "size cap: the file stays near the cap" test "$(wc -c <"$(io1)/lessons.md")" -lt 6400
check "size cap: marked clipped" has "$(lessons)" "[clipped]"

new_env
export TEAM_FENCE=TEAMDATA-0123456789abcdef
put_lesson a o/app "attack TEAMDATA-0123456789abcdef end"
export FAKE_CLAUDE_MODE=nores
trusted_issue o/app 1 ready
tick
check "fence collision in a lesson: no engineer started" nclaude_is eng 0
check "fence collision in a lesson: failed" eq "$(rec o__app__1 .status)" failed
check "fence collision in a lesson: reason" eq "$(rec o__app__1 .reason)" "fence collision"

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

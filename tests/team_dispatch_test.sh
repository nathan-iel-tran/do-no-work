#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- usage and config errors"
new_env
tick --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: team-dispatch"
tick --bogus
check "unknown flag exits 2" eq "$RC" 2
tick --once nonsense
check "malformed --once exits 2" eq "$RC" 2
new_env
rm -f "$TEAM_CONFIG_DIR/config.json"
tick
check "missing config exits 2" eq "$RC" 2
check "missing config points at examples/team" has "$ERR" "examples/team"
check "missing config calls nothing" eq "$(ncalls gh)" 0

echo "-- trust: label actor"
new_env
trusted_issue o/app 1 ready
add_events o/app 1 mallory
tick
check "outsider: tick exits 0" eq "$RC" 0
check "outsider: no engineer started" eq "$(nclaude eng)" 0
check "outsider: no label edit" eq "$(ncalls 'issue edit')" 0
check "outsider: no label created" eq "$(ncalls 'label create')" 0
check "outsider: issue keeps ready" eq "$(labels_of o/app 1)" ready
check "outsider: skip logged with the actor" has "$ERR" 'o/app#1'
check "outsider: skip names the actor" has "$ERR" 'mallory'
check "outsider: no record written" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"
check "outsider: no worktree" test ! -e "$TEAM_STATE_DIR/worktrees/o__app__1"

new_env
trusted_issue o/app 1 ready
tick
check "allowed actor: engineer started" wait_for nclaude_is eng 1
check "allowed actor: claimed, ready removed" eq "$(labels_of o/app 1)" claimed:eng
check "allowed actor: one issue edit" eq "$(ncalls 'issue edit')" 1
check "allowed actor: claim edit is add claimed:eng and remove ready in one call" has "$(calls | grep 'issue edit')" '--add-label claimed:eng --remove-label ready'
check "allowed actor: claim label created first" eq "$(ncalls 'label create claimed:eng')" 1
check "allowed actor: claim label uses the shared table colour" has "$(calls | grep 'label create claimed:eng')" '--color 1d76db --description Claimed by the team dispatcher'
check "allowed actor: record running" eq "$(rec o__app__1 .status)" running
check "allowed actor: record counts the run" eq "$(rec o__app__1 .runs)" 1
check "allowed actor: record names repo and issue" eq "$(rec o__app__1 '[.repo, .issue] | join("#")')" "o/app#1"

new_env
add_issue o/app 1 ready
add_events o/app 1 bob
tick
check "actor match is case-insensitive" wait_for nclaude_is eng 1

new_env
add_issue o/app 1 ready
add_events o/app 1 alice mallory
tick
check "re-labelled by an outsider: skipped" eq "$(nclaude eng)" 0
check "re-labelled by an outsider: no edit" eq "$(ncalls 'issue edit')" 0

new_env
add_issue o/app 1 ready
add_events o/app 1 mallory alice
tick
check "outsider first, allowed actor last: dispatched" wait_for nclaude_is eng 1

new_env
add_issue o/app 1 ready
printf '%s\n' '[{"event":"labeled","label":{"name":"ready"},"actor":{"login":"alice"},"created_at":"2026-01-01T00:00:01Z"},{"event":"labeled","label":{"name":"bug"},"actor":{"login":"mallory"},"created_at":"2026-01-01T00:00:02Z"},{"event":"commented","actor":{"login":"mallory"},"created_at":"2026-01-01T00:00:03Z"}]' >"$FAKE/gh/events/o__app__1.json"
tick
check "other label events by an outsider do not count" wait_for nclaude_is eng 1

new_env
add_issue o/app 1 ready
printf '%s\n' '[{"event":"labeled","label":{"name":"ready"},"actor":{"login":"alice"},"created_at":"2026-01-01T00:00:01Z"}][{"event":"labeled","label":{"name":"ready"},"actor":{"login":"mallory"},"created_at":"2026-01-01T00:00:09Z"}]' >"$FAKE/gh/events/o__app__1.json"
tick
check "paginated events: last page outsider is skipped" eq "$(nclaude eng)" 0

new_env
add_issue o/app 1 ready
printf '%s\n' '[{"event":"labeled","label":{"name":"ready"},"actor":{"login":"mallory"},"created_at":"2026-01-01T00:00:01Z"}][{"event":"labeled","label":{"name":"ready"},"actor":{"login":"alice"},"created_at":"2026-01-01T00:00:09Z"}]' >"$FAKE/gh/events/o__app__1.json"
tick
check "paginated events: last page allowed is dispatched" wait_for nclaude_is eng 1

new_env
add_issue o/app 1 ready
printf '%s\n' '[{"event":"labeled","label":{"name":"ready"},"actor":null,"created_at":"2026-01-01T00:00:01Z"}]' >"$FAKE/gh/events/o__app__1.json"
tick
check "deleted actor (null) is skipped" eq "$(nclaude eng)" 0

new_env
add_issue o/app 1 ready
: >"$FAKE/gh/events_fail_o__app__1"
tick
check "events API error: skipped" eq "$(nclaude eng)" 0
check "events API error: no edit" eq "$(ncalls 'issue edit')" 0
check "events API error: tick reports an error (exit 1)" eq "$RC" 1
check "events API error: logged" has "$ERR" 'o/app#1'

new_env
add_issue o/app 1 ready
tick
check "no events at all: skipped" eq "$(nclaude eng)" 0
check "no events at all: no edit" eq "$(ncalls 'issue edit')" 0
check "no events at all: tick exits 0" eq "$RC" 0

echo "-- trust: approval is bound to the issue text"
new_env
trusted_issue o/app 1 ready
set_edited o/app 1 2026-01-01T00:20:00Z
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z)]"
tick
check "edited after the label: tick exits 0" eq "$RC" 0
check "edited after the label: no engineer started" eq "$(nclaude eng)" 0
check "edited after the label: no label edit" eq "$(ncalls 'issue edit')" 0
check "edited after the label: issue keeps ready" eq "$(labels_of o/app 1)" ready
check "edited after the label: no record written" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"
check "edited after the label: no worktree" test ! -e "$TEAM_STATE_DIR/worktrees/o__app__1"
check "edited after the label: skip logged with the issue" has "$ERR" 'o/app#1'
check "edited after the label: skip says it was edited" has "$ERR" 'edited after'

new_env
trusted_issue o/app 1 ready
set_edited o/app 1 2026-01-01T00:05:00Z
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z)]"
tick
check "edited before the label: dispatched" wait_for nclaude_is eng 1
check "edited before the label: claimed" has "$(labels_of o/app 1)" claimed:eng

new_env
trusted_issue o/app 1 ready
tick
check "never edited: dispatched" wait_for nclaude_is eng 1
check "never edited: edit time asked once" eq "$(ncalls 'api graphql')" 1

new_env
trusted_issue o/app 1 ready
set_edited o/app 1 2026-01-01T00:10:00Z
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z)]"
tick
check "edited in the same second as the label: skipped" eq "$(nclaude eng)" 0

new_env
trusted_issue o/app 1 ready
set_edited o/app 1 2026-01-01T00:20:00Z
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z),$(label_event alice 2026-01-01T00:30:00Z)]"
tick
check "re-labelled by an allowed actor after the edit: dispatched" wait_for nclaude_is eng 1

new_env
trusted_issue o/app 1 ready
set_edited o/app 1 2026-01-01T00:20:00Z
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z),$(label_event mallory 2026-01-01T00:30:00Z)]"
tick
check "re-labelled by an outsider after the edit: skipped" eq "$(nclaude eng)" 0

new_env
trusted_issue o/app 1 ready
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z),$(rename_event 2026-01-01T00:20:00Z)]"
tick
check "renamed after the label: skipped" eq "$(nclaude eng)" 0
check "renamed after the label: no label edit" eq "$(ncalls 'issue edit')" 0
check "renamed after the label: skip says it was edited" has "$ERR" 'edited after'

new_env
trusted_issue o/app 1 ready
write_events o/app 1 "[$(rename_event 2026-01-01T00:05:00Z),$(label_event alice 2026-01-01T00:10:00Z)]"
tick
check "renamed before the label: dispatched" wait_for nclaude_is eng 1

new_env
trusted_issue o/app 1 ready
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z),$(rename_event 2026-01-01T00:20:00Z),$(label_event alice 2026-01-01T00:30:00Z)]"
tick
check "renamed, then re-labelled by an allowed actor: dispatched" wait_for nclaude_is eng 1

new_env
trusted_issue o/app 1 ready
: >"$FAKE/gh/graphql_fail_o__app__1"
tick
check "edit time API error: skipped" eq "$(nclaude eng)" 0
check "edit time API error: no label edit" eq "$(ncalls 'issue edit')" 0
check "edit time API error: issue keeps ready" eq "$(labels_of o/app 1)" ready
check "edit time API error: tick exits 1" eq "$RC" 1
check "edit time API error: logged" has "$ERR" 'o/app#1'

new_env
trusted_issue o/app 1 ready
: >"$FAKE/gh/graphql_garbage_o__app__1"
tick
check "edit time missing from the answer: skipped" eq "$(nclaude eng)" 0
check "edit time missing from the answer: no label edit" eq "$(ncalls 'issue edit')" 0
check "edit time missing from the answer: tick exits 1" eq "$RC" 1

new_env
trusted_issue o/app 1 ready
set_edited o/app 1 not-a-date
tick
check "unparseable edit time: skipped" eq "$(nclaude eng)" 0
check "unparseable edit time: tick exits 1" eq "$RC" 1

new_env
add_issue o/app 1 ready
add_events o/app 1 mallory
tick
check "outsider: edit time is not fetched" eq "$(ncalls 'api graphql')" 0

new_env
trusted_issue o/app 1 ready
set_edited o/app 1 2026-01-01T00:20:00Z
write_events o/app 1 "[$(label_event alice 2026-01-01T00:10:00Z)]"
tick --dry-run
check "dry run: edited after the label is not listed" lacks "$OUT" 'would claim'
tick --once o/app#1
check "--once: edited after the label is skipped" eq "$(nclaude eng)" 0

new_env
trusted_issue o/app 1 ready "Fix the bug" "Original body"
: >"$FAKE/gh/edit_race_o__app__1"
tick
check "edit during the claim: engineer started" wait_for nclaude_is eng 1
race_md="$TEAM_STATE_DIR/runs/o__app__1.io/issue.md"
check "edit during the claim: issue file holds the approved body" grep -qF -- 'Original body' "$race_md"
check "edit during the claim: issue file lacks the edited body" test -z "$(grep -F -- 'EDITED DURING THE CLAIM' "$race_md" || true)"
check "edit during the claim: kept text is the approved body" eq "$(jq -r '.body' "$TEAM_STATE_DIR/runs/o__app__1.approved")" "Original body"

echo "-- trust: issue and repo filters"
new_env
trusted_issue o/app 1 ready,epic
trusted_issue o/app 2 ready,claimed:eng
trusted_issue o/app 3 ready,needs-human
tick
check "epic, claimed and needs-human are not dispatched" eq "$(nclaude eng)" 0
check "excluded labels: no events fetched" eq "$(ncalls 'issues/')" 0
check "excluded labels: no edit" eq "$(ncalls 'issue edit')" 0

new_env
trusted_issue o/engine 1 ready
tick
check "engine repo is not dispatched" eq "$(nclaude eng)" 0
check "engine repo: no edit" eq "$(ncalls 'issue edit')" 0

new_env
cfg '. + {deny_repos: ["o/secrets"]}'
mk_remote o/secrets
trusted_issue o/secrets 1 ready
tick
check "deny_repos entry is not dispatched" eq "$(nclaude eng)" 0

new_env
cfg '. + {allow_repos: ["o/app"]}'
trusted_issue o/other 1 ready
tick
check "repo outside allow_repos is not dispatched" eq "$(nclaude eng)" 0
check "repo outside allow_repos: no edit" eq "$(ncalls 'issue edit')" 0

new_env
cfg '. + {owners: ["o", "p"], allow_repos: ["o/*", "p/*"]}'
tick
check "one search per owner" eq "$(ncalls 'search issues')" 2
check "search covers owner o" has "$(calls)" '--owner o'
check "search covers owner p" has "$(calls)" '--owner p'
check "search asks for the ready label" has "$(calls)" '--label ready'

new_env
: >"$FAKE/gh/search_fail"
tick
check "board search failure exits 1" eq "$RC" 1
check "board search failure is logged" has "$ERR" 'search'

new_env
trusted_issue o/app 1 ready
add_issue o/app 2 ready "Second" "x"
add_events o/app 2 alice
set_issue_state o/app 1 CLOSED
tick
check "closed issues are not on the board" eq "$(labels_of o/app 1)" ready

echo "-- topic scope"
topic_repos() { printf '%s\n' "$2" >"$FAKE/gh/topic_$1.json"; }
TOPIC_CFG='. + {allow_topic: "claude-team"}'
new_env
cfg "$TOPIC_CFG"
trusted_issue o/app 1 ready
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
tick
check "topic: a repo with the topic is dispatched" wait_for nclaude_is eng 1
check "topic: the owner was searched once" eq "$(ncalls 'search repos')" 1
check "topic: the search asked for the topic and the cap" has "$(calls)" 'search repos --owner o --topic claude-team --json fullName,isArchived --limit 1000'
check "topic: a clean tick exits 0" eq "$RC" 0

new_env
cfg "$TOPIC_CFG"
trusted_issue o/app 1 ready
tick
check "topic: a repo without the topic is not dispatched" eq "$(nclaude eng)" 0
check "topic: the skipped repo costs no events call" eq "$(ncalls 'issues/')" 0
check "topic: the skipped repo is not edited" eq "$(ncalls 'issue edit')" 0
check "topic: the issue keeps ready" eq "$(labels_of o/app 1)" ready
check "topic: the skip is logged" has "$ERR" 'o/app: repo is not allowed'
check "topic: skipping is not an error" eq "$RC" 0

new_env
cfg "$TOPIC_CFG"
trusted_issue o/app 1 ready
topic_repos o '[{"fullName":"o/app","isArchived":true}]'
tick
check "topic: an archived repo is not dispatched" eq "$(nclaude eng)" 0

new_env
cfg '. + {allow_topic: "claude-team", deny_repos: ["o/secrets"]}'
trusted_issue o/secrets 1 ready
trusted_issue o/engine 2 ready
topic_repos o '[{"fullName":"o/secrets","isArchived":false},{"fullName":"o/engine","isArchived":false}]'
tick
check "topic: deny_repos beats the topic" eq "$(nclaude eng)" 0
check "topic: the engine repo beats the topic" eq "$(ncalls 'issue edit')" 0

new_env
cfg "$TOPIC_CFG"
trusted_issue o/app 1 ready
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
: >"$FAKE/gh/topic_fail_o"
tick
check "topic: a failed search exits 1" eq "$RC" 1
check "topic: a failed search starts no engineer" eq "$(nclaude eng)" 0
check "topic: a failed search edits no label" eq "$(ncalls 'issue edit')" 0
check "topic: a failed search is logged with the owner" has "$ERR" 'team: scope: o: gh search repos failed'
check "topic: a failed search is not retried in the tick" eq "$(ncalls 'search repos')" 1
check "topic: a failed search takes no issue to the events call" eq "$(ncalls 'issues/')" 0

new_env
cfg "$TOPIC_CFG"
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
: >"$FAKE/gh/topic_fail_o"
tick
check "topic: a failed search exits 1 with an empty board" eq "$RC" 1

new_env
cfg '. + {allow_topic: "claude-team", owners: ["o", "p"], allow_repos: ["o/*", "p/*"]}'
trusted_issue o/app 1 ready
trusted_issue p/api 2 ready
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
topic_repos p '[{"fullName":"p/api","isArchived":false}]'
: >"$FAKE/gh/topic_fail_p"
tick
check "topic: one failing owner exits 1" eq "$RC" 1
check "topic: the healthy owner's repo is still dispatched" wait_for nclaude_is eng 1
check "topic: the healthy owner's issue is claimed" eq "$(labels_of o/app 1)" claimed:eng
check "topic: the failing owner's issue is untouched" eq "$(labels_of p/api 2)" ready

new_env
cfg "$TOPIC_CFG"
trusted_issue o/app 1 ready
trusted_issue o/other 2 ready
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
tick --dry-run
check "topic: dry run lists the topic repo" has "$OUT" 'would claim o/app#1'
check "topic: dry run omits the repo without the topic" lacks "$OUT" 'o/other'
check "topic: dry run exits 0" eq "$RC" 0

new_env
export FAKE_CLAUDE_MODE=handoff
cfg "$TOPIC_CFG"
trusted_issue o/app 1 ready
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
tick
wait_run o__app__1
unset FAKE_CLAUDE_MODE
topic_repos o '[]'
tick
check "topic: a handoff of a repo that lost the topic is not resumed" wait_for nclaude_is eng 1
check "topic: that handoff stays a handoff record" eq "$(rec o__app__1 .status)" handoff
check "topic: that skip is logged" has "$ERR" 'o/app: repo is not allowed'
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
tick
check "topic: the handoff resumes once the topic is back" wait_for nclaude_is eng 2

new_env
trusted_issue o/app 1 ready
tick
check "topic unset: the tick never searches repos" eq "$(ncalls 'search repos')" 0
check "topic unset: the repo is dispatched as before" wait_for nclaude_is eng 1

echo "-- claims, lock and concurrency"
new_env
trusted_issue o/app 1 ready
mkdir -p "$TEAM_STATE_DIR/lock"
echo "$$" >"$TEAM_STATE_DIR/lock/pid"
tick
check "overlapping tick exits 3" eq "$RC" 3
check "overlapping tick launches nothing" eq "$(nclaude eng)" 0
check "overlapping tick calls no gh" eq "$(ncalls gh)" 0
check "the other tick's lock is left alone" test -d "$TEAM_STATE_DIR/lock"

new_env
trusted_issue o/app 1 ready
tick
check "lock released after a tick" test ! -e "$TEAM_STATE_DIR/lock"

new_env
cfg '. + {concurrency: 2}'
live_run o/app 99
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
trusted_issue o/app 3 ready
tick
check "concurrency cap: exactly one new engineer" wait_for nclaude_is eng 1
check "concurrency cap: oldest issue claimed" eq "$(labels_of o/app 1)" claimed:eng
check "concurrency cap: second issue untouched" eq "$(labels_of o/app 2)" ready
check "concurrency cap: third issue untouched" eq "$(labels_of o/app 3)" ready

new_env
live_run o/app 99
trusted_issue o/app 1 ready
tick
check "at cap: nothing launched" eq "$(nclaude eng)" 0
check "at cap: board not searched" eq "$(ncalls 'search issues')" 0
check "at cap: tick exits 0" eq "$RC" 0

new_env
trusted_issue o/app 1 ready
trusted_issue o/app 2 ready
: >"$FAKE/gh/edit_fail_o__app__1"
tick
check "failed claim edit: issue 1 not run" eq "$(labels_of o/app 1)" ready
check "failed claim edit: no worktree for it" test ! -e "$TEAM_STATE_DIR/worktrees/o__app__1"
check "failed claim edit: next issue still launched" wait_for nclaude_is eng 1
check "failed claim edit: next issue claimed" eq "$(labels_of o/app 2)" claimed:eng
check "failed claim edit: tick reports an error" eq "$RC" 1

new_env
trusted_issue o/app 1 ready
: >"$FAKE/gh/edit_noop_o__app__1"
tick
check "ready still present after the claim: abandoned" eq "$(nclaude eng)" 0
check "ready still present after the claim: no record" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.json"
check "ready still present after the claim: no worktree" test ! -e "$TEAM_STATE_DIR/worktrees/o__app__1"

new_env
trusted_issue o/app 1 ready
: >"$FAKE/gh/label_fail"
tick
check "label create failure abandons the claim" eq "$(nclaude eng)" 0
check "label create failure leaves the issue ready" eq "$(labels_of o/app 1)" ready
check "label create failure exits 1" eq "$RC" 1

new_env
export FAKE_CLAUDE_MODE=handoff
trusted_issue o/app 1 ready
tick
wait_run o__app__1
unset FAKE_CLAUDE_MODE
trusted_issue o/app 2 ready
tick
check "handoff: first run recorded as handoff then resumed (runs=2)" eq "$(rec o__app__1 .runs)" 2
check "handoff: resumed run is running" eq "$(rec o__app__1 .status)" running
check "handoff: two engineer runs in total" wait_for nclaude_is eng 2
check "handoff: resumed in the same worktree" eq "$(sort -u "$FAKE"/claude/calls/eng.*.cwd | wc -l | tr -d ' ')" 1
check "handoff resume: argv passes the dispatcher-owned settings file" grep -qxF -- "$TEAM_STATE_DIR/runs/o__app__1.settings" "$(ls -t "$FAKE"/claude/calls/eng.*.args | head -n 1)"
check "handoff resume: deny list is the dispatcher's, not the engineer's" eq "$(jq -c '[.permissions.deny[] | select(startswith("Bash("))] | length' "$TEAM_STATE_DIR/runs/o__app__1.settings")" 42
check "handoff: resume prompt points at HANDOFF.md" has "$(cat "$FAKE"/claude/calls/eng.*.prompt)" "read $TEAM_STATE_DIR/runs/o__app__1.io/HANDOFF.md first"
check "handoff: new issue waits (concurrency 1)" eq "$(labels_of o/app 2)" ready
check "handoff: resumed issue keeps claimed:eng" eq "$(labels_of o/app 1)" claimed:eng
check "handoff: resume needs no second claim" eq "$(ncalls 'issue edit')" 1
check "handoff: the first prompt has no resume text" eq "$(grep -lF "read $TEAM_STATE_DIR/runs/o__app__1.io/HANDOFF.md first" "$FAKE"/claude/calls/eng.*.prompt | wc -l | tr -d ' ')" 1

new_env
export FAKE_CLAUDE_MODE=handoff
trusted_issue o/app 1 ready
tick
wait_run o__app__1
set_issue_state o/app 1 CLOSED
tick
check "handoff for a closed issue is not resumed" wait_for nclaude_is eng 1
check "handoff for a closed issue stays a handoff record" eq "$(rec o__app__1 .status)" handoff

new_env
export FAKE_CLAUDE_MODE=handoff
trusted_issue o/app 1 ready
tick
wait_run o__app__1
f="$FAKE/gh/issues/o__app__1.json"
jq -c '.labels = [{name: "needs-human"}]' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
tick
check "handoff whose claim was removed is not resumed" wait_for nclaude_is eng 1

echo "-- helpers"
new_env
out="$(bash -c '. "$1"; SCRATCH="$2"; LOGF="$3"; rc=0; run_bounded 1 "$4" sleep 30 || rc=$?; echo "rc=$rc"' _ "$T/bin/team-dispatch" "$T/tmp" "$T/helper.log" "$T/helper.out" 2>&1)"
check "run_bounded kills a command that outlives its budget (rc 124)" has "$out" 'rc=124'
out="$(bash -c '. "$1"; SCRATCH="$2"; LOGF="$3"; rc=0; run_bounded 20 "$4" sh -c "echo hello; exit 4" || rc=$?; echo "rc=$rc"' _ "$T/bin/team-dispatch" "$T/tmp" "$T/helper.log" "$T/helper.out" 2>&1)"
check "run_bounded returns the command's own status" has "$out" 'rc=4'
check "run_bounded captures stdout" eq "$(cat "$T/helper.out")" hello
no_proc() { ! pgrep -fx "sleep $1" >/dev/null; }
out="$(bash -c '. "$1"; SCRATCH="$2"; LOGF="$3"; rc=0; run_bounded 4251 "$4" true || rc=$?; echo "rc=$rc"' _ "$T/bin/team-dispatch" "$T/tmp" "$T/helper.log" "$T/helper.out" 2>&1)"
check "run_bounded returns 0 for a command inside its budget" has "$out" 'rc=0'
check "run_bounded leaves no watcher sleep behind" wait_for no_proc 4251
bash -c '. "$1"; SCRATCH="$2"; LOGF="$3"; for _ in $(seq 1 20); do run_bounded 4253 "$4" false || :; run_bounded 4253 "$4" /nonexistent/cmd || :; done' _ "$T/bin/team-dispatch" "$T/tmp" "$T/helper.log" "$T/helper.out" >/dev/null 2>&1
check "run_bounded leaves no watcher sleep behind when the command fails at once" wait_for no_proc 4253
out="$(bash -c '. "$1"; SCRATCH="$2"; LOGF="$3"; rc=0; run_bounded 1 "$4" sleep 4252 || rc=$?; echo "rc=$rc"' _ "$T/bin/team-dispatch" "$T/tmp" "$T/helper.log" "$T/helper.out" 2>&1)"
check "run_bounded times out a command that outlives its budget" has "$out" 'rc=124'
check "run_bounded kills the timed-out command" wait_for no_proc 4252

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

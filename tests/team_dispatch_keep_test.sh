#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

settle_failed() {
  local status="$1"
  wait_run o__app__1
  tick
  jq -c --arg s "$status" '.status = $s | .reason = "earlier run stopped"' "$TEAM_STATE_DIR/runs/o__app__1.json" >"$TEAM_STATE_DIR/runs/o__app__1.json.tmp"
  mv "$TEAM_STATE_DIR/runs/o__app__1.json.tmp" "$TEAM_STATE_DIR/runs/o__app__1.json"
  set_labels o/app 1 ready
  add_events o/app 1 alice
}

commit_in_wt() {
  printf 'work\n' >"$(wt1)/work.txt"
  git -C "$(wt1)" add work.txt
  git -C "$(wt1)" -c user.name=t -c user.email=t@example.com commit -q -m work
}

echo "-- a failed run that left commits resumes in place"
for status in failed blocked; do
  new_env
  trusted_issue o/app 1 ready
  tick
  settle_failed "$status"
  commit_in_wt
  head_before="$(git -C "$(wt1)" rev-parse HEAD)"
  tick
  check "$status with commits: second engineer started" wait_for nclaude_is eng 2
  check "$status with commits: safe-worktree-remove not called" test ! -s "$FAKE/swr.calls"
  check "$status with commits: the commit is still there" git -C "$(wt1)" merge-base --is-ancestor "$head_before" HEAD
  check "$status with commits: the file is still there" test -f "$(wt1)/work.txt"
  check "$status with commits: run count is 2" eq "$(rec o__app__1 .runs)" 2
  check "$status with commits: prompt says the worktree is kept" has "$(cat "$FAKE"/claude/calls/eng.*.prompt)" 'left its commits'
done

echo "-- a failed run that left dirty files resumes in place"
new_env
trusted_issue o/app 1 ready
tick
settle_failed blocked
git -C "$(wt1)" reset -q --hard HEAD~1
printf 'half done\n' >"$(wt1)/dirty.txt"
tick
check "dirty: second engineer started" wait_for nclaude_is eng 2
check "dirty: safe-worktree-remove not called" test ! -s "$FAKE/swr.calls"
check "dirty: the file is still there" test -f "$(wt1)/dirty.txt"

echo "-- a kept worktree whose git directory holds an unlisted config entry is never inspected"
new_env
trusted_issue o/app 1 ready
tick
settle_failed failed
commit_in_wt
canary="$T/canary"
evil="$T/evil"
cp -R "$TEAM_STATE_DIR/repos/o/app/.git" "$evil"
git --git-dir="$evil" config filter.x.clean "touch $canary; cat"
printf 'gitdir: %s/worktrees/o__app__1\n' "$evil" >"$(wt1)/.git"
printf '* filter=x\n' >"$(wt1)/.gitattributes"
printf 'more\n' >>"$(wt1)/work.txt"
tick
check "bad config: the filter never ran" test ! -e "$canary"
check "bad config: safe-worktree-remove was not called" test ! -s "$FAKE/swr.calls"
check "bad config: the run fails" eq "$(rec o__app__1 .status)" failed
check "bad config: the worktree is left alone" test -f "$(wt1)/work.txt"

echo "-- a worktree whose pointer is a link is never inspected"
for status in failed blocked; do
  new_env
  trusted_issue o/app 1 ready
  tick
  settle_failed "$status"
  commit_in_wt
  cp -R "$TEAM_STATE_DIR/repos/o/app" "$T/other"
  rm -f "$(wt1)/.git"
  ln -s "$T/other/.git" "$(wt1)/.git"
  tick
  check "$status with a linked pointer: no second engineer" nclaude_is eng 1
  check "$status with a linked pointer: safe-worktree-remove not called" test ! -s "$FAKE/swr.calls"
  check "$status with a linked pointer: the run fails" eq "$(rec o__app__1 .status)" failed
  check "$status with a linked pointer: the reason names the pointer" has "$(rec o__app__1 .reason)" pointer
  rm -rf "$T/other"
done

echo "-- a worktree whose pointer is missing is never inspected"
new_env
trusted_issue o/app 1 ready
tick
settle_failed failed
commit_in_wt
rm -f "$(wt1)/.git"
tick
check "missing pointer: no second engineer" nclaude_is eng 1
check "missing pointer: safe-worktree-remove not called" test ! -s "$FAKE/swr.calls"
check "missing pointer: the run fails" eq "$(rec o__app__1 .status)" failed
check "missing pointer: the reason names the pointer" has "$(rec o__app__1 .reason)" pointer
check "missing pointer: the worktree is left alone" test -f "$(wt1)/work.txt"

echo "-- a worktree directory that is itself a link is never inspected"
new_env
trusted_issue o/app 1 ready
tick
settle_failed failed
commit_in_wt
mv "$(wt1)" "$T/moved-wt"
ln -s "$T/moved-wt" "$(wt1)"
tick
check "linked worktree directory: no second engineer" nclaude_is eng 1
check "linked worktree directory: safe-worktree-remove not called" test ! -s "$FAKE/swr.calls"
check "linked worktree directory: the reason names the pointer" has "$(rec o__app__1 .reason)" pointer

echo "-- a clean worktree still gets a fresh run"
new_env
trusted_issue o/app 1 ready
tick
settle_failed failed
git -C "$(wt1)" reset -q --hard HEAD~1
tick
check "clean: second engineer started" wait_for nclaude_is eng 2
check "clean: worktree went through safe-worktree-remove" has "$(cat "$FAKE/swr.calls")" 'o__app__1'

echo "-- commits are not kept when the earlier run did not fail"
new_env
trusted_issue o/app 1 ready
tick
settle_failed pr
commit_in_wt
: >"$FAKE/swr_refuse"
tick
check "pr record with commits: removal is still attempted" has "$(cat "$FAKE/swr.calls")" 'o__app__1'

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

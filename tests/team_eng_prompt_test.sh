#!/bin/bash
# shellcheck disable=SC2016 # fake scripts, bash -c scripts and match text hold literal dollar signs and backticks
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ENG="$REPO/claude/agents/eng.md"
pass=0
fail=0
check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}
eq() { [ "$1" = "$2" ]; }
body() { awk 'NR==1 { next } !done && $0 == "---" { done = 1; next } done { print }' "$ENG"; }
BODY="$(body)"
mentions() { grep -qF -- "$1" <<<"$BODY"; }
mentions_re() { grep -qEi -- "$1" <<<"$BODY"; }

echo "-- eng.md: checks"
check "the body stays under 120 lines" bash -c '[ "$(awk "NR==1 { next } !done && \$0 == \"---\" { done = 1; next } done { print }" "$1" | wc -l | tr -d " ")" -lt 120 ]' _ "$ENG"
check "the tool list is unchanged" eq "$(sed -n 's/^tools: *//p' "$ENG")" 'Read, Edit, Write, Glob, Grep, Bash'
check "runs every declared check" mentions_re 'declared checks.*Run every one|Run every one.*declared'
check "runs them after the last commit" mentions_re 'Checks, after your last commit'
check "pastes raw output under Proof" mentions_re 'raw output.*## Proof|## Proof.*raw output'
check "never a summary" mentions 'never a summary'
check "runs count-printing checks through pr-proof where allowed" mentions 'For a check that prints test counts, where `pr-proof` is allowed and the command is a single program with arguments, run it as `pr-proof -- <command>`'
check "other checks keep raw output" mentions 'paste the raw output of every other check as before'
check "a denied command ends blocked with the exact command" mentions_re 'denied.*write `blocked` with the exact command'
check "never swaps in another command" mentions_re 'never swap in another command'
check "gives the denied example" mentions 'denied: Bash(pnpm test:*)'
check "tells the engineer the dispatcher reruns the checks" mentions 'The dispatcher runs the same checks'

echo "-- eng.md: hooks"
check "never --no-verify" mentions '`--no-verify`'
check "fix the hook failure at its cause" mentions_re 'when one fails, fix the cause'

echo "-- eng.md: comments"
check "no comments by default" mentions 'write none by default'
check "keeps a license header" mentions 'license header'
check "keeps a public API doc comment" mentions 'public API doc comment'
check "keeps a linked constraint" mentions_re 'constraint forced by something you cannot change.*link'
check "keeps a suppression with a reason" mentions 'suppression with a reason'
check "deletes other comments in every file touched" mentions_re 'In every file you touch, delete the other comments'
check "names narration, banners and commented-out code" mentions_re 'narration, banners, commented-out code'
check "a TODO needs a ticket" mentions 'a TODO with no ticket'
check "rename, extract or type instead" mentions 'rename, extract or type it instead'
check "a workaround comment means fix the root cause" mentions_re 'justifies a workaround.*root cause'

echo "-- examples"
# shellcheck source=bin/team-lib.sh
. "$REPO/bin/team-lib.sh"
DENY='["Bash(gh pr merge:*)","Bash(gh issue edit:*)","Bash(gh pr edit:*)","Bash(gh label:*)","Bash(gh api:*)","Bash(git push --force:*)","Bash(git push -f:*)","Bash(git push --no-verify:*)","Bash(git push origin main:*)","Bash(git push origin master:*)","Bash(git commit --no-verify:*)","Bash(git commit -n:*)","Bash(git config:*)","Bash(git -c:*)","Bash(git -*)","Bash(git --work-tree:*)","Bash(git --git-dir:*)","Bash(git replace:*)","Bash(git * --no-v*)","Bash(git commit -n*)","Bash(git commit * -n*)","Bash(git push *refs/heads/*)","Bash(git push *:heads/*)","Bash(git push * main)","Bash(git push * master)","Bash(git push * main *)","Bash(git push * master *)","Bash(git push *:main)","Bash(git push *:master)","Bash(git push *+main)","Bash(git push *+master)","Bash(git push * --force)","Bash(git push * --force *)","Bash(git push * -f)","Bash(git push * -f *)","Bash(git push *--m*)","Bash(git push *--b*)","Bash(git push *--al*)"]'
for lang in go node python; do
  f="$REPO/examples/team/team-json/$lang.json"
  out="$(team_checks_parse "$f" "$DENY" 2>&1)" || out=""
  check "$lang example parses" test -n "$out"
  check "$lang example declares a test check" eq "$(jq -r '[.checks[].name] | index("test") != null' <<<"${out:-null}")" true
  check "$lang example derives a rule for every check" eq "$(jq -r '(.derived | length) >= (.checks | length)' <<<"${out:-null}")" true
done
check "the go example derives go test and golangci-lint" eq "$(team_checks_parse "$REPO/examples/team/team-json/go.json" "$DENY" | jq -c '.derived | map(select(. == "Bash(go test:*)" or . == "Bash(golangci-lint run:*)")) | length')" 2

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

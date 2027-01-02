#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DEPS="$REPO/bin/team-deps"
fail=0
pass=0
check() {
  if eval "$2"; then
    pass=$((pass + 1))
    echo "ok   $1"
  else
    fail=$((fail + 1))
    echo "FAIL $1"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/home" "$TMP/cfg" "$TMP/fake"
D="$TMP/fake"
export FAKE_DIR="$D" HOME="$TMP/home" TEAM_CONFIG_DIR="$TMP/cfg" TEAM_LAND_SH="$TMP/land.sh"
export PATH="$TMP/bin:$PATH"
unset XDG_CONFIG_HOME GITHUB_TOKEN GH_ENTERPRISE_TOKEN GH_HOST TEAM_AGENTS_DIR CLAUDE_CONFIG_DIR
export GH_TOKEN=the-owners-own-token
export TEAM_NOW=2027-01-05T00:00:00Z
VERDICTS="$HOME/.claude/verdicts"

SHA=0123456789abcdef0123456789abcdef01234567
OTHER=fedcba9876543210fedcba9876543210fedcba98
VFILE="$VERDICTS/app-7-${SHA:0:7}.md"

stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
D="$FAKE_DIR"
echo "gh $*" >>"$D/calls"
echo "${GH_TOKEN-unset}|${GITHUB_TOKEN-unset}" >>"$D/tokens"
repo="" owner="" prev="" fields=""
for a in "$@"; do
  [ "$prev" = -R ] && repo=$a
  [ "$prev" = --owner ] && owner=$a
  [ "$prev" = --json ] && fields=$a
  prev=$a
done
k=${repo//\//__}
boom() { [ ! -f "$D/fail.$1" ] || { echo "gh: boom $1 (HTTP 500)" >&2; exit 1; }; }
case "$1 $2" in
  "search repos") boom "search-$owner"; cat "$D/search-$owner.json" 2>/dev/null || echo '[]'; exit 0 ;;
  "pr list")
    boom list
    case ",$fields," in *,commits,*) echo "GraphQL: By the time this query traverses to the authors connection, it is requesting up to 1,000,000 possible nodes which exceeds the maximum limit of 500,000." >&2; exit 1 ;; esac
    if [ -f "$D/list-$k.json" ]; then jq -c 'if type == "array" then map(del(.commits)) else . end' "$D/list-$k.json"; else echo '[]'; fi
    exit 0 ;;
  "pr view")
    if [ "$fields" = commits ]; then
      boom viewcommits
      [ ! -f "$D/viewcommits.garbage" ] || { echo "not json"; exit 0; }
      jq -c '{commits: .[0].commits}' "$D/list-$k.json"
      exit 0
    fi
    boom view
    n=$(($(cat "$D/view.reads" 2>/dev/null || echo 0) + 1))
    echo "$n" >"$D/view.reads"
    [ "$n" -lt 2 ] || boom view2
    if [ "$n" -ge 2 ] && [ -f "$D/head2" ]; then printf '{"headRefOid":"%s"}\n' "$(cat "$D/head2")"; else printf '{"headRefOid":"%s"}\n' "$(cat "$D/head1")"; fi
    exit 0 ;;
  "pr diff") boom diff; cat "$D/diff-$k"; exit 0 ;;
  "pr comment")
    boom comment
    body=""
    prev=""
    for a in "$@"; do [ "$prev" = --body-file ] && body=$a; prev=$a; done
    echo "WRITE $*" >>"$D/writes"
    cp "$body" "$D/comment.body"
    exit 0 ;;
  "pr edit" | "pr merge") boom "$2"; echo "WRITE $*" >>"$D/writes"; exit 0 ;;
  "api user") echo '{"login":"lander-bot"}'; exit 0 ;;
esac
case "$*" in
  *pulls/*/commits*) boom apicommits; cat "$D/apicommits.json"; exit 0 ;;
esac
echo "fake gh: unhandled $*" >&2
exit 99
FAKE

stub_install "$TMP/bin" claude <<'FAKE'
#!/bin/bash
D="$FAKE_DIR"
{
  echo "--call--"
  printf 'arg=%s\n' "$@"
  echo "GH_TOKEN=${GH_TOKEN-unset}"
  echo "cwd=$PWD"
} >>"$D/claude.log"
prev=""
for a in "$@"; do
  [ "$prev" = --settings ] && printf 'settings=%s\n' "$(jq -c . "$a")" >>"$D/claude.log"
  [ "$prev" = --agents ] && printf 'agents=%s\n' "$(jq -c . "$a")" >>"$D/claude.log"
  prev=$a
done
cat >"$D/claude.stdin"
[ ! -f "$D/claude.fail" ] || { echo "claude: boom" >&2; exit 1; }
cat "$D/reply"
FAKE

stub_install "$TMP/bin" review-pass <<'FAKE'
#!/bin/bash
echo "review-pass $*" >>"$FAKE_DIR/rp.log"
echo "WRITE review-pass $*" >>"$FAKE_DIR/writes"
[ ! -f "$FAKE_DIR/rp.fail" ] || { echo "review-pass: refused" >&2; exit 1; }
exit 0
FAKE

cat >"$TMP/land.sh" <<'FAKE'
#!/bin/bash
echo "land $*" >>"$FAKE_DIR/land.log"
case "$1" in
  after) [ ! -f "$FAKE_DIR/after.fail" ] || { echo "after: boom" >&2; exit 1; }; echo MERGED; exit 0 ;;
  check) ;;
  *) exit 2 ;;
esac
n=$3
f=land
case "$*" in *--verdict*) f=land2 ;; esac
cat "$FAKE_DIR/$f-$n.out"
exit "$(cat "$FAKE_DIR/$f-$n.rc")"
FAKE

BODY_PATCH=$'Bumps the actions group with 1 update: [taiki-e/install-action](https://github.com/taiki-e/install-action).\n\nUpdates `taiki-e/install-action` from 2.91.11 to 2.91.12\n<details>\n<summary>Release notes</summary>\n</details>\n'
OLDDATE=2027-01-01T00:00:00Z

apicommits() {
  jq -n --argjson v "$1" --arg a "$2" --arg c "$3" '[{commit:{verification:{verified:$v}},author:{login:$a},committer:{login:$c}}]' >"$D/apicommits.json"
}

pr_list() {
  jq -n --arg sha "${4:-$SHA}" --arg body "$2" --arg date "$3" --arg au "${5:-app/dependabot}" --arg title "${6:-chore: bump taiki-e/install-action from 2.91.11 to 2.91.12}" \
    '[{number:7,title:$title,body:$body,author:{login:$au},headRefOid:$sha,commits:[{committedDate:"2026-12-01T00:00:00Z",authors:[{login:"dependabot[bot]"}]},{committedDate:$date,authors:[{login:"dependabot[bot]"}]}]}]' >"$D/list-$1.json"
}

PASS_REPLY=$'No findings.\nReview scope: full\nReviewed head: '"$SHA"$'\nVERDICT: PASS\n'
BLOCK_REPLY=$'- high bin/x:1 the bump pulls in a postinstall script.\nReview scope: full\nReviewed head: '"$SHA"$'\nVERDICT: BLOCK\n'

land_ready() {
  printf 'head: %s\ntier: auto (x)\nrun: gh pr edit 7 -R o/app --add-label REVIEWED\nrun: gh pr merge 7 -R o/app --squash --match-head-commit %s\nrun: bash %s after o/app 7\nREADY %s\n' "$1" "$1" "$TMP/land.sh" "$1" >"$D/land2-7.out"
  echo 0 >"$D/land2-7.rc"
}

reset() {
  rm -rf "$D" "$HOME/.claude" "$HOME/.config"
  mkdir -p "$D" "$HOME/.claude/agents"
  cp "$REPO/claude/agents/reviewer.md" "$HOME/.claude/agents/reviewer.md"
  printf '{"owners":["o"],"allow_repos":["o/*"],"label_actors":["bot"],"engine_repo":"nathan-iel-tran/do-no-work","allow_topic":"claude-team"}\n' >"$TEAM_CONFIG_DIR/config.json"
  printf '[{"fullName":"o/app","isArchived":false}]\n' >"$D/search-o.json"
  pr_list o__app "$BODY_PATCH" "$OLDDATE"
  printf '%s\n' "$SHA" >"$D/head1"
  apicommits true dependabot[bot] web-flow
  printf 'diff --git a/.github/workflows/ci.yml b/.github/workflows/ci.yml\n-      - uses: taiki-e/install-action@2.91.11\n+      - uses: taiki-e/install-action@2.91.12\n' >"$D/diff-o__app"
  printf 'head: %s\ntier: auto (no veto or hold path)\nNEEDS-REVIEW %s\n' "$SHA" "$SHA" >"$D/land-7.out"
  echo 3 >"$D/land-7.rc"
  land_ready "$SHA"
  printf '%s' "$PASS_REPLY" >"$D/reply"
}

run() {
  RC=0
  OUT="$("$DEPS" "$@" 2>&1)" || RC=$?
}
writes() { cat "$D/writes" 2>/dev/null; }
nwrites() { if [ -f "$D/writes" ]; then grep -c . "$D/writes"; else echo 0; fi; }
claude_calls() { if [ -f "$D/claude.log" ]; then grep -c '^--call--$' "$D/claude.log"; else echo 0; fi; }
has() { case "$OUT" in *"$1"*) return 0 ;; esac; return 1; }

echo "-- PASS: reviewed on the exact head, then landed as land.sh printed"
reset
run
check "exit 0" "[ $RC -eq 0 ]"
check "claude ran once" "[ \"\$(claude_calls)\" = 1 ]"
check "the reviewer card runs with no tools and no mcp" "grep -qx 'arg=--agent' '$D/claude.log' && grep -qx 'arg=reviewer' '$D/claude.log' && grep -q -- 'arg=--tools' '$D/claude.log' && grep -qx 'arg=' '$D/claude.log' && grep -qx 'arg=--strict-mcp-config' '$D/claude.log'"
check "the pass settings disable hooks" "grep -q 'settings={\"disableAllHooks\":true}' '$D/claude.log'"
check "the card's Opus model is kept" "grep '^agents=' '$D/claude.log' | sed 's/^agents=//' | jq -e '.reviewer.model == \"opus\"' >/dev/null"
check "the prompt names the exact head" "grep -q '$SHA' '$D/claude.log'"
check "claude does not get the gh token" "grep -qx 'GH_TOKEN=unset' '$D/claude.log'"
check "the fenced diff is on stdin" "head -n 1 '$D/claude.stdin' | grep -q '^<<<TEAMDATA-' && grep -q 'taiki-e/install-action@2.91.12' '$D/claude.stdin'"
check "the verdict file is the reply byte for byte" "[ \"\$(cat '$VFILE')\" = \"\$(cat '$D/reply')\" ]"
check "the label then the merge pinned to the reviewed head, as two calls" "[ \"\$(writes)\" = \"\$(printf 'WRITE pr edit 7 -R o/app --add-label REVIEWED\nWRITE pr merge 7 -R o/app --squash --match-head-commit %s' $SHA)\" ]"
check "land.sh check ran with the saved verdict and the reviewer id" "grep -q 'check o/app 7 --verdict $VFILE --reviewer team-deps' '$D/land.log'"
check "land.sh after ran last" "[ \"\$(tail -n 1 '$D/land.log')\" = 'land after o/app 7' ]"
check "no comment, no review-pass" "! grep -q 'pr comment' '$D/writes' && [ ! -f '$D/rp.log' ]"
check "every gh call ran under the caller's own token" "! grep -qv '^the-owners-own-token|unset\$' '$D/tokens'"
check "land.sh ran for the PR" "grep -q 'check o/app 7' '$D/land.log'"
run
check "a second run does not review the same head again" "[ \"\$(claude_calls)\" = 1 ]"

echo "-- exactly three days old is enough, a minor bump is fine"
reset
pr_list o__app $'Updates `x` from 1.2.3 to 1.3.0\n' 2027-01-02T00:00:00Z
run
check "3 days: reviewed" "[ \"\$(claude_calls)\" = 1 ]"

echo "-- BLOCK: comment the findings once, no review-pass, never retry the head"
reset
printf '%s' "$BLOCK_REPLY" >"$D/reply"
run
check "BLOCK: exit 0" "[ $RC -eq 0 ]"
check "BLOCK: verdict saved" "[ \"\$(cat '$VFILE')\" = \"\$(cat '$D/reply')\" ]"
check "BLOCK: one comment on the PR" "[ \"\$(grep -c 'pr comment 7 -R o/app' '$D/writes')\" = 1 ] && [ \"\$(nwrites)\" = 1 ]"
check "BLOCK: the comment carries the findings" "grep -q 'postinstall script' '$D/comment.body'"
check "BLOCK: no label, no merge, no land.sh with a verdict" "! grep -Eq 'pr (edit|merge)' '$D/writes' && ! grep -q -- '--verdict' '$D/land.log'"
run
check "BLOCK: the same head is not retried" "[ \"\$(claude_calls)\" = 1 ] && [ \"\$(nwrites)\" = 1 ] && has 'already has a verdict'"
pr_list o__app "$BODY_PATCH" "$OLDDATE" "$OTHER"
printf 'head: %s\ntier: auto (x)\nNEEDS-REVIEW %s\n' "$OTHER" "$OTHER" >"$D/land-7.out"
printf '%s\n' "$OTHER" >"$D/head1"
land_ready "$OTHER"
printf '%s' "$PASS_REPLY" | sed "s/$SHA/$OTHER/" >"$D/reply"
run
check "BLOCK: a new head is reviewed" "[ \"\$(claude_calls)\" = 2 ] && grep -q 'match-head-commit $OTHER' '$D/writes'"

echo "-- version skips"
skip_case() {
  reset
  pr_list o__app "$2" "${3-$OLDDATE}" "${4:-$SHA}" "${5:-app/dependabot}"
  run
  check "$1: no claude" "[ \"\$(claude_calls)\" = 0 ]"
  check "$1: no write" "[ \"\$(nwrites)\" = 0 ]"
  check "$1: exit 0" "[ $RC -eq 0 ]"
  check "$1: the reason is logged" "has '$6'"
}
skip_case "major bump" $'Updates `x` from 1.9.9 to 2.0.0\n' "$OLDDATE" "$SHA" app/dependabot "major bump"
skip_case "major bump written as v4 to v5" $'Updates `actions/checkout` from v4 to v5\n' "$OLDDATE" "$SHA" app/dependabot "major bump"
skip_case "0.x minor bump" $'Updates `x` from 0.4.1 to 0.5.0\n' "$OLDDATE" "$SHA" app/dependabot "0.x minor bump"
skip_case "one major in a group" $'Updates `a` from 1.0.0 to 1.0.1\nUpdates `b` from 3.1.0 to 4.0.0\n' "$OLDDATE" "$SHA" app/dependabot "major bump"
skip_case "a commit hash" $'Updates `x` from aaaaaaa to bbbbbbb\n' "$OLDDATE" "$SHA" app/dependabot "unparsable version"
skip_case "a prerelease" $'Updates `x` from 1.0.0 to 1.1.0-beta.1\n' "$OLDDATE" "$SHA" app/dependabot "unparsable version"
skip_case "a downgrade" $'Updates `x` from 1.3.0 to 1.2.0\n' "$OLDDATE" "$SHA" app/dependabot "not an upgrade"
skip_case "no update line" $'Bumps something.\n' "$OLDDATE" "$SHA" app/dependabot "no version update found"
skip_case "too new by a minute" "$BODY_PATCH" 2027-01-02T00:00:01Z "$SHA" app/dependabot "head commit is under 3 days old"
skip_case "no commit date" "$BODY_PATCH" "" "$SHA" app/dependabot "no head commit date"

echo "-- not a dependabot PR"
reset
pr_list o__app "$BODY_PATCH" "$OLDDATE" "$SHA" eng-bot
run
check "another author: not looked at" "[ \"\$(claude_calls)\" = 0 ] && [ ! -f '$D/land.log' ] && [ \"\$(nwrites)\" = 0 ]"
reset
pr_list o__app "$BODY_PATCH" "$OLDDATE" "$SHA" dependabot
run
check "a login without the app prefix: not looked at" "[ \"\$(claude_calls)\" = 0 ] && [ ! -f '$D/land.log' ]"

echo "-- every commit must be dependabot's alone"
commit_case() {
  reset
  jq "$2" "$D/list-o__app.json" >"$D/l.tmp" && mv "$D/l.tmp" "$D/list-o__app.json"
  run
  check "$1: no claude, no write, no land.sh" "[ \"\$(claude_calls)\" = 0 ] && [ \"\$(nwrites)\" = 0 ] && [ ! -f '$D/land.log' ]"
  check "$1: the reason is logged" "has 'skip: $3'"
}
commit_case "a commit by another author" '.[0].commits += [{committedDate:"2026-12-02T00:00:00Z",authors:[{login:"agent"}]}]' "a commit is not authored by dependabot"
commit_case "a co-author on a commit" '.[0].commits[1].authors += [{login:"agent"}]' "a commit is not authored by dependabot"
commit_case "a commit with no author login" '.[0].commits[1].authors = [{}]' "a commit is not authored by dependabot"
commit_case "a commit with no authors" '.[0].commits[1].authors = []' "a commit is not authored by dependabot"
commit_case "no commits listed" '.[0].commits = []' "the commit list cannot be verified"
commit_case "a hundred commits, so the list may be cut" '.[0].commits = [range(100) | {committedDate:"2026-12-01T00:00:00Z",authors:[{login:"dependabot[bot]"}]}]' "the commit list cannot be verified"

echo "-- the verified commits on GitHub's record"
verified_case() {
  reset
  apicommits "$2" "$3" "$4"
  run
  check "$1: no claude, no land.sh, no write" "[ \"\$(claude_calls)\" = 0 ] && [ ! -f '$D/land.log' ] && [ \"\$(nwrites)\" = 0 ]"
  check "$1: the reason is logged" "has 'not a verified commit by dependabot[bot]'"
}
verified_case "an unverified commit with a forged bot author" false dependabot[bot] web-flow
verified_case "a verified commit with another author" true agent web-flow
verified_case "a commit committed by another login" true dependabot[bot] agent
reset
echo '[]' >"$D/apicommits.json"
run
check "no commits from the API: skipped" "[ \"\$(claude_calls)\" = 0 ] && has 'the commit list cannot be verified'"
reset
touch "$D/fail.apicommits"
run
check "the commits API failing: exit 1, no claude" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ] && has 'cannot read the commits'"

reset
touch "$D/fail.viewcommits"
run
check "the PR commits read failing: exit 1, no claude" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ] && has 'cannot read the PR commits'"
reset
touch "$D/viewcommits.garbage"
run
check "the PR commits read as not JSON: exit 1, no claude" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ] && has 'cannot read the PR commits'"
reset
run
check "the PR list never asks for commits" "! grep -q 'pr list.*commits' '$D/calls' && grep -q 'pr view 7 -R o/app --json commits' '$D/calls'"

echo "-- an ungrouped Dependabot body"
reset
pr_list o__app $'Bumps [actions/checkout](https://github.com/actions/checkout) from 4.1.1 to 4.1.2.\n<details>\n' "$OLDDATE"
run
check "Bumps [x](url) from A to B. is reviewed" "[ \"\$(claude_calls)\" = 1 ]"
skip_case "an ungrouped major bump" $'Bumps [x](https://e.test/x) from 1.2.3 to 2.0.0.\n' "$OLDDATE" "$SHA" app/dependabot "major bump"

echo "-- land.sh decides the rest"
land_case() {
  reset
  printf '%s\n' "$3" >"$D/land-7.out"
  echo "$2" >"$D/land-7.rc"
  run
  check "$1: no claude" "[ \"\$(claude_calls)\" = 0 ]"
  check "$1: no write" "[ \"\$(nwrites)\" = 0 ]"
  check "$1: exit 0 and the line logged" "[ $RC -eq 0 ] && has '$4'"
}
land_case "a red check" 1 "REFUSED: red: test (failure)" "REFUSED: red: test"
land_case "a pending check" 1 "REFUSED: pending: test" "REFUSED: pending: test"
land_case "a hold tier" 4 "NEEDS-OWNER hold https://github.com/o/app/pull/7: no approvers" "NEEDS-OWNER hold"
land_case "an intent card wanted" 4 "NEEDS-CARD veto https://github.com/o/app/pull/7: no intent card" "NEEDS-CARD veto"
land_case "already ready" 0 "READY $SHA" "READY"
land_case "review cap" 1 "REFUSED: review cap reached (3 BLOCKs: a.md); owner go needed" "review cap reached"
reset
echo 2 >"$D/land-7.rc"
run
check "a land.sh failure fails the run" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ]"
reset
printf 'NEEDS-REVIEW %s\n' "$OTHER" >"$D/land-7.out"
run
check "land.sh reviewing another head than the list: skipped" "[ \"\$(claude_calls)\" = 0 ] && has 'head moved'"

echo "-- reviewer replies that are not a verdict for this head"
bad_reply() {
  reset
  printf '%s' "$2" >"$D/reply"
  run
  check "$1: exit 1" "[ $RC -eq 1 ]"
  check "$1: no verdict file, no review-pass, no write" "[ ! -e '$VFILE' ] && [ ! -f '$D/rp.log' ] && [ \"\$(nwrites)\" = 0 ]"
}
bad_reply "no verdict line" $'Looks fine.\n'
bad_reply "a verdict for another head" $'Review scope: full\nReviewed head: '"$OTHER"$'\nVERDICT: PASS\n'
bad_reply "a delta scope" $'Review scope: delta since '"$OTHER"$'\nReviewed head: '"$SHA"$'\nVERDICT: PASS\n'
bad_reply "a missing head line" $'Review scope: full\nVERDICT: PASS\n'
bad_reply "a pass quoted in the middle" $'VERDICT: PASS\nReview scope: full\nReviewed head: '"$SHA"$'\nmore text\n'
reset
touch "$D/claude.fail"
run
check "claude failing: exit 1, nothing written" "[ $RC -eq 1 ] && [ ! -e '$VFILE' ] && [ \"\$(nwrites)\" = 0 ]"

echo "-- the head moves while the reviewer runs"
reset
printf '%s\n' "$OTHER" >"$D/head2"
run
check "head moved: no label, no merge" "[ \"\$(nwrites)\" = 0 ] && has 'head moved'"
check "head moved: the verdict for the reviewed head stays on disk" "[ -e '$VFILE' ]"

echo "-- the head moves before the review"
reset
printf '%s\n' "$OTHER" >"$D/head1"
run
check "head moved before the review: no claude, no write" "[ \"\$(claude_calls)\" = 0 ] && [ \"\$(nwrites)\" = 0 ] && has 'moved before the review'"

echo "-- a saved verdict file that is not a full verdict for the head"
malformed_verdict() {
  reset
  mkdir -p "$VERDICTS"
  printf '%s' "$2" >"$VFILE"
  run
  check "$1: skipped, no claude, no write, no land.sh with a verdict" "[ $RC -eq 0 ] && [ \"\$(claude_calls)\" = 0 ] && [ \"\$(nwrites)\" = 0 ] && ! grep -q -- '--verdict' '$D/land.log' 2>/dev/null && has 'not a full verdict'"
}
malformed_verdict "a truncated file" $'Looks fine.\nVERDICT: PASS\n'
malformed_verdict "a file for another head" $'Review scope: full\nReviewed head: '"$OTHER"$'\nVERDICT: PASS\n'
malformed_verdict "an empty file" ""

echo "-- landing: only what land.sh printed, only for READY, stop at the first failure"
unlanded() {
  check "$1: exit 0, nothing labelled or merged, the reason logged" "[ $RC -eq 0 ] && [ \"\$(nwrites)\" = 0 ] && has 'not landed'"
}
reset
printf 'REFUSED: red: test (failure)\n' >"$D/land2-7.out"
echo 1 >"$D/land2-7.rc"
run
unlanded "a check that turns red after the review"
check "the PASS verdict stays on disk" "[ -e '$VFILE' ]"
land_ready "$SHA"
run
check "the next run lands from the saved verdict without a new review" "[ \"\$(claude_calls)\" = 1 ] && grep -q 'match-head-commit $SHA' '$D/writes'"
reset
printf 'NEEDS-CARD hold https://github.com/o/app/pull/7: no intent card\n' >"$D/land2-7.out"
echo 4 >"$D/land2-7.rc"
run
unlanded "a PR that needs an owner card"
reset
land_ready "$OTHER"
run
unlanded "READY for another head"
reset
printf 'run: gh pr merge 7 -R o/app --squash --match-head-commit %s\nNEEDS-REVIEW %s\n' "$SHA" "$SHA" >"$D/land2-7.out"
run
unlanded "run lines without a READY last line"
landing_refused() {
  reset
  printf '%b' "$2" >"$D/land2-7.out"
  echo 0 >"$D/land2-7.rc"
  run
  check "$1: exit 1, nothing run, the command named" "[ $RC -eq 1 ] && [ \"\$(nwrites)\" = 0 ] && ! grep -q '^land after' '$D/land.log' && has '$3'"
}
M="gh pr merge 7 -R o/app --squash --match-head-commit $SHA"
landing_refused "an extra flag" "run: gh pr merge 7 -R o/app --squash --admin --match-head-commit $SHA\nREADY $SHA\n" "does not run"
landing_refused "a merge of another PR" "run: gh pr merge 8 -R o/app --squash --match-head-commit $SHA\nREADY $SHA\n" "does not run"
landing_refused "a merge pinned to another head" "run: gh pr merge 7 -R o/app --squash --match-head-commit $OTHER\nREADY $SHA\n" "does not run"
landing_refused "a merge of another repo" "run: gh pr merge 7 -R o/other --squash --match-head-commit $SHA\nREADY $SHA\n" "does not run"
landing_refused "an unknown command" "run: rm -rf /tmp/x\nrun: $M\nREADY $SHA\n" "does not run"
landing_refused "two merges" "run: $M\nrun: $M\nREADY $SHA\n" "2 merge commands"
landing_refused "no merge" "run: gh pr edit 7 -R o/app --add-label REVIEWED\nREADY $SHA\n" "0 merge commands"
reset
printf 'run: gh pr merge 7 -R o/app --match-head-commit %s\nREADY %s\n' "$SHA" "$SHA" >"$D/land2-7.out"
run
check "a merge queue: the unsquashed pinned merge runs as printed" "[ \"\$(writes)\" = 'WRITE pr merge 7 -R o/app --match-head-commit $SHA' ]"
reset
touch "$D/fail.edit"
run
check "the label failing stops the run: no merge, no after" "[ $RC -eq 1 ] && [ \"\$(nwrites)\" = 0 ] && ! grep -q '^land after' '$D/land.log' && has 'stopped: gh pr edit'"
reset
touch "$D/fail.merge"
run
check "the merge failing stops the run: the label ran, no after" "[ $RC -eq 1 ] && [ \"\$(nwrites)\" = 1 ] && grep -q 'pr edit' '$D/writes' && ! grep -q '^land after' '$D/land.log' && has 'stopped: gh pr merge'"
reset
touch "$D/after.fail"
run
check "land.sh after failing: exit 1, label and merge already ran" "[ $RC -eq 1 ] && [ \"\$(nwrites)\" = 2 ] && has 'stopped: bash'"
reset
printf 'run: review-pass o/app 7 %s %s team-deps\nrun: %s\nREADY %s\n' "$SHA" "$VFILE" "$M" "$SHA" >"$D/land2-7.out"
touch "$D/rp.fail"
run
check "a failing review-pass stops the run before the merge" "[ $RC -eq 1 ] && [ \"\$(nwrites)\" = 1 ] && ! grep -q 'pr merge' '$D/writes' && has 'stopped: review-pass'"
reset
printf 'run: review-pass o/app 7 %s %s team-deps\nrun: %s\nREADY %s\n' "$SHA" "$VFILE" "$M" "$SHA" >"$D/land2-7.out"
run
check "a printed review-pass runs before the merge" "[ \"\$(sed -n 1p '$D/writes')\" = 'WRITE review-pass o/app 7 $SHA $VFILE team-deps' ] && grep -q 'pr merge' '$D/writes'"

echo "-- unreadable state fails closed"
reset
pr_list o__app "$BODY_PATCH" "not-a-date"
run
check "an unreadable commit date: skipped, no claude" "[ \"\$(claude_calls)\" = 0 ] && has 'unreadable head commit date'"
reset
TEAM_NOW=yesterday run
check "an unreadable clock: skipped, no claude" "[ \"\$(claude_calls)\" = 0 ] && has 'cannot read the clock'"
reset
echo '{}' >"$D/list-o__app.json"
run
check "an unusable PR list: exit 1, nothing else" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ] && has 'the PR list is unusable'"
reset
touch "$D/fail.view"
run
check "the head unreadable: exit 1, no claude, no review-pass" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ] && [ ! -f '$D/rp.log' ] && has 'cannot read the head'"
reset
printf '%s' "$BLOCK_REPLY" >"$D/reply"
touch "$D/fail.comment"
run
check "a BLOCK comment that fails: exit 1, logged, the head is reviewed again next run" "[ $RC -eq 1 ] && has 'cannot comment the BLOCK' && [ ! -e '$VFILE' ]"
reset
touch "$D/fail.view2"
run
check "the head unreadable after a PASS: exit 1, no review-pass" "[ $RC -eq 1 ] && [ ! -f '$D/rp.log' ] && has 'cannot read the head'"
reset
echo 9 >"$D/land-7.rc"
run
check "an unknown land.sh exit: exit 1" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ]"

echo "-- diff problems"
reset
head -c 400000 /dev/zero | tr '\0' 'a' >"$D/diff-o__app"
run
check "a diff over the size limit: skipped, no claude" "[ \"\$(claude_calls)\" = 0 ] && has 'diff is too large'"
reset
touch "$D/fail.diff"
run
check "an unreadable diff: exit 1, no claude" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ]"

echo "-- dry run"
reset
run --dry-run
check "dry run: exit 0 and says what it would do" "[ $RC -eq 0 ] && has 'would review o/app#7'"
check "dry run: no claude, no verdict file, no label or merge, no gh write" "[ \"\$(claude_calls)\" = 0 ] && [ ! -e '$VFILE' ] && [ ! -f '$D/rp.log' ] && [ \"\$(nwrites)\" = 0 ]"

reset
printf '%s' "$PASS_REPLY" >"$D/reply"
run
: >"$D/writes"
rm -f "$D/land.log"
run --dry-run
check "dry run with a saved PASS: prints the commands it would run and runs none" "[ $RC -eq 0 ] && has 'would run: gh pr edit 7 -R o/app --add-label REVIEWED' && has 'would run: gh pr merge 7 -R o/app --squash --match-head-commit $SHA' && [ \"\$(nwrites)\" = 0 ] && ! grep -q '^land after' '$D/land.log'"

echo "-- scope and config"
reset
printf '[{"fullName":"o/app","isArchived":false},{"fullName":"o/old","isArchived":true},{"fullName":"nathan-iel-tran/do-no-work","isArchived":false}]\n' >"$D/search-o.json"
run
check "archived and engine repos are not listed" "! grep -q 'pr list -R o/old' '$D/calls' && ! grep -q 'pr list -R nathan-iel-tran/do-no-work' '$D/calls' && grep -q 'pr list -R o/app' '$D/calls'"
reset
touch "$D/fail.search-o"
run
check "a failed topic search: exit 1" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ]"
reset
touch "$D/fail.list"
run
check "a failed PR list: exit 1, no claude" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ]"
reset
printf 'not json' >"$TEAM_CONFIG_DIR/config.json"
run
check "invalid config JSON: exit 2, no gh call" "[ $RC -eq 2 ] && [ ! -f '$D/calls' ] && has 'invalid JSON'"
reset
printf '[{"fullName":"o/app","isArchived":false},{"fullName":"o/other","isArchived":false}]\n' >"$D/search-o.json"
printf '{"owners":["o"],"allow_repos":["o/app"],"label_actors":["bot"],"engine_repo":"nathan-iel-tran/do-no-work","allow_topic":"claude-team"}\n' >"$TEAM_CONFIG_DIR/config.json"
run
check "allow_repos narrows the scope" "grep -q 'pr list -R o/app' '$D/calls' && ! grep -q 'pr list -R o/other' '$D/calls'"
reset
printf '{"owners":["o"],"allow_repos":["o/*"],"label_actors":["bot"],"engine_repo":"nathan-iel-tran/do-no-work"}\n' >"$TEAM_CONFIG_DIR/config.json"
run
check "no allow_topic: exit 2, no repo listed" "[ $RC -eq 2 ] && ! grep -q 'pr list' '$D/calls'"
reset
TEAM_LAND_SH="$TMP/nowhere.sh" run
check "no land.sh: exit 2, no gh call" "[ $RC -eq 2 ] && [ ! -f '$D/calls' ]"
reset
echo '{"not":"a list"}' >"$D/search-o.json"
run
check "an unusable topic search answer: exit 1, nothing reviewed" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ]"
reset
pr_list o__app "$BODY_PATCH" "$OLDDATE" not-a-sha
run
check "a head that is not a sha: exit 1, no claude" "[ $RC -eq 1 ] && [ \"\$(claude_calls)\" = 0 ] && has 'no head sha'"
reset
rm -f "$TEAM_CONFIG_DIR/config.json"
run
check "no config.json: exit 2" "[ $RC -eq 2 ]"
reset
run --bogus
check "unknown flag: exit 2" "[ $RC -eq 2 ]"
run --help
check "--help: exit 0 with usage" "[ $RC -eq 0 ] && has 'Usage: team-deps'"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAND="$REPO/claude/skills/land/land.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME" "$tmp/bin" "$tmp/fake"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
SHA=0123456789abcdef0123456789abcdef01234567
OLD=fedcba9876543210fedcba9876543210fedcba98

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >> "$FAKE_DIR/calls"
case "$1 $2" in
  "pr view")
    [ -f "$FAKE_DIR/view.fail" ] && { echo "HTTP 502" >&2; exit 1; }
    case "$*" in *mergeCommit*) echo 'aaaabbbbccccddddeeeeffff0000111122223333' ;; *) cat "$FAKE_DIR/view.json" ;; esac
    exit 0 ;;
  "pr edit"|"pr merge"|"pr comment") echo "WRITE $*" >> "$FAKE_DIR/writes"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) [ -f "$FAKE_DIR/graphql.fail" ] && exit 1; cat "$FAKE_DIR/mq.json" ;;
  *pulls/*/files*) [ -f "$FAKE_DIR/files.fail" ] && exit 1; cat "$FAKE_DIR/files.json" ;;
  *compare/*)
    [ -f "$FAKE_DIR/compare.fail" ] && exit 1
    printf '{"merge_base_commit":{"sha":"%s"}}\n' "$(cat "$FAKE_DIR/mb")" ;;
  *contents/.github/workflows/*)
    f="$FAKE_DIR/wf/${2##*\?ref=}/$(basename "${2%%\?*}")"
    [ -f "$f" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$f" ;;
  *issues/*/events*) [ -f "$FAKE_DIR/events.fail" ] && exit 1; cat "$FAKE_DIR/events.json" ;;
  *contents/.github/review-policy.json*)
    [ -f "$FAKE_DIR/policy.500" ] && { echo "gh: Server Error (HTTP 500)" >&2; exit 1; }
    ref=${2##*\?ref=}
    [ -f "$FAKE_DIR/policy-$ref.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/policy-$ref.json" ;;
  *) echo "WRITE $*" >> "$FAKE_DIR/writes"; exit 1 ;;
esac
GH
cat > "$tmp/bin/pr-wait-merged" <<'W'
#!/bin/bash
echo "pr-wait-merged $*" >> "$FAKE_DIR/calls"
code=$(cat "$FAKE_DIR/wait.code" 2>/dev/null || echo 0)
[ "$code" = 0 ] && echo "pr-wait-merged: $1#$2 merged" || echo "pr-wait-merged: $1#$2 was dequeued and is still open (not merged)" >&2
exit "$code"
W
cat > "$tmp/bin/dnw-apply" <<'A'
#!/bin/bash
echo "dnw-apply $*" >> "$FAKE_DIR/calls"
echo "fast-forwarded"
echo "dnw-doctor: 41 ok, 0 fail"
exit "$(cat "$FAKE_DIR/apply.code" 2>/dev/null || echo 0)"
A
chmod +x "$tmp/bin/gh" "$tmp/bin/pr-wait-merged" "$tmp/bin/dnw-apply"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
hasnt() { case "$OUT" in *"$2"*) bad "$1" "unexpected '$2' in: $OUT" ;; *) ok "$1" ;; esac; }
last() { [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "$2" ] && ok "$1" || bad "$1" "last line '$(printf '%s\n' "$OUT" | tail -n 1)', want '$2'"; }
code() { [ "$RC" = "$2" ] && ok "$1" || bad "$1" "exit $RC, want $2"; }

GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"},{"__typename":"StatusContext","context":"independent-review","state":"SUCCESS"}]'

view() {
  jq -n --arg sha "$SHA" --argjson labels "$1" --argjson checks "${2:-$GREEN}" --arg ms "${3:-CLEAN}" \
    --arg br "${4:-feat-1-thing}" --argjson draft "${5:-false}" --arg st "${6:-OPEN}" \
    --argjson cf "$(jq length "$FAKE_DIR/files.json" 2>/dev/null || echo 1)" \
    '{number:7,url:"https://github.com/o/r/pull/7",state:$st,isDraft:$draft,headRefOid:$sha,headRefName:$br,baseRefName:"main",mergeStateStatus:$ms,labels:($labels|map({name:.})),statusCheckRollup:$checks,changedFiles:$cf}' > "$FAKE_DIR/view.json"
}
changed_files() { jq --argjson n "$1" '.changedFiles = $n' "$FAKE_DIR/view.json" > "$FAKE_DIR/view.tmp" && mv "$FAKE_DIR/view.tmp" "$FAKE_DIR/view.json"; }
files() { jq -n --argjson f "$1" '$f' > "$FAKE_DIR/files.json"; changed_files "$(jq length "$FAKE_DIR/files.json")"; }
reset() {
  rm -f "$FAKE_DIR"/*
  view '["REVIEWED"]'
  files '[{"filename":"docs/app.md"}]'
  echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}}]' > "$FAKE_DIR/events.json"
  echo '{"data":{"repository":{"mergeQueue":null}}}' > "$FAKE_DIR/mq.json"
}
verdict() { printf 'Looks fine.\n%s\nReviewed head: %s\nVERDICT: %s\n' "${3-Review scope: full}" "$1" "$2" > "$tmp/verdict.md"; }
run() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }

reset
run check o/r 7
code "CI REVIEWED: ready" 0
last "CI REVIEWED: last line" "READY $SHA"
has "CI REVIEWED: pinned squash merge" "gh pr merge 7 -R o/r --squash --match-head-commit $SHA"
has "CI REVIEWED: after step" "land.sh after o/r 7"
hasnt "CI REVIEWED: no label step" "--add-label"
[ ! -e "$FAKE_DIR/writes" ] && ok "check writes nothing" || bad "check writes nothing" "$(cat "$FAKE_DIR/writes")"

reset
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
run check o/r 7
code "no CI label, no verdict: needs review" 3
last "needs review line" "NEEDS-REVIEW $SHA"

verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "verdict PASS on head: ready" 0
has "label step" "gh pr edit 7 -R o/r --add-label REVIEWED"
has "merge after label" "--match-head-commit $SHA"
hasnt "other repo: no review-pass" "review-pass"
label_line=$(printf '%s\n' "$OUT" | grep -n -- '--add-label' | cut -d: -f1)
merge_line=$(printf '%s\n' "$OUT" | grep -n -- 'gh pr merge' | cut -d: -f1)
[ "$label_line" -lt "$merge_line" ] && ok "label line before merge line" || bad "label order" "$OUT"
printf '%s\n' "$OUT" | grep -- 'gh pr merge' | grep -q -- '--add-label' && bad "label and merge separate" "$OUT" || ok "label and merge on separate lines"

verdict "$OLD" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "verdict for old head: refused" 1
has "old head reason" "another head"

verdict "$SHA" BLOCK
run check o/r 7 --verdict "$tmp/verdict.md"
code "verdict BLOCK: refused" 1
has "BLOCK reason" "VERDICT: BLOCK"

reset
view '["needs-human"]'
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md"
code "delta verdict PASS on the current head: refused" 1
has "delta verdict reason names the scope" "not Review scope: full"
hasnt "delta verdict is never READY" "READY"

printf 'Looks fine.\nReviewed head: %s\nVERDICT: PASS\n' "$SHA" > "$tmp/noscope.md"
run check o/r 7 --verdict "$tmp/noscope.md"
code "verdict with no scope line: refused" 1
has "missing scope reason" "scope is 'missing'"

for bad in 'Review scope: full (delta)' ' Review scope: full' 'review scope: full' 'Review scope: partial'; do
  verdict "$SHA" PASS "$bad"
  run check o/r 7 --verdict "$tmp/verdict.md"
  code "scope line '$bad': refused" 1
done

printf 'Review scope: full\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" "$SHA" > "$tmp/verdict.md"
run check o/r 7 --verdict "$tmp/verdict.md"
code "the last scope line wins: delta last is refused" 1

verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "full verdict PASS on the current head: ready" 0
has "full verdict ready line" "READY $SHA"

reset
view '["REVIEWED"]' '[{"name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE"}]'
run check o/r 7
code "red check: refused" 1
has "red check named" "red: test"

reset
view '["REVIEWED"]' '[{"name":"test","workflowName":"CI","status":"IN_PROGRESS","conclusion":""}]'
run check o/r 7
code "pending check: refused" 1
has "pending named" "pending: test"

reset
view '["REVIEWED"]' '[{"name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"CANCELLED"},{"name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'
run check o/r 7
code "cancelled superseded by green: ready" 0

row() { printf '{"name":"%s","workflowName":"%s","status":"COMPLETED","conclusion":"%s","detailsUrl":"https://github.com/o/r/actions/runs/%s/job/9"}' "$1" "$2" "$3" "$4"; }

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-analyze' claude-review CANCELLED 100),$(row 'claude-review / second-analyze (b1, 13)' claude-review SUCCESS 200)]"
run check o/r 7
code "cancelled bare matrix job, newer run of the workflow: ready" 0
hasnt "superseded matrix row not red" "red:"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 100),$(row 'claude-review / second-check' claude-review SKIPPED 200)]"
run check o/r 7
code "cancelled job, newer run skipped it: ready" 0

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 200),$(row 'other' claude-review SUCCESS 200)]"
run check o/r 7
code "cancelled row, no newer run of its workflow: refused" 1
has "cancelled without newer run red" "red: claude-review / second-check (cancelled)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 100),$(row 'test' CI SUCCESS 200)]"
run check o/r 7
code "cancelled row, only another workflow is newer: refused" 1
has "other workflow newer stays red" "red: claude-review / second-check (cancelled)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review CANCELLED 100),$(row 'claude-review / first' claude-review FAILURE 200)]"
run check o/r 7
code "newer run of the workflow has a failure: refused" 1
has "newer run failure red" "red: claude-review / first (failure)"
hasnt "superseded row not named" "second-check"

reset
view '["REVIEWED"]' "[$(row lint '' CANCELLED 100),$(row other '' SUCCESS 200)]"
run check o/r 7
code "cancelled row with no workflow name: refused" 1
has "no workflow name stays red" "red: lint (cancelled)"

reset
view '["REVIEWED"]' '[{"name":"claude-review / second-check","workflowName":"claude-review","status":"COMPLETED","conclusion":"CANCELLED","detailsUrl":"https://github.com/o/r/runs/5"},{"name":"x","workflowName":"claude-review","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/actions/runs/200/job/9"}]'
run check o/r 7
code "cancelled row without a run id: refused" 1
has "no run id stays red" "red: claude-review / second-check (cancelled)"

reset
view '["REVIEWED"]' '[]'
run check o/r 7
code "no checks: refused" 1
has "no checks reason" "no checks"

for st in CLOSED MERGED; do
  reset
  view '["REVIEWED"]' "$GREEN" CLEAN feat-1-thing false "$st"
  run check o/r 7
  code "PR $st: refused" 1
  has "PR $st reason" "PR is $st"
done

reset
view '["REVIEWED"]' '[{"__typename":"StatusContext","context":"ci/legacy","state":"FAILURE"}]'
run check o/r 7
code "failing status context: refused" 1
has "failing status context named" "red: ci/legacy"

reset
view '["REVIEWED"]' '[{"__typename":"StatusContext","context":"ci/legacy","state":"PENDING"}]'
run check o/r 7
code "pending status context: refused" 1
has "pending status context named" "pending: ci/legacy"

reset
view '["needs-human"]'
run check o/r 7 --verdict "$tmp/no-such-verdict.md"
code "missing verdict file: refused" 1
has "missing verdict reason" "cannot read verdict file"
printf 'Looks fine.\nReview scope: full\nVERDICT: PASS\n' > "$tmp/nohead.md"
run check o/r 7 --verdict "$tmp/nohead.md"
code "verdict without Reviewed head: refused" 1
has "no head reason" "another head (none)"

reset
view '["REVIEWED"]' "$GREEN" CLEAN feat-1-thing true
run check o/r 7
code "draft: refused" 1

reset
view '["REVIEWED"]' "$GREEN" BLOCKED
run check o/r 7
code "BLOCKED merge state: refused" 1
has "blocked reason" "BLOCKED"

reset
files '[{"filename":"docs/a.md"},{"filename":".github/workflows/ci.yml"}]'
run check o/r 7
code "one file off the allowlist: owner merge" 4
has "owner merge link" "OWNER-MERGE https://github.com/o/r/pull/7: owner merge"
has "workflow without a patch named" "workflow .github/workflows/ci.yml"

reset
files '[{"filename":"docs/x.md","previous_filename":"claude/hooks/autonomy-gate.sh"}]'
run check o/r 7
code "renamed-from path off the allowlist: owner merge" 4

while read -r want p; do
  reset
  files "[{\"filename\":\"$p\"}]"
  run check o/r 7
  code "path table: $p" "$want"
done <<'TABLE'
4 merge-gate.py
4 merge_gate.sh
4 bin/merge-gate
4 bin/review-pass.sh
4 push_guard.py
4 hooks/pre-push
4 .hooks/x
4 settings.json
4 .github/workflows/x.yml
4 sandbox/x
4 pkg/claude/hooks/x
4 src/app.sh
4 docs.md
4 pkg/docs/x.md
4 .docs/x
4 .tests/x
4 .openspec/x
4 .claude/skills/x
4 .claude/agents/x.md
4 claude/skills/land/SKILL.md
0 claude/skills/other/SKILL.md
0 claude/agents/eng.md
0 docs/x.md
0 changelog.d/feat-1.md
0 openspec/changes/x/proposal.md
0 tests/x_test.sh
0 CHANGELOG.md
0 README.md
0 TODO.md
0 PLAN.md
TABLE

for key in filename previous_filename; do
  reset
  echo '{"owner_only":["docs/secret/*/key.md"]}' > "$FAKE_DIR/policy-main.json"
  files "[{\"filename\":\"docs/ok.md\",\"$key\":\"docs/secret/a\\ndocs/b/key.md\"}]"
  run check o/r 7
  code "newline in $key: owner merge" 4
  has "newline in $key: reason" "a file name contains a newline"
done

reset
changed_files 5
run check o/r 7
code "listed files fewer than changedFiles: owner merge" 4
has "file count reason" "files listed"

reset
files "$(jq -n '[range(3000) | {filename: "docs/f\(.).md"}]')"
run check o/r 7
code "file list at the 3000 cap: owner merge" 4

reset
view '["REVIEWED"]' "$GREEN" CLEAN role-designer
run check o/r 7
code "mechanic role branch: owner merge" 4

reset
echo '{"land_allow":["src/**"],"owner_only":["src/Secret/**","**/vault.sh"],"owner_only_branches":["special-*"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"src/app.sh"}]'
run check o/r 7
code "land_allow from the base branch: ready" 0
grep -q 'review-policy.json?ref=main' "$FAKE_DIR/calls" && ok "policy read from base" || bad "policy read from base" "$(cat "$FAKE_DIR/calls")"
files '[{"filename":"src/secret/run.sh"}]'
run check o/r 7
code "owner_only beats land_allow" 4
files '[{"filename":"vault.sh"}]'
run check o/r 7
code "owner_only **/ glob matches a root file" 4
files '[{"filename":"src/app.sh"}]'
view '["REVIEWED"]' "$GREEN" CLEAN special-x
run check o/r 7
code "repo policy branch: owner merge" 4

reset
jq '.baseRefName = "release/v1+x#2"' "$FAKE_DIR/view.json" > "$FAKE_DIR/view.tmp" && mv "$FAKE_DIR/view.tmp" "$FAKE_DIR/view.json"
echo '{"owner_only":["docs/security/**"]}' > "$FAKE_DIR/policy-release%2Fv1%2Bx%232.json"
files '[{"filename":"docs/security/x.md"}]'
run check o/r 7
code "base branch with / + #: ref encoded, owner_only applies" 4

reset
echo '{"owner_only":["/docs/security/**"],"land_allow":["/src/**"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"docs/security/x.md"}]'
run check o/r 7
code "owner_only with a leading /: owner merge" 4
files '[{"filename":"src/app.sh"}]'
run check o/r 7
code "land_allow with a leading /: ready" 0

reset
echo '{"owner_only":["!docs/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "policy ! entry: owner merge" 4

for p in '{"land_allow":["!docs/**"]}' '{"owner_only_branches":["!main"]}'; do
  reset
  echo "$p" > "$FAKE_DIR/policy-main.json"
  run check o/r 7
  code "policy ! entry $p: owner merge" 4
done

reset
echo '{"owner_only":[".docs/**"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"docs/x.md"}]'
run check o/r 7
code "owner_only dot stripped: .docs/** covers docs/x.md" 4

for api in files events graphql; do
  reset
  touch "$FAKE_DIR/$api.fail"
  run check o/r 7
  code "$api API failure: exit 2" 2
  hasnt "$api API failure: never READY" "READY"
done

reset
view '["REVIEWED","Needs-Human"]'
run check o/r 7
code "Needs-Human in any case with CI REVIEWED: needs review" 3

reset
view '["needs-human"]'
printf 'Looks fine.\nReview scope: full\nReviewed head: %s\n' "$SHA" > "$tmp/noverdict.md"
run check o/r 7 --verdict "$tmp/noverdict.md"
code "verdict file with no VERDICT line: refused" 1
has "no VERDICT reason" "'missing', not VERDICT: PASS"

reset
files '[]'
run check o/r 7
code "no files listed (changedFiles 0): owner merge" 4

reset
view '["REVIEWED","needs-human"]'
run check nathan-iel-tran/do-no-work 7
code "needs-human with CI REVIEWED still needs a verdict" 3
verdict "$SHA" PASS
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/verdict.md"
has "needs-human with CI REVIEWED: review-pass printed" "review-pass nathan-iel-tran/do-no-work 7 $SHA"
hasnt "needs-human with REVIEWED on: no label step" "--add-label"

reset
echo '{"land_allow":["src/**"]}' > "$FAKE_DIR/policy-feat-1-thing.json"
files '[{"filename":"src/app.sh"}]'
run check o/r 7
code "land_allow only on the PR head: owner merge" 4

reset
echo 'not json' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "unreadable policy: refused" 1

reset
touch "$FAKE_DIR/policy.500"
run check o/r 7
code "policy server error: refused, not treated as missing" 1

reset
echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"mergify[bot]","type":"Bot"}}]' > "$FAKE_DIR/events.json"
run check o/r 7
code "REVIEWED by another bot: needs review" 3

reset
echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}},{"event":"unlabeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}},{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"me","type":"User"}}]' > "$FAKE_DIR/events.json"
run check o/r 7
code "CI label removed, then hand-added: needs review" 3

for ms in BEHIND HAS_HOOKS; do
  reset
  view '["REVIEWED"]' "$GREEN" "$ms"
  run check o/r 7
  code "merge state $ms: ready" 0
done

reset
touch "$FAKE_DIR/view.fail"
run check o/r 7
code "pr view failure: exit 2" 2

reset
echo '{"data":{"repository":{"mergeQueue":{"id":"MQ_1"}}}}' > "$FAKE_DIR/mq.json"
run check o/r 7
has "merge queue: no squash" "gh pr merge 7 -R o/r --match-head-commit $SHA"
hasnt "merge queue: squash absent" "--squash"

reset
view '["needs-human"]'
echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"me","type":"User"}}]' > "$FAKE_DIR/events.json"
verdict "$SHA" PASS
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/verdict.md"
code "dnw needs-human with verdict: ready" 0
has "dnw needs-human: review-pass" "review-pass nathan-iel-tran/do-no-work 7 $SHA $tmp/verdict.md"
hasnt "hand REVIEWED does not count as CI" "NEEDS-REVIEW"

mkdir -p "$tmp/my dir"
cp "$tmp/verdict.md" "$tmp/my dir/v.md"
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/my dir/v.md"
has "verdict path with a space is quoted" "review-pass nathan-iel-tran/do-no-work 7 $SHA $tmp/my\\ dir/v.md"

run check acme/do-no-work 7 --verdict "$tmp/verdict.md"
hasnt "fork named do-no-work: no review-pass" "review-pass"

reset
run check o/r 7x
code "bad pr number: usage" 2
run check o/r 7 --verdict
code "verdict flag without file: usage" 2

reset
run after nathan-iel-tran/do-no-work 7
code "after: merged and applied" 0
has "after: merge sha" "MERGED aaaabbbbccccddddeeeeffff0000111122223333"
last "after: dnw-apply last line" "dnw-apply: dnw-doctor: 41 ok, 0 fail"

reset
run after Nathan-Iel-Tran/Do-No-Work 7
has "repo name matched without case" "dnw-apply: dnw-doctor"

reset
run after acme/do-no-work 7
code "after other repo" 0
grep -q dnw-apply "$FAKE_DIR/calls" && bad "after other repo: no dnw-apply" "$(cat "$FAKE_DIR/calls")" || ok "after other repo: no dnw-apply"

reset
echo 1 > "$FAKE_DIR/wait.code"
run after nathan-iel-tran/do-no-work 7
code "after dequeued: exit 1" 1
has "after dequeued: NOT-MERGED" "NOT-MERGED"
grep -q dnw-apply "$FAKE_DIR/calls" && bad "dequeued: no dnw-apply" "ran" || ok "dequeued: no dnw-apply"

reset
echo 2 > "$FAKE_DIR/wait.code"
run after o/r 7
code "after timeout: exit 2" 2
has "after timeout: WAIT-FAILED, not NOT-MERGED" "WAIT-FAILED"

reset
echo 1 > "$FAKE_DIR/apply.code"
run after nathan-iel-tran/do-no-work 7
code "dnw-apply failure: its exit status" 1
has "dnw-apply failure: last line shown" "dnw-apply: dnw-doctor: 41 ok, 0 fail"

echo '{"land_allow":["src/**"],"owner_only":["src/vault/**","tests/e2e/secret_test.go"],"human_floor":["bin/pr-size","deploy/**"],"audit_checks":["govulncheck"]}' > "$tmp/classes.json"
EXPECT_CLASSES='guard claude/hooks/push_guard_test.sh
guard .githooks/pre-push
guard bin/pr-size
guard deploy/run.sh
guard claude/skills/land/land.sh
guard .github/workflows/review.yml
guard pkg/claude/settings.json
guard .github/CODEOWNERS
guard src/push-guard.py
test tests/x_test.sh
test src/app.test.ts
test pkg/__tests__/a.ts
test tests/e2e/secret_test.go
test internal/testdata/x.json
test conftest.py
test tests/auth/login_test.go
test Src/Spec/a.rb
sensitive src/lib/auth.ts
sensitive src/vault/x.go
sensitive ci/runner-compose.yml
sensitive .env
sensitive config/credentials.json
sensitive svc/launchd/x
sensitive com.x.plist
lockfile uv.lock
lockfile web/package-lock.json
lockfile svc/go.sum
lockfile Cargo.lock
workflow .github/workflows/ci.yml
workflow .github/workflows/Build.YAML
allow src/app.sh
allow src/my_test.d/app.go
allow docs/x.md
allow CHANGELOG.md
other .github/workflows/sub/x.yml
other Makefile
other hooks/pre-push'
paths=$(printf '%s\n' "$EXPECT_CLASSES" | cut -d' ' -f2-)
reset
RC=0; OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/classes.json" $paths 2>&1)" || RC=$?
code "classify: exit" 0
[ "$OUT" = "$EXPECT_CLASSES" ] && ok "classify: every class" || bad "classify" "$(diff <(printf '%s\n' "$EXPECT_CLASSES") <(printf '%s\n' "$OUT"))"
[ ! -s "$FAKE_DIR/calls" ] && ok "classify makes no gh call" || bad "classify makes no gh call" "$(cat "$FAKE_DIR/calls")"
echo '{}' > "$tmp/emptypolicy.json"
floor_paths=$(jq -r '.human_floor[] | gsub("\\*+"; "x")' "$REPO/scripts/claude-review-lib/default-policy.json")
OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/emptypolicy.json" $floor_paths)"
[ -z "$(printf '%s\n' "$OUT" | grep -v '^guard ')" ] && ok "every default human_floor path is a guard path" || bad "default human_floor is guard" "$OUT"
echo '{"audit_checks":"x"}' > "$tmp/badpolicy.json"
run classify "$tmp/badpolicy.json" a
code "classify: a bad policy shape is refused" 2
run classify "$tmp/none.json" a
code "classify: a missing policy file is refused" 2

AUDIT='{"name":"govulncheck","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}'
with_check() { jq -c --argjson c "$1" '. + [$c]' <<<"$GREEN"; }
lock_pr() {
  reset
  files '[{"filename":"svc/go.sum"}]'
  view '["REVIEWED"]' "$1"
  [ -z "${2:-}" ] || echo "$2" > "$FAKE_DIR/policy-main.json"
  run check o/r 7
}
lock_pr "$GREEN"
code "lockfile without an audit check: owner merge" 4
lock_pr "$(with_check "$AUDIT")"
code "lockfile with a default-regex audit check named govulncheck: ready" 0
lock_pr "$(with_check "$AUDIT")" '{"audit_checks":["govulncheck"]}'
code "lockfile with the named audit check: ready" 0
lock_pr "$(with_check '{"name":"dependency-review","status":"COMPLETED","conclusion":"SUCCESS"}')"
code "lockfile with a default-regex audit check: ready" 0
lock_pr "$(with_check '{"name":"osv-scan","status":"COMPLETED","conclusion":"SKIPPED"}')"
code "lockfile with a skipped audit: owner merge" 4
lock_pr "$(with_check '{"name":"audit","status":"COMPLETED","conclusion":"SUCCESS"}')" '{"audit_checks":["govulncheck"]}'
code "audit_checks replaces the default regex: owner merge" 4
lock_pr "$(with_check '{"context":"vuln-scan","state":"SUCCESS"}')"
code "lockfile with a successful audit status context: ready" 0
for p in '{"audit_checks":"x"}' '{"audit_checks":[1]}' '{"first_party_owners":"x"}' '{"human_floor":[null]}'; do
  lock_pr "$GREEN" "$p"
  code "policy shape $p: refused" 1
done

reset
files '[{"filename":"claude/hooks/push_guard_test.sh"}]'
echo '{"land_allow":["claude/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a test inside a guard path: owner merge" 4
files '[{"filename":"bin/pr-size"}]'
echo '{"land_allow":["bin/**"],"human_floor":["bin/pr-size"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a human_floor path: owner merge" 4
files '[{"filename":"tests/test_deploy_auth.py"}]'
echo '{"owner_only":["tests/test_deploy_auth.py"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "an owner_only test: ready" 0
files '[{"filename":"src/lib/auth.ts"}]'
echo '{"land_allow":["src/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "auth source: owner merge" 4
files '[{"filename":"src/app.test.ts"}]'
run check o/r 7
code "a test file outside the allowlist: ready" 0
files '[{"filename":"docs/x.md","previous_filename":"claude/hooks/x_test.sh"}]'
run check o/r 7
code "a test renamed out of a guard path: owner merge" 4

MB=cccccccccccccccccccccccccccccccccccccccc
PIN=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
WF="name: ci
on:
  push:
permissions:
  contents: read
jobs:
  build:
    runs-on: ubuntu-latest
    steps:
      - uses: actions/checkout@$PIN
      - run: make test"
wf_with() { printf '%s' "${WF/      - run: make test/$1
      - run: make test}"; }
wfpr() {
  local st=$1 head=$2 base=${3-$WF} patch adds dels
  reset
  mkdir -p "$FAKE_DIR/wf/$MB" "$FAKE_DIR/wf/$SHA"
  printf '%s\n' "$head" > "$FAKE_DIR/wf/$SHA/ci.yml"
  echo "$MB" > "$FAKE_DIR/mb"
  [ "$st" = added ] && base=""
  [ "$st" = added ] || printf '%s\n' "$base" > "$FAKE_DIR/wf/$MB/ci.yml"
  if [ "$st" = added ]; then : > "$tmp/b"; else printf '%s\n' "$base" > "$tmp/b"; fi
  patch=$(diff -U3 "$tmp/b" "$FAKE_DIR/wf/$SHA/ci.yml" | tail -n +3)
  adds=$(printf '%s\n' "$patch" | grep -c '^+')
  dels=$(printf '%s\n' "$patch" | grep -c '^-')
  files "$(jq -n --arg p "$patch" --arg s "$st" --argjson a "$adds" --argjson d "$dels" '[{filename:".github/workflows/ci.yml",status:$s,additions:$a,deletions:$d,patch:$p}]')"
}
wf_case() {
  wfpr modified "$2"
  run check o/r 7
  code "workflow $1" "$3"
  if [ "$3" = 0 ]; then last "workflow $1: last line" "READY $SHA"; else has "workflow $1: named" "workflow .github/workflows/ci.yml"; fi
}
wf_case "cache step only" "$(wf_with "      - uses: actions/cache@$PIN")" 0
wf_case "run step added" "$(wf_with "      - run: make lint")" 0
wf_case "permissions value change" "${WF/contents: read/contents: write}" 4
wf_case "secrets reference" "$(wf_with '      - run: echo ${{ secrets.TOKEN }}')" 4
wf_case "runs-on change" "${WF/ubuntu-latest/macos-latest}" 4
wf_case "pull_request_target trigger" "${WF/  push:/  pull_request_target:}" 4
wf_case "unpinned action" "$(wf_with "      - uses: actions/setup-node@v4")" 4
wf_case "third-party action" "$(wf_with "      - uses: evil/x@$PIN")" 4
wf_case "anchor" "$(wf_with "      - run: &x make")" 4

wfpr modified "$(wf_with "      - run: make lint")"
files "$(jq '.[0].status = "renamed" | .[0].previous_filename = ".github/workflows/old.yml"' "$FAKE_DIR/files.json")"
run check o/r 7
code "renamed workflow: owner merge" 4
wfpr modified "$(wf_with "      - run: make lint")"
files "$(jq '.[0].status = "removed"' "$FAKE_DIR/files.json")"
run check o/r 7
code "removed workflow: owner merge" 4
wfpr modified "$(wf_with "      - run: make lint")"
files '[{"filename":"docs/a.md","previous_filename":".github/workflows/old.yml"}]'
run check o/r 7
code "workflow renamed out of the workflows folder: owner merge" 4
wfpr added "name: new
on:
  push:"
run check o/r 7
code "a new workflow of added lines only: ready" 0
wfpr added "name: new
jobs:
  a:
    runs-on: x"
run check o/r 7
code "a new workflow with runs-on: owner merge" 4

wfpr modified "$(wf_with "      - run: make lint")"
files "$(jq 'del(.[0].patch)' "$FAKE_DIR/files.json")"
run check o/r 7
code "workflow with no patch: owner merge" 4
wfpr modified "$(wf_with "      - run: make lint")"
rm "$FAKE_DIR/wf/$MB/ci.yml"
run check o/r 7
code "unreadable base content: owner merge" 4
has "unreadable base names the file" "workflow .github/workflows/ci.yml"
wfpr modified "$(wf_with "      - run: make lint")"
rm "$FAKE_DIR/wf/$SHA/ci.yml"
run check o/r 7
code "unreadable head content: owner merge" 4
wfpr modified "$(wf_with "      - run: make lint")"
touch "$FAKE_DIR/compare.fail"
run check o/r 7
code "compare failure: owner merge" 4
wfpr modified "$(wf_with "      - run: make lint")"
RC=0; OUT="$(LAND_PYTHON=no-such-python3 bash "$LAND" check o/r 7 2>&1)" || RC=$?
code "python3 missing: owner merge" 4
has "python3 missing is named" "workflow .github/workflows/ci.yml"
wfpr modified "$(wf_with "      - run: make lint")"
files "$(jq '. + [{"filename":"docs/a.md"}]' "$FAKE_DIR/files.json")"
run check o/r 7
code "workflow plus a doc: ready" 0

OUT="$(tr -s '\n ' '  ' <"$REPO/claude/skills/land/SKILL.md")"
skill_says() { grep -qE -- "$2" <<<"$OUT" && ok "$1" || bad "$1" "SKILL.md lacks /$2/"; }
skill_says "skill: a round after a BLOCK is a re-review" 're-review is the next round after a BLOCK on an earlier head'
skill_says "skill: the re-review is spawned on Sonnet" 'Spawn it with .model: sonnet.'
skill_says "skill: the first and final full-diff reviews take no model, so they run on the card's Opus" 'first and the final full-diff reviews take no .model., so they run on the card.s Opus'
skill_says "skill: the re-review gets the last head, delta, full diff and earlier findings" 'last reviewed head.*delta since that head.*full diff file for context.*each earlier finding verbatim'
skill_says "skill: a re-review PASS clears its round only and is never the merge verdict" 're-review PASS clears that round only and is never passed to .land.sh check --verdict.'
skill_says "skill: the merge verdict is a fresh full-diff review of the final head without re-review inputs" 'fresh reviewer, with no .model. so it runs on the card.s Opus, for a full-diff review of the final head, with no Re-review inputs.*Only that verdict is the merge verdict'
skill_says "skill: a first review still gets a fresh reviewer" 'Spawn one fresh .reviewer. agent, never one that reviewed an earlier round'
skill_says "skill: the reviewer prompt asks for the three closing lines" 'three lines `Review scope: full`.*`Reviewed head: <full sha>`.*`VERDICT: PASS` or `VERDICT: BLOCK`'
skill_says "skill: land.sh refuses a verdict that is not a full review" 'land.sh. checks the head and the scope'

exit $fail

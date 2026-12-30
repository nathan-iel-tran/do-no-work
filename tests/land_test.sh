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
[ -f "$FAKE_DIR/hint" ] && echo "hint: if you need to wait for this pull request, use gh event listen" >&2
[ -f "$FAKE_DIR/gh.fail" ] && { echo "gh: boom (HTTP 500)" >&2; exit 1; }
case "$1 $2" in
  "pr view")
    [ -f "$FAKE_DIR/view.fail" ] && { echo "HTTP 502" >&2; exit 1; }
    case "$*" in
      *mergeCommit*) echo 'aaaabbbbccccddddeeeeffff0000111122223333' ;;
      *)
        n=$(cat "$FAKE_DIR/view.reads" 2>/dev/null || echo 0)
        echo $((n + 1)) > "$FAKE_DIR/view.reads"
        if [ "$n" -lt "$(cat "$FAKE_DIR/unknown.reads" 2>/dev/null || echo 0)" ]; then
          jq '.mergeStateStatus = "UNKNOWN" | .headRefOid = "fedcba9876543210fedcba9876543210fedcba98" | .labels = [] | .statusCheckRollup = []' "$FAKE_DIR/view.json"
        else
          cat "$FAKE_DIR/view.json"
        fi ;;
    esac
    exit 0 ;;
  "pr edit"|"pr merge"|"pr comment") echo "WRITE $*" >> "$FAKE_DIR/writes"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) [ -f "$FAKE_DIR/graphql.fail" ] && exit 1; cat "$FAKE_DIR/mq.json" ;;
  *pulls/*/files*) [ -f "$FAKE_DIR/files.fail" ] && exit 1; cat "$FAKE_DIR/files.json" ;;
  *issues/*/events*) [ -f "$FAKE_DIR/events.fail" ] && exit 1; cat "$FAKE_DIR/events.json" ;;
  *check-runs/*/annotations*)
    id=$(sed -E 's#.*check-runs/([0-9]+)/annotations.*#\1#' <<<"$*")
    [ -f "$FAKE_DIR/ann-$id.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/ann-$id.json" ;;
  *issues/*/comments*) [ -f "$FAKE_DIR/comments.fail" ] && exit 1; cat "$FAKE_DIR/comments.json" ;;
  *commits/*/statuses*) [ -f "$FAKE_DIR/statuses.fail" ] && { echo "gh: statuses boom (HTTP 500)" >&2; exit 1; }; cat "$FAKE_DIR/statuses.json" ;;
  *compare/*) [ -f "$FAKE_DIR/compare.fail" ] && exit 1; echo 1111111111111111111111111111111111111111 ;;
  *contents/.github/review-policy.json*)
    [ -f "$FAKE_DIR/policy.500" ] && { echo "gh: Server Error (HTTP 500)" >&2; exit 1; }
    ref=${2##*\?ref=}
    [ -f "$FAKE_DIR/policy-$ref.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/policy-$ref.json" ;;
  *contents/*)
    [ -f "$FAKE_DIR/fetch.fail" ] && { echo "gh: fetch boom (HTTP 500)" >&2; exit 1; }
    ref=${2##*\?ref=}
    [ "$ref" = 1111111111111111111111111111111111111111 ] && cat "$FAKE_DIR/wf-base.yml" || cat "$FAKE_DIR/wf-head.yml" ;;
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
files() {
  printf '%s\n' "$1" | jq . > "$FAKE_DIR/files.json"
  changed_files "$(jq length "$FAKE_DIR/files.json")"
}
reset() {
  rm -f "$FAKE_DIR"/*
  view '["REVIEWED"]'
  files '[{"filename":"docs/app.md"}]'
  echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}}]' > "$FAKE_DIR/events.json"
  echo '{"data":{"repository":{"mergeQueue":null}}}' > "$FAKE_DIR/mq.json"
  echo '[]' > "$FAKE_DIR/comments.json"
  echo '[]' > "$FAKE_DIR/statuses.json"
  printf '%s\n' 'jobs:' '  a:' '    steps:' '      - run: a' > "$FAKE_DIR/wf-base.yml"
  printf '%s\n' 'jobs:' '  a:' '    steps:' '      - run: b' > "$FAKE_DIR/wf-head.yml"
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
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review CANCELLED 400),$(row 'claude-review / review' review SUCCESS 500)]"
run check o/r 7
code "failure, cancelled, then newest success: ready" 0
hasnt "replaced failure not red" "red:"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review SUCCESS 500)]"
run check o/r 7
code "failure replaced by newer success: ready" 0

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review TIMED_OUT 300),$(row 'claude-review / review' review SUCCESS 500)]"
run check o/r 7
code "timed out replaced by newer success: ready" 0

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review SUCCESS 300),$(row 'claude-review / review' review FAILURE 500)]"
run check o/r 7
code "success then newer failure: refused" 1
has "newer failure red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review SKIPPED 500)]"
run check o/r 7
code "failure then newer skipped: refused" 1
has "skipped never clears a failure" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' review NEUTRAL 500)]"
run check o/r 7
code "failure then newer neutral: refused" 1
has "neutral never clears a failure" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' '[{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/runs/5"},{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/actions/runs/200/job/9"}]'
run check o/r 7
code "failing row without a run id: refused" 1
has "failing row no run id red" "red: build (failure)"

reset
view '["REVIEWED"]' '[{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/100/job/9"},{"name":"build","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS","detailsUrl":"https://github.com/o/r/runs/5"}]'
run check o/r 7
code "passing row without a run id: refused" 1
has "passing row no run id red" "red: build (failure)"

reset
view '["REVIEWED"]' '[{"name":"build","status":"COMPLETED","conclusion":"FAILURE"},{"name":"build","status":"COMPLETED","conclusion":"SUCCESS"}]'
run check o/r 7
code "status contexts without run ids: refused" 1
has "status context stays red" "red: build (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'claude-review / review' other SUCCESS 500)]"
run check o/r 7
code "same name, other workflow: refused" 1
has "other workflow stays red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' review FAILURE 300),$(row 'unrelated' review SUCCESS 500)]"
run check o/r 7
code "failure with no other row of its name: refused" 1
has "lone failure red" "red: claude-review / review (failure)"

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
hasnt "blocked is not the unknown-state reason" "not computed"

export LAND_UNKNOWN_SLEEP=0 LAND_UNKNOWN_TRIES=4

reset
echo 2 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN then CLEAN: same decision as CLEAN" 0
last "UNKNOWN then CLEAN: ready on the settled read's head" "READY $SHA"
hasnt "UNKNOWN then CLEAN: nothing from the unknown read" "$OLD"
[ "$(cat "$FAKE_DIR/view.reads")" = 3 ] && ok "UNKNOWN then CLEAN: three reads" || bad "three reads" "$(cat "$FAKE_DIR/view.reads")"

reset
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
echo 1 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN then CLEAN, needs-human: needs review" 3

reset
files '[{"filename":"claude/hooks/x.sh"}]'
echo 1 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN then CLEAN, guard path: owner merge" 4

reset
echo 99 > "$FAKE_DIR/unknown.reads"
run check o/r 7
code "UNKNOWN every read: refused" 1
has "UNKNOWN every read: says not computed" "GitHub has not computed the merge state yet"
has "UNKNOWN every read: says run again" "run the check again"
[ "$(cat "$FAKE_DIR/view.reads")" = 4 ] && ok "UNKNOWN every read: bounded by the tries" || bad "bounded" "$(cat "$FAKE_DIR/view.reads")"

reset
touch "$FAKE_DIR/hint"
run check o/r 7
code "hinted gh: check ready" 0
hasnt "hinted gh: check prints no hint" "hint:"
run after o/r 7
hasnt "hinted gh: after prints no hint" "hint:"

reset
touch "$FAKE_DIR/hint" "$FAKE_DIR/gh.fail"
run check o/r 7
code "failing gh: exit code unchanged" 2
has "failing gh: gh's own error shown" "gh: boom (HTTP 500)"

reset
files '[{"filename":"docs/a.md"},{"filename":".github/actions/setup/action.yml","status":"added"}]'
run check o/r 7
code "a local action added: hold needs a card" 4
has "no approvers in the policy: NEEDS-OWNER with the link" "NEEDS-OWNER hold https://github.com/o/r/pull/7: "
has "detector names the action" "workflow-credentials .github/actions/setup/action.yml (workflow file added)"

reset
files '[{"filename":"docs/x.md","previous_filename":"claude/hooks/autonomy-gate.sh"}]'
run check o/r 7
code "renamed-from guard path: needs a card" 4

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
3 .github/workflows/x.yml
4 sandbox/x
4 pkg/claude/hooks/x
0 src/app.sh
0 scripts/cloudflare-purge.sh
0 docs.md
0 pkg/docs/x.md
0 .docs/x
0 .tests/x
0 .openspec/x
0 .claude/skills/x
0 .claude/agents/x.md
0 bin/team-dispatch
0 bin/team-mechanic
0 claude/commands/x.md
0 claude/hooks/team-chief-context.sh
0 claude/hooks/team-context-budget.sh
0 claude/hooks/compact-reinject.sh
4 claude/hooks/push-guard.py
4 claude/hooks/worktree-guard.sh
4 claude/hooks/block-secrets.sh
4 claude/hooks/deny-rules.sh
4 hooks/x.sh
0 src/hooks/useCart.ts
4 install.sh
4 install.ps1
4 scripts/overlay-lib.sh
4 scripts/install-manifest.sh
4 supabase/migrations/20261227_x.sql
4 db/migrate/001_drop.rb
4 bin/team-lib.sh
4 bin/team-security
4 home/gitconfig
4 home/bashrc.d/dotfiles.sh
0 src/home/Banner.tsx
4 infra/egress-allowlist.txt
4 infra/firewall.conf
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
  has "newline in $key: reason" "a file name contains a control character"
done

reset
files "$(jq -n '[range(0; 500) | {filename: ("src/auth/" + ("x" * 200) + "\(.).ts"), status: "added"}]')"
run check o/r 7
has "a file list whose tier lines overflow a pipe: still hold" "tier: hold ("
code "a file list whose tier lines overflow a pipe: owner yes needed" 4

for ch in '\t' '\r' '\u0001' '\u007f'; do
  reset
  files "[{\"filename\":\".github/workflows/ci.yml${ch}modified${ch}z.yml\",\"status\":\"added\"}]"
  run check o/r 7
  code "control character $ch in a workflow name: owner merge" 4
  has "control character $ch in a workflow name: reason" "a file name contains a control character"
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

for p in '{"land_allow":["!docs/**"]}' '{"owner_only_branches":["!main"]}' '{"human_floor":["!bin/pr-size"]}'; do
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
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/verdict.md" --reviewer a1b2c3d4e5
has "needs-human with CI REVIEWED: review-pass printed" "review-pass nathan-iel-tran/do-no-work 7 $SHA"
hasnt "needs-human with REVIEWED on: no label step" "--add-label"

reset
echo '{"human_floor":["src/**"]}' > "$FAKE_DIR/policy-feat-1-thing.json"
files '[{"filename":"src/app.js"}]'
run check o/r 7
code "human_floor only on the PR head is ignored: ready" 0

reset
echo '{"human_floor":["src/**"]}' > "$FAKE_DIR/policy-main.json"
files '[{"filename":"src/app.js"}]'
run check o/r 7
code "human_floor on the base: veto needs a card" 4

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
code "dnw needs-human with verdict and no reviewer: refused" 1
has "no reviewer: names the flag" "--reviewer <agent-id>"
hasnt "no reviewer: no broken review-pass line" "review-pass nathan-iel-tran"
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/verdict.md" --reviewer "bad id"
code "bad reviewer id: refused" 1
has "bad reviewer id: reason" "bad reviewer agent id"
run check nathan-iel-tran/do-no-work 7 --reviewer a1b2c3d4e5 --verdict "$tmp/verdict.md"
code "dnw needs-human with verdict and reviewer: ready" 0
has "dnw needs-human: review-pass with reviewer" "review-pass nathan-iel-tran/do-no-work 7 $SHA $tmp/verdict.md a1b2c3d4e5"
hasnt "hand REVIEWED does not count as CI" "NEEDS-REVIEW"

mkdir -p "$tmp/my dir"
cp "$tmp/verdict.md" "$tmp/my dir/v.md"
run check nathan-iel-tran/do-no-work 7 --verdict "$tmp/my dir/v.md" --reviewer a1b2c3d4e5
has "verdict path with a space is quoted" "review-pass nathan-iel-tran/do-no-work 7 $SHA $tmp/my\\ dir/v.md a1b2c3d4e5"

run check acme/do-no-work 7 --verdict "$tmp/verdict.md"
hasnt "fork named do-no-work: no review-pass" "review-pass"

reset
run check o/r 7x
code "bad pr number: usage" 2
run check o/r 7 --verdict
code "verdict flag without file: usage" 2
run check o/r 7 --reviewer
code "reviewer flag without id: usage" 2
run check o/r 7 --bogus x
code "unknown flag: usage" 2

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

LOCKNAMES='package-lock.json npm-shrinkwrap.json yarn.lock pnpm-lock.yaml bun.lock bun.lockb go.sum Cargo.lock uv.lock poetry.lock Pipfile.lock pdm.lock Gemfile.lock composer.lock packages.lock.json flake.lock mix.lock pubspec.lock'
LOCK_EXPECT=""
for n in $LOCKNAMES; do
  LOCK_EXPECT="$LOCK_EXPECT
auto $n
auto web/$n
auto tests/fixtures/$n"
done
echo '{"land_allow":["src/**"],"owner_only":["src/vault/**","tests/e2e/secret_test.go"],"human_floor":["bin/pr-size","deploy/**"]}' > "$tmp/classes.json"
EXPECT_CLASSES='veto claude/hooks/push_guard_test.sh
veto .githooks/pre-push
veto bin/pr-size
veto deploy/run.sh
veto claude/skills/land/land.sh
auto .github/workflows/review.yml
veto pkg/claude/settings.json
veto .github/CODEOWNERS
veto src/push-guard.py
veto claude/rules.d/zz_test.md
auto claude/commands/deploy.test.md
auto tests/x_test.sh
auto src/app.test.ts
auto pkg/__tests__/a.ts
hold tests/e2e/secret_test.go
auto internal/testdata/x.json
auto conftest.py
hold tests/auth/login_test.go
auto Src/Spec/a.rb
hold tests/.envrc
hold e2e/.env
hold test/fixtures/id_rsa
hold tests/certs/x.pem
hold test/x.service
hold .env.test.local
hold secrets.test.yaml
hold .envrc
hold src/lib/auth.ts
hold src/vault/x.go
hold ci/runner-compose.yml
hold .env
hold config/credentials.json
hold svc/launchd/x
hold com.x.plist
auto pkg/e2e/package-lock.json
hold auth/package-lock.json
hold test/fixtures/id_ed25519
hold tests/id_ecdsa
hold tests/id_dsa
hold tests/fixtures/cert.pfx
hold e2e/release.jks
hold e2e/x.keystore
hold tests/x.p12
hold tests/.netrc
hold e2e/.npmrc
hold tests/.pypirc
hold tests/.pgpass
hold .netrc
auto .claude/skills/e2e/SKILL.md
auto .claude/skills/test/SKILL.md
auto .claude/skills/build/tests/run.sh
auto infra/terraform/envs/test/main.tf
auto k8s/overlays/e2e/deployment.yaml
auto drive/test/doctor.test.mjs
auto pkg/claude/skills/e2e/run_test.sh
auto e2e/package.json
auto e2e/Cargo.toml
auto e2e/go.mod
auto e2e/pyproject.toml
auto e2e/Gemfile
auto test/config.yaml
auto test/notes.md
auto e2e/data.json
auto e2e/Makefile
auto test/deno.lock
auto test/Podfile.lock
auto e2e/gradle.lockfile
auto e2e/Package.resolved
auto e2e/page.spec.ts
auto spec/models/user_spec.rb
auto test/helpers.go
auto e2e/run.sh
auto e2e/Package.swift
auto tests/build.rs
auto tests/noxfile.py
auto e2e/.pnpmfile.cjs
auto internal/test/helpers.go
auto .github/scripts/x_test.sh
auto spec/server/app.go
auto e2e/.hidden_test.go
auto pkg/x_TEST.go
auto web/A.Test.ts
auto pages/api/x.test.ts
auto web/pages/api/x.test.ts
hold tests/fixtures/key.p8
hold tests/fixtures/a.gpg
hold tests/fixtures/a.asc
hold tests/fixtures/a.ppk
hold tests/fixtures/kubeconfig
hold src/dev.kubeconfig.yaml
auto internal/pkg/tests/x_test.go
auto pkg/test/a_test.py
auto pkg/tests/test_a.py
auto pkg/__tests__/a_test.rs
auto web/__tests__/a.test.tsx
auto web/tests/a.test.js
auto web/e2e/a.test.mjs
auto web/spec/a.spec.js
auto test/a_test.go
auto __tests__/a.test.ts
auto spec/a.spec.ts
auto e2e/a.spec.js
auto pkg/tests/x_TEST.go
auto web/__tests__/A.Test.ts
auto pkg/tests/.hidden_test.go
auto pkg/tests/helper.go
auto pkg/tests/a_test.rb
hold app/migrations/test_0042_drop_users.py
hold alembic/versions/abc_test.py
auto app/management/commands/test_purge.py
auto dags/test_export.py
auto docker-entrypoint.d/40-seed_test.sh
auto app/routes/api.test.ts
auto src/test.d/a_test.go
auto pkg/tests/pages/x.test.ts.map
auto pkg/spec/mock_test.sh
hold src/config/prod.env
hold .env-prod
hold src/env_local.yaml
hold .ssh/config
hold src/authorized_keys
hold src/known_hosts
hold infra/prod.tfvars
auto infra/.terraform.lock.hcl
auto tests/fixtures/.terraform.lock.hcl
auto go.work.sum
auto bin/x_test.sh
auto bin/ci-wait
auto bin/sub/y.test.ts
auto action.yml
auto src/action.yaml
auto tests/action.yml
auto tools/x/ACTION.YML
veto claude/hooks/tests/yarn.lock
auto .github/workflows/ci.yml
auto .github/workflows/Build.YAML
auto .github/workflows/sub/x.yml
auto .github/actions/setup/action.yml
auto .github/workflows/integration_test.yml
auto .github/workflows/ci.test.yml
auto .github/actions/test/action.yml
auto .github/actions/e2e/action.yml
auto .github/actions/build/package-lock.json
auto src/app.sh
auto src/my_test.d/app.go
auto docs/x.md
auto CHANGELOG.md
auto Makefile
veto hooks/pre-push'"$LOCK_EXPECT"
paths=$(printf '%s\n' "$EXPECT_CLASSES" | cut -d' ' -f2-)
reset
RC=0; OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/classes.json" $paths 2>&1)" || RC=$?
code "classify: exit" 0
[ "$OUT" = "$EXPECT_CLASSES" ] && ok "classify: every class" || bad "classify" "$(diff <(printf '%s\n' "$EXPECT_CLASSES") <(printf '%s\n' "$OUT"))"
[ ! -s "$FAKE_DIR/calls" ] && ok "classify makes no gh call" || bad "classify makes no gh call" "$(cat "$FAKE_DIR/calls")"
jq '{human_floor}' "$REPO/scripts/claude-review-lib/default-policy.json" > "$tmp/floorpolicy.json"
floor_paths=$(jq -r '.human_floor[] | gsub("\\*+"; "x")' "$tmp/floorpolicy.json")
OUT="$(IFS=$'\n'; set -f; bash "$LAND" classify "$tmp/floorpolicy.json" $floor_paths)"
[ -z "$(printf '%s\n' "$OUT" | grep -v '^veto ')" ] && ok "every default human_floor path is a veto path once the policy lists it" || bad "default human_floor is veto" "$OUT"
run classify "$REPO/.github/review-policy.json" bin/x_test.sh bin/ci-wait
[ "$OUT" = "auto bin/x_test.sh
auto bin/ci-wait" ] && ok "this repo's policy: installed bin scripts are auto" || bad "own policy bin" "$OUT"
echo '{"land_allow":"x"}' > "$tmp/badpolicy.json"
run classify "$tmp/badpolicy.json" a
code "classify: a bad policy shape is refused" 2
run classify "$tmp/none.json" a
code "classify: a missing policy file is refused" 2

for n in $LOCKNAMES; do
  reset
  files "[{\"filename\":\"svc/$n\"}]"
  run check o/r 7
  code "lockfile $n: ready" 0
  reset
  files "[{\"filename\":\"tests/fixtures/$n\"}]"
  run check o/r 7
  code "lockfile $n under a test directory: ready" 0
done
for p in '{"land_allow":null}' '{"land_allow":[1]}' '{"first_party_owners":"x"}' '{"human_floor":[null]}'; do
  reset
  files '[{"filename":"docs/a.md"}]'
  echo "$p" > "$FAKE_DIR/policy-main.json"
  run check o/r 7
  code "policy shape $p: refused" 1
done
for f in tests/.envrc e2e/.env test/fixtures/id_rsa tests/certs/x.pem test/x.service .env.test.local secrets.test.yaml; do
  reset
  files "[{\"filename\":\"$f\"}]"
  run check o/r 7
  code "sensitive $f beats the test class: owner merge" 4
done
reset
files '[{"filename":"action.yml"}]'
run check o/r 7
code "a root action.yml: auto, needs a reviewer" 3
files '[{"filename":"tools/x/action.yaml"}]'
run check o/r 7
code "a nested action.yaml: auto, needs a reviewer" 3
files '[{"filename":"bin/x_test.sh"}]'
echo '{"land_allow":["bin/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "an installed bin script with a test name is not a test; land_allow lets it land" 0
echo '{}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "an installed bin script with a test name and no land_allow: lands as bin/" 0
reset
files '[{"filename":".github/workflows/ci.yml"},{"filename":"docs/a.md"}]'
run check o/r 7
code "a plain workflow edit: CI REVIEWED is not trusted, needs a reviewer" 3
files '[{"filename":".github/actions/setup/action.yml"}]'
echo '{"land_allow":[".github/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a composite action edit: CI REVIEWED is not trusted, needs a reviewer" 3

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
code "an owner_only test: owner merge" 4
files '[{"filename":"src/lib/auth.ts"}]'
echo '{"land_allow":["src/**"]}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "auth source: owner merge" 4
files '[{"filename":"lib/__tests__/app.test.ts"}]'
echo '{}' > "$FAKE_DIR/policy-main.json"
run check o/r 7
code "a named test file in a test directory outside the allowlist: ready" 0
files '[{"filename":"lib/app.test.ts"}]'
run check o/r 7
code "a test-named file outside any test directory: auto, ready" 0
files '[{"filename":"lib/app.ts"}]'
run check o/r 7
code "the same source file without the test name: auto, ready" 0
files '[{"filename":".github/workflows/unit_test.yml"}]'
run check o/r 7
code "a plain workflow with a test name: needs a reviewer" 3
files '[{"filename":".github/actions/test/action.yml"}]'
run check o/r 7
code "a local action under a test directory: needs a reviewer" 3
files '[{"filename":"docs/x.md","previous_filename":"claude/hooks/x_test.sh"}]'
run check o/r 7
code "a test renamed out of a guard path: owner merge" 4

pr_files() {
  local json="[" sep="" f
  for f in "$@"; do json="$json$sep{\"filename\":\"$f\"}"; sep=,; done
  reset
  files "$json]"
}

pr_files .github/workflows/actionlint.yml
run check o/r 7
code "the-factory #208 (actionlint.yml): bot REVIEWED alone needs a reviewer" 3
last "the-factory #208 last line" "NEEDS-REVIEW $SHA"
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "the-factory #208 with a full PASS on the head: ready" 0
last "the-factory #208 verdict last line" "READY $SHA"
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md"
code "the-factory #208 with a delta verdict: refused" 1
pr_files Cargo.toml .github/workflows/ci.yml
run check o/r 7
code "build config beside a workflow: bot REVIEWED not trusted" 3
pr_files .github/workflows/auto-fix-gate.yml bin/pr-checks-gate.sh
run check o/r 7
code "the-factory #232 (auto-fix-gate.yml, pr-checks-gate.sh): veto needs a card" 4
has "the-factory #232 names the gate script" "veto path bin/pr-checks-gate.sh"
hasnt "the-factory #232 gate workflow is not blamed" "path .github/workflows/auto-fix-gate.yml"
pr_files .github/workflows/ci.yml .github/workflows/auto-fix-gate.yml
run check o/r 7
code "workflows, gate-named ones included, are auto: needs a reviewer" 3
for n in 46 47; do
  pr_files Cargo.toml Cargo.lock
  run check o/r 7
  code "team-watch #$n (Cargo.toml): ready" 0
done
pr_files tests/land_test.sh claude/skills/land/evals/ci-reviewed-merge-queue/case.yaml
run check o/r 7
code "land-skill test files: ready" 0
pr_files tests/land_test.sh claude/skills/land/land.sh
run check o/r 7
code "land.sh with its test: owner merge" 4
pr_files bin/ci-wait
run check o/r 7
code "#188 (bin/ci-wait only): ready" 0
last "#188 last line" "READY $SHA"
pr_files bin/ci-wait bin/team-lib.sh
run check o/r 7
code "bin/ci-wait with bin/team-lib.sh: veto needs a card" 4
has "bin/team-lib.sh named" "veto path bin/team-lib.sh"
pr_files bin/team-dispatch
run check o/r 7
code "do-no-work #220 (bin/team-dispatch): bot REVIEWED lands" 0
verdict "$SHA" PASS
view '["needs-human"]'
echo '[]' > "$FAKE_DIR/events.json"
run check o/r 7 --verdict "$tmp/verdict.md"
code "do-no-work #220 with a full PASS on the head: ready" 0
last "do-no-work #220 last line" "READY $SHA"
pr_files claude/hooks/team-chief-context.sh scripts/cloudflare-purge.sh
run check o/r 7
code "team context hook and an app script: ready" 0
for g in claude/hooks/push-guard.py claude/hooks/worktree-guard.sh hooks/pre-push infra/egress-allowlist.txt; do
  pr_files "$g"
  run check o/r 7
  code "guard $g: veto needs a card" 4
  has "guard $g named" "veto path $g"
done
pr_files claude/hooks/block-secrets.sh
run check o/r 7
code "claude/hooks/block-secrets.sh: a secret-named hook is hold, not veto" 4
has "block-secrets.sh named hold" "hold path claude/hooks/block-secrets.sh"
pr_files bin/team-app-token
run check o/r 7
code "token handling: owner merge" 4

ann() { jq -n --argjson m "$2" '$m | map({annotation_level:"failure",message:.})' > "$FAKE_DIR/ann-$1.json"; }
routing_pr() {
  reset
  view '["REVIEWED"]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
}
routing_pr
ann 9 '["not auto-approved, labelled needs-human: t2","Process completed with exit code 1."]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a full PASS on the head: ready" 0
last "routing-only red last line" "READY $SHA"
hasnt "routing-only red not named" "red:"
run check o/r 7
code "routing-only red with no verdict: refused" 1
has "routing-only red with no verdict stays red" "red: claude-review / review (failure)"
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a delta verdict: refused" 1
has "routing-only red with a delta verdict stays red" "red: claude-review / review (failure)"
verdict "$OLD" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a verdict for another head: refused" 1
verdict "$SHA" BLOCK
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a BLOCK: refused" 1
verdict "$SHA" PASS
ann 9 '["not auto-approved, labelled needs-human: t2, review_config, human_floor, unseen, size"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "every routing code: ready" 0
for m in 'not auto-approved, labelled needs-human: t2, important' 'not auto-approved, labelled needs-human: outside_diff' 'not auto-approved, labelled needs-human: exec_log' 'not auto-approved, labelled needs-human: error' 'claude-review failed: API error' 'not auto-approved, labelled needs-human: t2 and more'; do
  ann 9 "[$(jq -n --arg m "$m" '$m')]"
  run check o/r 7 --verdict "$tmp/verdict.md"
  code "annotation '$m': refused" 1
  has "annotation '$m' stays red" "red: claude-review / review (failure)"
done
ann 9 '["not auto-approved, labelled needs-human: t2","claude-review failed: API error"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing plus another failure annotation: refused" 1
echo '[]' > "$FAKE_DIR/ann-9.json"
run check o/r 7 --verdict "$tmp/verdict.md"
code "no failure annotation: refused" 1
rm "$FAKE_DIR/ann-9.json"
run check o/r 7 --verdict "$tmp/verdict.md"
code "unreadable annotations: refused" 1
has "unreadable annotations stay red" "red: claude-review / review (failure)"

reset
view '["REVIEWED"]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]" UNSTABLE
ann 9 '["not auto-approved, labelled needs-human: t2","Process completed with exit code 1."]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "UNSTABLE from the routing red alone, full PASS: ready" 0
last "UNSTABLE routing red last line" "READY $SHA"
hasnt "UNSTABLE routing red not named" "UNSTABLE"
run check o/r 7
code "UNSTABLE routing red with no verdict: refused" 1
has "UNSTABLE routing red with no verdict names the state" "merge state is UNSTABLE"
verdict "$SHA" PASS "Review scope: delta since $OLD"
run check o/r 7 --verdict "$tmp/verdict.md"
code "UNSTABLE routing red with a delta verdict: refused" 1
has "UNSTABLE routing red with a delta verdict names the state" "merge state is UNSTABLE"
verdict "$SHA" PASS
ann 9 '["not auto-approved, labelled needs-human: t2, important"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "UNSTABLE with a non-whitelisted annotation: refused" 1
has "UNSTABLE non-whitelisted annotation names the state" "merge state is UNSTABLE"
has "UNSTABLE non-whitelisted annotation stays red" "red: claude-review / review (failure)"
view '["REVIEWED"]' "[$(row test CI FAILURE 50),$(row 'claude-review / review' claude-review FAILURE 300)]" UNSTABLE
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "UNSTABLE routing red beside another red check: refused" 1
has "UNSTABLE beside a red check names the state" "merge state is UNSTABLE"
has "UNSTABLE beside a red check names that check" "red: test (failure)"
view '["REVIEWED"]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300),$(row lint CI PENDING 60)]" UNSTABLE
run check o/r 7 --verdict "$tmp/verdict.md"
code "UNSTABLE routing red beside a pending check: refused" 1
has "UNSTABLE beside a pending check names the state" "merge state is UNSTABLE"
for hidden in "$(row deploy-gate CI CANCELLED 100),$(row deploy-gate CI SUCCESS 101)" "$(row deploy-gate CI CANCELLED 100),$(row test CI SUCCESS 101)" "$(row deploy-gate CI FAILURE 100),$(row deploy-gate CI SUCCESS 101)"; do
  view '["REVIEWED"]' "[$hidden,$(row 'claude-review / review' claude-review FAILURE 300)]" UNSTABLE
  run check o/r 7 --verdict "$tmp/verdict.md"
  code "UNSTABLE with a superseded red beside the routing red: refused" 1
  has "UNSTABLE with a superseded red names the state" "merge state is UNSTABLE"
done
view '["REVIEWED"]' "$GREEN" UNSTABLE
run check o/r 7 --verdict "$tmp/verdict.md"
code "UNSTABLE with every check green: refused" 1
has "UNSTABLE with every check green names the state" "merge state is UNSTABLE"
for ms in BLOCKED DIRTY; do
  view '["REVIEWED"]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]" "$ms"
  run check o/r 7 --verdict "$tmp/verdict.md"
  code "$ms with the routing red and a full PASS: refused" 1
  has "$ms with the routing red names the state" "merge state is $ms"
done

reset
view '["REVIEWED"]' "[$(row test CI FAILURE 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2"]'
verdict "$SHA" PASS
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red beside another red check: refused" 1
has "the other red check is named" "red: test (failure)"
hasnt "the routing check is not named" "claude-review"

reset
view '["REVIEWED"]' "[$(row 'claude-review / second-check' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing text on another check: refused" 1

reset
view '["REVIEWED"]' '[{"name":"claude-review / review","workflowName":"claude-review","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/300"}]'
ann 9 '["not auto-approved, labelled needs-human: t2"]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing red with no job id in its link: refused" 1

reset
view '["REVIEWED"]' "[$(row 'claude-review / review' claude-review FAILURE 300)]"
ann 9 '["not auto-approved, labelled needs-human: t2, important","Process completed with exit code 1."]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "do-no-work #192 and #221 (t2, important): refused even with a PASS" 1
has "do-no-work #192 and #221 stay red" "red: claude-review / review (failure)"
reset
view '["REVIEWED"]' "$GREEN" CLEAN mechanic-fix-3
files '[{"filename":"Cargo.toml"}]'
run check o/r 7
code "a team-mechanic branch with plain files: owner merge" 4

OUT="$(tr -s '\n ' '  ' <"$REPO/claude/skills/land/SKILL.md")"
skill_says() { grep -qE -- "$2" <<<"$OUT" && ok "$1" || bad "$1" "SKILL.md lacks /$2/"; }
skill_says "skill: a round after a BLOCK is a re-review" 're-review is the next round after a BLOCK on an earlier head'
skill_says "skill: the re-review is spawned on Sonnet" 'Spawn it with .model: sonnet.'
skill_says "skill: the first and final full-diff reviews take no model, so they run on the card's Opus" 'first and the final full-diff reviews take no .model., so they run on the card.s Opus'
skill_says "skill: the re-review gets the last head, delta, full diff and earlier findings" 'last reviewed head.*delta since that head.*full diff file for context.*each earlier finding verbatim'
skill_says "skill: the re-review is scope-locked and still blocks on a high finding or an unmet acceptance outside the delta" 'scope-locked to the earlier findings and the delta, still blocks on a high finding, or a medium unmet acceptance or spec requirement, outside it'
skill_says "skill: the final-head reviewer always gets a Prior findings field with every earlier round's findings, or none and the head that passed" 'Always give it a .Prior findings. field: every finding of every earlier round of this PR.*the file the hand-back.s .Prior findings. line names.*or .none.'
skill_says "skill: the final-head prompt always carries Last reviewed head next to Prior findings, none or not" 'always, next to it, .Last reviewed head: <full sha>.: the head the last earlier review read.*whether or not the findings are .none.'
skill_says "skill: the re-review blocks on new code in the delta with an error path or new behaviour and no test" 'blocks on new code in the delta that adds an error path or new behaviour with no test'
skill_says "skill: the final-head review blocks on untested new code added since the last reviewed head" 'a high finding, a medium unmet acceptance or spec requirement, or untested new code \(a new error path or new behaviour with no test\) added since the last reviewed head'
skill_says "skill: a Prior findings field, none included, scope-locks the final-head reviewer and it ends Review scope: full" 'Prior findings. field, .none. included, is scope-locked: it reads the whole diff, ends .Review scope: full. and blocks only on an unfixed high or medium prior finding, a regression, a high finding, a medium unmet acceptance or spec requirement, or untested new code'
skill_says "skill: the final-head prompt gets the new-code file, git diff Last reviewed head..HEAD, as context and not a delta scope" '[Aa]lso give it .git diff <Last reviewed head>\.\.HEAD. in a file as context: it marks the new code and is not a delta scope, so the verdict still ends .Review scope: full.'
skill_says "skill: a re-review PASS clears its round only and is never the merge verdict" 're-review PASS clears that round only and is never passed to .land.sh check --verdict.'
skill_says "skill: the merge verdict is a fresh full-diff review of the final head without re-review inputs" 'fresh reviewer, with no .model. so it runs on the card.s Opus, for a full-diff review of the final head, with no Re-review inputs.*Only that verdict is the merge verdict'
skill_says "skill: a first review still gets a fresh reviewer" 'Spawn one fresh .reviewer. agent, never one that reviewed an earlier round'
skill_says "skill: every later review gets earlier findings, Notes and the declared Open list" "Every later review of the PR gets all earlier verdicts' findings and Notes and the PR's declared Open list"
skill_says "skill: the final-head reviewer gets the prior grades as read-only inputs and stays full scope" 'prior grades as read-only inputs, not Re-review inputs'
skill_says "skill: the prior grades are the Notes of every earlier verdict and the Open list in the Prior findings field" 'Notes of every earlier verdict and the PR.s declared Open list \(rows or .none.\), in the same .Prior findings. field'
skill_says "skill: the reviewer may not re-raise a low item unless its code changed" 'a finding keeps its grade while the code under it is unchanged, so the reviewer may not raise a low item again or move any item to a higher grade unless the code under it changed since that grade'
skill_says "skill: the Open list never excuses untested new or changed code" 'Open list never excuses untested new or changed code'
skill_says "skill: the reviewer prompt asks for the three closing lines" 'three lines `Review scope: full`.*`Reviewed head: <full sha>`.*`VERDICT: PASS` or `VERDICT: BLOCK`'
skill_says "skill: land.sh refuses a verdict that is not a full review" 'land.sh. checks the head and the scope'

exit $fail

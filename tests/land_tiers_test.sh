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
  "pr view") cat "$FAKE_DIR/view.json"; exit 0 ;;
  "api user") echo "${FAKE_USER:-owner}"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) cat "$FAKE_DIR/mq.json" ;;
  *pulls/*/files*) cat "$FAKE_DIR/files.json" ;;
  *issues/*/events*) cat "$FAKE_DIR/events.json" ;;
  *issues/*/comments*) cat "$FAKE_DIR/comments.json" ;;
  *commits/*/statuses*) cat "$FAKE_DIR/statuses.json" ;;
  *check-runs/*/annotations*)
    id=$(sed -E 's#.*check-runs/([0-9]+)/annotations.*#\1#' <<<"$*")
    [ -f "$FAKE_DIR/ann-$id.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/ann-$id.json" ;;
  *contents/.github/review-policy.json*)
    [ -f "$FAKE_DIR/policy.json" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FAKE_DIR/policy.json" ;;
  *) exit 1 ;;
esac
GH
chmod +x "$tmp/bin/gh"

ok() { echo "ok   $1"; }
bad() { echo "FAIL $1: $2"; fail=1; }
has() { case "$OUT" in *"$2"*) ok "$1" ;; *) bad "$1" "missing '$2' in: $OUT" ;; esac; }
hasnt() { case "$OUT" in *"$2"*) bad "$1" "unexpected '$2' in: $OUT" ;; *) ok "$1" ;; esac; }
last() { [ "$(printf '%s\n' "$OUT" | tail -n 1)" = "$2" ] && ok "$1" || bad "$1" "last line '$(printf '%s\n' "$OUT" | tail -n 1)', want '$2'"; }
lastis() { case "$(printf '%s\n' "$OUT" | tail -n 1)" in "$2"*) ok "$1" ;; *) bad "$1" "last line '$(printf '%s\n' "$OUT" | tail -n 1)', want '$2'..." ;; esac; }
code() { [ "$RC" = "$2" ] && ok "$1" || bad "$1" "exit $RC, want $2"; }
run() { RC=0; OUT="$(bash "$LAND" "$@" 2>&1)" || RC=$?; }
epoch() { jq -rn --arg t "$1" '$t | fromdateiso8601'; }

GREEN='[{"__typename":"CheckRun","name":"test","workflowName":"CI","status":"COMPLETED","conclusion":"SUCCESS"}]'
URL=https://github.com/o/r/pull/7
P=2026-12-27T00:00:00Z
PE=$(epoch "$P")
H=3600

view() {
  jq -n --arg sha "$SHA" --argjson labels "$1" --argjson checks "${2:-$GREEN}" --arg br "${3:-feat-1-thing}" \
    --argjson cf "$(jq length "$FAKE_DIR/files.json")" \
    '{number:7,url:"https://github.com/o/r/pull/7",state:"OPEN",isDraft:false,headRefOid:$sha,headRefName:$br,baseRefName:"main",mergeStateStatus:"CLEAN",labels:($labels|map({name:.})),statusCheckRollup:$checks,changedFiles:$cf}' > "$FAKE_DIR/view.json"
}
files() {
  local json="[" sep="" f
  for f in "$@"; do json="$json$sep{\"filename\":\"$f\"}"; sep=,; done
  echo "$json]" > "$FAKE_DIR/files.json"
  view '[]'
}
reset() {
  rm -f "$FAKE_DIR"/*
  echo '[]' > "$FAKE_DIR/comments.json"
  echo '[]' > "$FAKE_DIR/statuses.json"
  echo '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"}}]' > "$FAKE_DIR/events.json"
  echo '{"data":{"repository":{"mergeQueue":null}}}' > "$FAKE_DIR/mq.json"
  files claude/hooks/push-guard.py
}
status_at() { jq -n --arg t "$1" --arg ty "${2:-User}" '[{context:"independent-review",state:"success",created_at:$t,creator:{type:$ty}}]' > "$FAKE_DIR/statuses.json"; }
comment() {
  jq --argjson id "$1" --arg u "$2" --arg c "$3" --arg up "$4" --arg b "$5" '. + [{id:$id,user:{login:$u},created_at:$c,updated_at:$up,body:$b}]' "$FAKE_DIR/comments.json" > "$FAKE_DIR/c.tmp"
  mv "$FAKE_DIR/c.tmp" "$FAKE_DIR/comments.json"
}
card() { comment "$1" "${4:-agent}" "$2" "${5:-$2}" "$(printf '<!-- intent-card -->\nWhat: x\nWhy: y\nRisk: z\nFiles: %s\nTier: veto\n' "$3")"; }
reply() {
  local head=""
  [ -z "${6:-}" ] || head="Head: $6"
  comment "$1" "${5:-owner}" "$2" "${7:-$2}" "$(printf '<!-- owner-reply -->\nDecision: %s\nCard: %s\n%s\nVia: chat\n' "$3" "$4" "$head")"
}
at() { jq -rn --argjson e "$(($1))" '$e | todate'; }
verdict() { printf 'Looks fine.\nReview scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$SHA" > "$tmp/verdict.md"; }

echo '{}' > "$tmp/empty.json"
RC=0; OUT="$(bash "$LAND" classify "$tmp/empty.json" bin/team-dispatch claude/hooks/team-chief-context.sh scripts/cloudflare-purge.sh claude/hooks/push-guard.py .github/workflows/review.yml .github/workflows/ci.yml src/auth/token.ts migrations/001.sql 2>&1)" || RC=$?
[ "$(printf '%s\n' "$OUT" | cut -d' ' -f1 | tr '\n' ' ')" = "auto auto auto veto auto auto hold hold " ] && ok "classify: acceptance row" || bad "classify: acceptance row" "$OUT"
[ ! -e "$FAKE_DIR/calls" ] && ok "classify makes no gh call" || bad "classify makes no gh call" "$(cat "$FAKE_DIR/calls")"

echo '{"human_floor":["bin/pr-size","deploy/**"],"owner_only":["src/vault/**"],"land_allow":["src/**"]}' > "$tmp/pol.json"
tiers() {
  local want="$1" p
  shift
  RC=0; OUT="$(bash "$LAND" classify "$tmp/pol.json" "$@" 2>&1)" || RC=$?
  for p in "$@"; do
    case "$OUT" in *"$want $p"*) ok "tier $want: $p" ;; *) bad "tier $want: $p" "$OUT" ;; esac
  done
}
tiers veto claude/hooks/autonomy-gate.sh claude/hooks/worktree-guard.sh hooks/pre-push home/gitconfig .hooks/x claude/rules.d/a.md pkg/claude/hooks/x \
  claude/settings.example.json settings.local.json bin/push-guard.py bin/pr-checks-gate.sh bin/review-pass bin/review-rollout claude/skills/land/land.sh \
  claude/skills/land/SKILL.md .github/review-policy.json bin/team-lib.sh bin/repo-bootstrap bin/dnw-apply bin/callrec bin/team-security \
  sandbox/profile.sb bin/team-gate-sandbox infra/egress-allowlist.txt src/allow-list.go cfg/allow_list.yml net/firewall.sh pf.conf \
  .github/rulesets/main.json .github/CODEOWNERS .github/settings.yml bin/pr-size deploy/run.sh githooks/pre-push .gitleaks.toml bin/review-pin-bump \
  bin/skills/land/evals/x .claude/skills/land/evals/x drive/skills/land/evals/x.mjs .github/skills/land/evals/run.sh src/skills/land/evals/handler.go
tiers hold src/auth/token.ts migrations/001.sql alembic/versions/a.py db/migrate/1.rb schema.sql src/vault/x.go .env .github/actions/x/.env config/credentials.json \
  ci/runner-compose.yml com.x.plist id_rsa tests/.envrc secrets.test.yaml src/lib/auth.ts
tiers auto bin/team-dispatch bin/team-mechanic bin/team-watch bin/ci-wait claude/commands/deploy.md claude/agents/eng.md claude/skills/other/SKILL.md \
  claude/skills/land/evals/x/case.yaml claude/hooks/team-chief-context.sh claude/hooks/team-context-budget.sh claude/hooks/compact-reinject.sh \
  src/app.sh tests/x_test.sh docs/x.md Cargo.toml package-lock.json Makefile install.sh scripts/cloudflare-purge.sh \
  .github/workflows/ci.yml .github/workflows/review.yml .github/workflows/auto-fix-gate.yml .github/workflows/app-token.yml .github/workflows/sub/x.yml \
  .github/actions/setup/action.yml tools/x/action.yaml hook-notes.md

reset
echo '{"human_floor":[".github/workflows/review.yml"],"owner_only":[".github/workflows/deploy.yml"]}' > "$FAKE_DIR/policy.json"
RC=0; OUT="$(bash "$LAND" classify "$FAKE_DIR/policy.json" .github/workflows/review.yml .github/workflows/deploy.yml .github/workflows/ci.yml 2>&1)" || RC=$?
[ "$OUT" = "veto .github/workflows/review.yml
hold .github/workflows/deploy.yml
auto .github/workflows/ci.yml" ] && ok "policy human_floor and owner_only name workflows" || bad "policy names workflows" "$OUT"

patch_pr() {
  reset
  jq -n --arg p "$1" '[{filename:".github/workflows/ci.yml",status:"modified",patch:$p}]' > "$FAKE_DIR/files.json"
  view '["REVIEWED"]'
}
detect() {
  patch_pr "$2"
  run check o/r 7
  code "detector $1: veto needs a card" 4
  lastis "detector $1: NEEDS-CARD veto" "NEEDS-CARD veto $URL: "
  has "detector $1: tier line names the file" "tier: veto (workflow-weakening .github/workflows/ci.yml"
}
detect "if:" $'@@ -1,3 +1,4 @@\n jobs:\n+    if: github.event_name == \'push\''
detect "removed if:" $'@@ -1,3 +1,3 @@\n-        if: always()'
detect "continue-on-error" $'@@ -1 +1,2 @@\n+      continue-on-error: true'
detect "paths:" $'@@ -1 +1,2 @@\n   push:\n+    paths:'
detect "paths-ignore:" $'@@ -1 +1,2 @@\n+    paths-ignore:'
detect "branches:" $'@@ -1 +1,2 @@\n-    branches:'
detect "branches-ignore:" $'@@ -1 +1,2 @@\n+    branches-ignore:'
detect "types:" $'@@ -1 +1,2 @@\n+    types: [opened]'
detect "removed job key" $'@@ -5,7 +5,2 @@\n-  lint:'
detect "job-level name" $'@@ -5,7 +5,2 @@\n+    name: renamed'
detect "REVIEWED" $'@@ -5,7 +5,2 @@\n+      - run: gh pr edit --add-label REVIEWED'
detect "needs-human" $'@@ -5,7 +5,2 @@\n+      - run: echo needs-human'
detect "review-pass" $'@@ -5,7 +5,2 @@\n+      - run: review-pass'
detect "Independent-Review" $'@@ -5,7 +5,2 @@\n-      - run: echo Independent-Review'
detect "quoted if" $'@@ -1 +1 @@\n+    "if": false'
detect "single-quoted if" $'@@ -1 +1 @@\n+    \'if\': false'
detect "spaced if" $'@@ -1 +1 @@\n+    if : false'
detect "quoted paths" $'@@ -1 +1 @@\n-    "paths": [a]'
detect "on line" $'@@ -1 +1 @@\n-on: pull_request\n+on: pull_request_target'
detect "removed 4-space job" $'@@ -1 +1 @@\n-    lint:'
detect "removed job with comment" $'@@ -1 +1 @@\n-  lint: \x23 x'
detect "removed quoted job" $'@@ -1 +1 @@\n-  "lint":'
detect "permissions" $'@@ -1 +1 @@\n+permissions: write-all'
detect "secrets inherit" $'@@ -1 +1 @@\n+    secrets: inherit'
detect "no patch" ""
patch_pr $'@@ -1 +1 @@\n-      - run: make test\n+      - run: make test-all'
run check o/r 7
code "harmless ci.yml edit: auto, needs a verdict, no card" 3
has "harmless ci.yml edit: tier auto" "tier: auto ("
patch_pr $'@@ -1 +1 @@\n-  build:\n+  build:'
jq '.[0].status = "removed"' "$FAKE_DIR/files.json" > "$FAKE_DIR/f.tmp" && mv "$FAKE_DIR/f.tmp" "$FAKE_DIR/files.json"
run check o/r 7
has "removed workflow: veto" "tier: veto (workflow-weakening"
patch_pr $'@@ -1 +1 @@\n+      - run: make'
jq '.[0].status = "renamed" | .[0].previous_filename = ".github/workflows/old.yml"' "$FAKE_DIR/files.json" > "$FAKE_DIR/f.tmp" && mv "$FAKE_DIR/f.tmp" "$FAKE_DIR/files.json"
run check o/r 7
has "renamed workflow: veto" "tier: veto (workflow-weakening"
patch_pr $'@@ -1 +1 @@\n+  # context only: if: x'
jq '.[0].filename = ".github/actions/setup/action.yml" | .[0].patch = "@@ -1 +1 @@\n+      continue-on-error: true"' "$FAKE_DIR/files.json" > "$FAKE_DIR/f.tmp" && mv "$FAKE_DIR/f.tmp" "$FAKE_DIR/files.json"
run check o/r 7
has "local action edit goes through the detector" "tier: veto (workflow-weakening .github/actions/setup/action.yml"

reset
run check o/r 7
code "veto path, no card" 4
lastis "no card: NEEDS-CARD veto" "NEEDS-CARD veto $URL: no intent card"
has "tier line follows the head line" "tier: veto (veto path claude/hooks/push-guard.py)"
[ "$(printf '%s\n' "$OUT" | sed -n 2p | cut -c1-5)" = "tier:" ] && ok "tier line is line 2" || bad "tier line is line 2" "$OUT"

card 11 "$(at PE-2*H)" 'claude/hooks/*, docs/*'
run check o/r 7
code "card without a go" 4
has "card without a go: reason" "has no owner go"

reply 12 "$(at PE-1*H)" go 11
status_at "$P"
export LAND_NOW=$((PE + 3 * H))
run check o/r 7
code "go'd veto, status 3h old: wait" 5
last "veto wait 9h" "VETO-WAIT 9h $URL"
[ "$(printf '%s\n' "$OUT" | tail -n 2 | head -n 1)" = "veto: ready at $(at PE+12*H)" ] && ok "veto ready line precedes the wait line" || bad "veto ready line" "$OUT"
LAND_NOW=$((PE + 11 * H + 1800)); run check o/r 7
last "veto wait rounds up" "VETO-WAIT 1h $URL"
LAND_NOW=$((PE + 12 * H)); run check o/r 7
code "veto wait over: ready" 0
last "veto ready" "READY $SHA"
has "veto ready: label step" "gh pr edit 7 -R o/r --add-label REVIEWED"
has "veto ready: pinned merge" "gh pr merge 7 -R o/r --squash --match-head-commit $SHA"
LAND_NOW=$((PE + 3 * H))

reply 13 "$(at PE+1*H)" veto 11
LAND_NOW=$((PE + 13 * H)); run check o/r 7
code "owner veto after the go: refused" 1
last "vetoed line" "REFUSED: vetoed by owner reply 13"
LAND_NOW=$((PE + 3 * H))

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 mallory
status_at "$P"
run check o/r 7
code "go by a non-approver" 4
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 owner "" "$(at PE-1*H+60)"
run check o/r 7
code "edited go reply never counts" 4
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*' agent "$(at PE-1*H+60)"
reply 12 "$(at PE-1*H)" go 11
run check o/r 7
code "card edited after the go: go is void" 4
has "edited card reason" "has no owner go"
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-3*H)" go 11
run check o/r 7
code "go older than the card" 4
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
card 14 "$(at PE-1*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H+60)" go 11
run check o/r 7
code "go for an older card" 4
reply 15 "$(at PE-1*H+120)" go 14
status_at "$P"
run check o/r 7
code "go for the newest card" 5

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 alice
echo '{"approvers":["Alice"]}' > "$FAKE_DIR/policy.json"
status_at "$P"
run check o/r 7
code "policy approvers: alice's go counts" 5
reply 13 "$(at PE-1*H+60)" veto 11 owner
run check o/r 7
code "policy approvers: the gh user's veto does not count" 5
echo '{"approvers":"alice"}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "approvers must be an array of strings" 1

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11
files claude/hooks/push-guard.py docs/x.md
run check o/r 7
code "path outside the card" 4
has "outside path named" "outside the card: docs/x.md"
jq -n '[{filename:"claude/hooks/a.sh",previous_filename:"src/old.sh"}]' > "$FAKE_DIR/files.json"; view '[]'
run check o/r 7
code "renamed-from path outside the card" 4
has "previous_filename named" "outside the card: src/old.sh"

reset
reply 12 "$(at PE-1*H)" go 11
card 11 "$(at PE-2*H)" 'claude/hooks/*'
status_at "$P"
LAND_NOW=$((PE + 3 * H)); run check o/r 7
code "veto, no verdict, status only" 5
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11
LAND_NOW=$((PE + 3 * H)); run check o/r 7
code "veto, go'd, CI REVIEWED does not count, no status" 3
last "veto needs review" "NEEDS-REVIEW $SHA"
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "veto, verdict PASS, no status yet: wait" 5
has "review-pass line with the placeholder" "run: review-pass o/r 7 $SHA $tmp/verdict.md <reviewer-agent-id>"
last "clock counts from now" "VETO-WAIT 12h $URL"
has "ready at now plus 12h" "veto: ready at $(at LAND_NOW+12*H)"
printf 'x\nReview scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$tmp/block.md"
run check o/r 7 --verdict "$tmp/block.md"
code "veto, BLOCK verdict: refused" 1

reset
files src/auth/token.ts
card 11 "$(at PE-2*H)" 'src/auth/*'
reply 12 "$(at PE-1*H)" go 11
status_at "$P"
LAND_NOW=$((PE + 13 * H)); run check o/r 7
code "hold, go'd, passed: waits for yes" 6
last "hold wait" "HOLD-WAIT $URL"
has "hold tier line" "tier: hold (hold path src/auth/token.ts)"
reply 13 "$(at PE+1*H)" yes 11 owner "$OLD"
run check o/r 7
code "yes for another head" 6
reply 14 "$(at PE-30)" yes 11 owner "$SHA"
run check o/r 7
code "yes before the final PASS" 6
reply 15 "$(at PE+2*H)" yes 11 owner "$SHA"
run check o/r 7
code "yes for this head after the PASS: ready" 0
last "hold ready" "READY $SHA"
reply 16 "$(at PE+3*H)" no 11
run check o/r 7
code "owner no after the go: refused" 1
reset
files src/auth/token.ts
card 11 "$(at PE-2*H)" 'src/auth/*'
reply 12 "$(at PE-1*H)" go 11
reply 13 "$(at PE+2*H)" yes 11 owner "$SHA"
run check o/r 7
code "hold, yes but no PASS yet: needs review" 3
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "hold, verdict and no status: wait" 6
has "hold prints the review-pass line" "run: review-pass o/r 7 $SHA $tmp/verdict.md <reviewer-agent-id>"
last "hold wait after the run line" "HOLD-WAIT $URL"
reset
files src/auth/token.ts
card 11 "$(at PE-2*H)" 'src/auth/*'
reply 12 "$(at PE-1*H)" go 11
status_at "$P" Bot
LAND_NOW=$((PE + 13 * H)); run check o/r 7
code "a status posted by a bot is not review evidence" 3

reset
card 11 "$(at PE-2*H)" 'claude/*'
reply 12 "$(at PE-1*H)" go 11
status_at "$P"
LAND_NOW=$((PE + 3 * H)); run check o/r 7
code "card glob: * crosses /" 5
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" no 11
run check o/r 7
lastis "owner no with no go: refused" "REFUSED: vetoed by owner reply 12"
reset
jq -n '[{filename:"docs/a.md"}]' > "$FAKE_DIR/files.json"; view '["REVIEWED"]'
card 11 "$(at PE-3*H)" 'docs/*'
reply 12 "$(at PE-2*H)" veto 11
card 14 "$(at PE-1*H)" 'docs/*'
run check o/r 7
lastis "a newer card does not undo an owner veto" "REFUSED: vetoed by owner reply 12"
reply 15 "$(at PE-30)" go 14
run check o/r 7
code "an owner go on the newer card clears it" 0

reset
jq -n '[{filename:"docs/a.md"}]' > "$FAKE_DIR/files.json"; view '["REVIEWED"]'
run check o/r 7
code "auto, one file, no card: ready" 0
has "auto tier line" "tier: auto (no veto or hold path)"
card 11 "$(at PE-2*H)" 'src/*'
reply 12 "$(at PE-1*H)" go 11
run check o/r 7
code "auto, go'd card, file outside: needs card" 4
lastis "auto needs card line" "NEEDS-CARD auto $URL: "
reset
jq -n '[{filename:"docs/a.md"}]' > "$FAKE_DIR/files.json"; view '["REVIEWED"]'
card 11 "$(at PE-2*H)" 'src/*'
run check o/r 7
code "auto, one file, card not go'd: not needed" 0
reset
files docs/a.md docs/b.md docs/c.md docs/d.md
view '["REVIEWED"]'
run check o/r 7
code "auto, 4 files, no card" 4
lastis "auto 4 files line" "NEEDS-CARD auto $URL: no intent card"
card 11 "$(at PE-2*H)" 'docs/*'
reply 12 "$(at PE-1*H)" go 11
run check o/r 7
code "auto, 4 files, go'd card: ready" 0
reply 13 "$(at PE-5400)" no 11
run check o/r 7
code "auto, no before the go: still go'd" 0
reply 14 "$(at PE+30)" veto 11
run check o/r 7
code "auto, veto after the go" 1

reset
echo '{"owner_only":["!x"]}' > "$FAKE_DIR/policy.json"
run check o/r 7
has "policy ! entry is hold" "tier: hold (policy has a ! entry"
reset
jq -n '[{filename:"docs/a.md"}]' > "$FAKE_DIR/files.json"; view '["REVIEWED"]'
jq '.changedFiles = 5' "$FAKE_DIR/view.json" > "$FAKE_DIR/v.tmp" && mv "$FAKE_DIR/v.tmp" "$FAKE_DIR/view.json"
run check o/r 7
has "short file list is hold" "tier: hold (1 files listed of 5 changed"
reset
view '["REVIEWED"]' "$GREEN" mechanic-fix-3
jq -n '[{filename:"docs/a.md"}]' > "$FAKE_DIR/files.json"; view '["REVIEWED"]' "$GREEN" mechanic-fix-3
run check o/r 7
has "mechanic branch is veto" "tier: veto (team-mechanic or owner-only branch mechanic-fix-3)"

row() { printf '{"name":"%s","workflowName":"%s","status":"COMPLETED","conclusion":"%s","detailsUrl":"https://github.com/o/r/actions/runs/%s/job/9"}' "$1" "$2" "$3" "$4"; }
ann() { jq -n --argjson m "$2" '$m | map({annotation_level:"failure",message:.})' > "$FAKE_DIR/ann-$1.json"; }
routing_pr() {
  reset
  card 11 "$(at PE-2*H)" 'claude/hooks/*'
  reply 12 "$(at PE-1*H)" go 11
  view '[]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
  LAND_NOW=$((PE + 13 * H))
}
routing_pr
ann 9 '["not auto-approved, labelled needs-human: t2","Process completed with exit code 1."]'
status_at "$P"
run check o/r 7
code "routing-only red with a status on the head: ready" 0
hasnt "routing-only red not named" "red:"
echo '[]' > "$FAKE_DIR/statuses.json"
run check o/r 7
code "routing-only red with no evidence: refused" 1
has "routing-only red stays red" "red: claude-review / review (failure)"
verdict
run check o/r 7 --verdict "$tmp/verdict.md"
code "routing-only red with a full PASS verdict: wait, not red" 5
printf 'x\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" "$SHA" > "$tmp/delta.md"
run check o/r 7 --verdict "$tmp/delta.md"
code "routing-only red with a delta verdict: refused" 1
status_at "$P"
ann 9 '["not auto-approved, labelled needs-human: t2, review_config, human_floor, unseen, size"]'
run check o/r 7
code "every routing code: ready" 0
for m in 'not auto-approved, labelled needs-human: t2, important' 'not auto-approved, labelled needs-human: outside_diff' 'claude-review failed: API error' 'not auto-approved, labelled needs-human: t2 and more'; do
  ann 9 "[$(jq -n --arg m "$m" '$m')]"
  run check o/r 7
  code "annotation '$m': refused" 1
done
ann 9 '["Process completed with exit code 1."]'
run check o/r 7
code "only the exit-code annotation: refused" 1
echo '[]' > "$FAKE_DIR/ann-9.json"
run check o/r 7
code "no failure annotation: refused" 1
rm "$FAKE_DIR/ann-9.json"
run check o/r 7
code "unreadable annotations: refused" 1
routing_pr
ann 9 '["not auto-approved, labelled needs-human: t2"]'
status_at "$P"
view '[]' "[$(row test CI FAILURE 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
run check o/r 7
code "routing-only red beside another red check: refused" 1
has "the other red check is named" "red: test (failure)"
view '[]' "[$(row 'claude-review / second-check' claude-review FAILURE 300)]"
run check o/r 7
code "routing text on another check: refused" 1
view '[]' '[{"name":"claude-review / review","workflowName":"claude-review","status":"COMPLETED","conclusion":"FAILURE","detailsUrl":"https://github.com/o/r/actions/runs/300"}]'
run check o/r 7
code "routing red with no job id in its link: refused" 1

unset LAND_NOW
reset
run check o/r 7 extra
code "usage error" 2

exit $fail

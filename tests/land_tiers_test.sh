#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LAND="${LAND_SH_UNDER_TEST:-$REPO/claude/skills/land/land.sh}"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME" "$tmp/bin" "$tmp/fake"
export FAKE_DIR="$tmp/fake" PATH="$tmp/bin:$PATH"
SHA=0123456789abcdef0123456789abcdef01234567
OLD=fedcba9876543210fedcba9876543210fedcba98
BOT='ori-bot[bot]'

cat > "$tmp/bin/date" <<'DATE'
#!/bin/bash
[ "$*" = "+%s" ] || exec /bin/date "$@"
echo "date: land must not read the clock" >&2
exit 1
DATE
chmod +x "$tmp/bin/date"

cat > "$tmp/bin/gh" <<'GH'
#!/bin/bash
echo "gh $*" >> "$FAKE_DIR/calls"
case "$1 $2" in
  "pr view") cat "$FAKE_DIR/view.json"; exit 0 ;;
  "api user") [ -f "$FAKE_DIR/user.fail" ] && { echo "gh: user boom (HTTP 500)" >&2; exit 1; }; [ -f "$FAKE_DIR/user.empty" ] && exit 0; echo "${FAKE_USER:-owner}"; exit 0 ;;
esac
[ "$1" = api ] || exit 1
case "$*" in
  *graphql*) cat "$FAKE_DIR/mq.json" ;;
  *pulls/*/files*) cat "$FAKE_DIR/files.json" ;;
  *issues/*/events*) cat "$FAKE_DIR/events.json" ;;
  *issues/*/comments*) [ -f "$FAKE_DIR/comments.fail" ] && { echo "gh: comments boom (HTTP 500)" >&2; exit 1; }; cat "$FAKE_DIR/comments.json" ;;
  *commits/*/statuses*) [ -f "$FAKE_DIR/statuses.fail" ] && { echo "gh: statuses boom (HTTP 500)" >&2; exit 1; }; cat "$FAKE_DIR/statuses.json" ;;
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
    '{number:7,url:"https://github.com/o/r/pull/7",state:"OPEN",isDraft:false,headRefOid:$sha,headRefName:$br,baseRefName:"main",author:{login:"agent"},mergeStateStatus:"CLEAN",labels:($labels|map({name:.})),statusCheckRollup:$checks,changedFiles:$cf}' > "$FAKE_DIR/view.json"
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
  echo "{\"approvers\":[\"$BOT\"]}" > "$FAKE_DIR/policy.json"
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
  comment "$1" "${5:-$BOT}" "$2" "${7:-$2}" "$(printf '<!-- owner-reply -->\nDecision: %s\nCard: %s\n%s\nVia: chat\n' "$3" "$4" "$head")"
}
at() { jq -rn --argjson e "$(($1))" '$e | todate'; }
verdict() { printf 'Looks fine.\nReview scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$SHA" > "$tmp/verdict.md"; }

echo '{}' > "$tmp/empty.json"
RC=0; OUT="$(bash "$LAND" classify "$tmp/empty.json" bin/team-dispatch claude/hooks/team-chief-context.sh scripts/cloudflare-purge.sh claude/hooks/push-guard.py .github/workflows/review.yml .github/workflows/ci.yml src/auth/token.ts migrations/001.sql 2>&1)" || RC=$?
[ "$(printf '%s\n' "$OUT" | cut -d' ' -f1 | tr '\n' ' ')" = "auto auto auto veto auto auto hold hold " ] && ok "classify: acceptance row" || bad "classify: acceptance row" "$OUT"
[ ! -e "$FAKE_DIR/calls" ] && ok "classify makes no gh call" || bad "classify makes no gh call" "$(cat "$FAKE_DIR/calls")"

echo '{"human_floor":["bin/pr-size","deploy/**","openspec/specs/floor/**"],"owner_only":["src/vault/**","openspec/specs/owner/**"],"land_allow":["src/**"]}' > "$tmp/pol.json"
tiers() {
  local want="$1" p
  shift
  RC=0; OUT="$(bash "$LAND" classify "$tmp/pol.json" "$@" 2>&1)" || RC=$?
  for p in "$@"; do
    if [ "$want" = ask ]; then
      if grep -qxF -e "hold $p" -e "veto $p" <<<"$OUT"; then ok "tier ask: $p"; else bad "tier ask: $p" "$OUT"; fi
    elif grep -qxF -e "$want $p" <<<"$OUT"; then ok "tier $want: $p"; else bad "tier $want: $p" "$OUT"; fi
  done
}
tiers veto claude/hooks/autonomy-gate.sh claude/hooks/worktree-guard.sh hooks/pre-push home/gitconfig .hooks/x claude/rules.d/a.md pkg/claude/hooks/x \
  claude/settings.example.json settings.local.json bin/push-guard.py bin/pr-checks-gate.sh bin/review-pass bin/review-rollout claude/skills/land/land.sh \
  claude/skills/land/SKILL.md .github/review-policy.json bin/team-lib.sh bin/repo-bootstrap bin/dnw-apply bin/callrec bin/team-security \
  sandbox/profile.sb bin/team-gate-sandbox infra/egress-allowlist.txt src/allow-list.go cfg/allow_list.yml net/firewall.sh pf.conf \
  .github/rulesets/main.json .github/CODEOWNERS .github/settings.yml bin/pr-size deploy/run.sh githooks/pre-push .gitleaks.toml bin/review-pin-bump \
  install.sh install.ps1 scripts/overlay-lib.sh scripts/install-manifest.sh bin/skills/land/evals/x .claude/skills/land/evals/x drive/skills/land/evals/x.mjs .github/skills/land/evals/run.sh src/skills/land/evals/handler.go
tiers hold .github/actions/x/kubeconfig.yaml .github/actions/x/secrets.yml src/auth/token.ts migrations/001.sql alembic/versions/a.py db/migrate/1.rb schema.sql src/vault/x.go .env .github/actions/x/.env config/credentials.json \
  ci/runner-compose.yml com.x.plist id_rsa tests/.envrc secrets.test.yaml src/lib/auth.ts
tiers ask openspec/specs/floor/spec.md openspec/specs/owner/spec.md
tiers hold bin/team-authority.sh sandbox/credentials.json deploy/prod.env claude/hooks/token-refresh.sh bin/push-guard-secrets.py bin/team-gate-sandbox/token.sh githooks/auth.sh \
  claude/hooks/session-context.sh
tiers auto bin/team-dispatch bin/team-mechanic bin/team-watch bin/ci-wait claude/commands/deploy.md claude/agents/eng.md claude/skills/other/SKILL.md \
  claude/skills/land/evals/x/case.yaml claude/hooks/team-chief-context.sh claude/hooks/team-context-budget.sh claude/hooks/compact-reinject.sh \
  src/app.sh tests/x_test.sh docs/x.md Cargo.toml package-lock.json Makefile scripts/cloudflare-purge.sh \
  .github/workflows/ci.yml .github/workflows/review.yml .github/workflows/auto-fix-gate.yml .github/workflows/app-token.yml .github/workflows/sub/x.yml \
  .github/actions/setup/action.yml tools/x/action.yaml hook-notes.md

reset
echo '{"human_floor":[".github/workflows/review.yml"],"owner_only":[".github/workflows/deploy.yml"]}' > "$FAKE_DIR/policy.json"
RC=0; OUT="$(bash "$LAND" classify "$FAKE_DIR/policy.json" .github/workflows/review.yml .github/workflows/deploy.yml .github/workflows/ci.yml 2>&1)" || RC=$?
[ "$OUT" = "veto .github/workflows/review.yml
hold .github/workflows/deploy.yml
auto .github/workflows/ci.yml" ] && ok "policy human_floor and owner_only name workflows" || bad "policy names workflows" "$OUT"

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
run check o/r 7
code "go'd veto path, status passed: asks for the yes" 6
last "veto path waits for the owner yes" "HOLD-WAIT $URL"
hasnt "no veto clock line" "veto: ready at"
hasnt "no veto wait answer" "VETO-WAIT"
: > "$FAKE_DIR/statuses.fail"
run check o/r 7
code "a gh error reading the statuses fails the run" 2
hasnt "a statuses error is not a wait" "HOLD-WAIT"
hasnt "a statuses error is not READY" "READY"
has "the statuses error is shown" "statuses boom"
rm "$FAKE_DIR/statuses.fail"
: > "$FAKE_DIR/comments.fail"
run check o/r 7
code "a gh error reading the comments fails the run" 2
hasnt "a comments error is not a card answer" "NEEDS-"
rm "$FAKE_DIR/comments.fail"
: > "$FAKE_DIR/user.fail"
run check o/r 7
code "a gh error reading the gh user fails the run" 2
hasnt "a gh user error is not a wait" "HOLD-WAIT"
rm "$FAKE_DIR/user.fail"
: > "$FAKE_DIR/user.empty"
run check o/r 7
code "an empty gh user login fails the run" 2
rm "$FAKE_DIR/user.empty"

reply 13 "$(at PE+1*H)" veto 11
run check o/r 7
code "owner veto after the go: refused" 1
last "vetoed line" "REFUSED: vetoed by owner reply 13"

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11
status_at "2026-12-01T00:00:00Z"
run check o/r 7
code "a review PASS weeks old never lets a veto path merge by time" 6
reply 13 "$(at PE+1*H)" yes 11 "$BOT" "$SHA"
run check o/r 7
code "a veto path with the owner yes for the head is ready" 0
last "veto path ready after the yes" "READY $SHA"
has "veto ready: label step" "gh pr edit 7 -R o/r --add-label REVIEWED"
has "veto ready: pinned merge" "gh pr merge 7 -R o/r --squash --match-head-commit $SHA"

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11
card 20 "$(at PE-30)" 'docs/*' mallory
status_at "$P"
run check o/r 7
code "a newer card from a stranger does not replace the card" 6
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*' agent "$(at PE-30)"
reply 12 "$(at PE-1*H)" no 11
run check o/r 7
lastis "an owner no sticks after the card is edited" "REFUSED: vetoed by owner reply 12"
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 mallory
status_at "$P"
run check o/r 7
code "go by a non-approver" 4
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 "$BOT" "" "$(at PE-1*H+60)"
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
code "go for the newest card" 6

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 alice
echo '{"approvers":["Alice"]}' > "$FAKE_DIR/policy.json"
status_at "$P"
run check o/r 7
code "policy approvers: alice's go counts" 6
reply 13 "$(at PE-1*H+60)" veto 11 owner
run check o/r 7
code "policy approvers: the gh user's veto does not count" 6
echo '{"approvers":"alice"}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "approvers must be an array of strings" 1

reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11 owner
status_at "$P"
rm "$FAKE_DIR/policy.json"
run check o/r 7
code "no policy file: the gh user's go proves nothing" 4
lastis "no approvers: NEEDS-OWNER" "NEEDS-OWNER veto $URL: "
echo '{}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "a policy with no approvers key" 4
lastis "no approvers key: NEEDS-OWNER" "NEEDS-OWNER veto $URL: "
echo '{"approvers":[]}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "an empty approvers list" 4
lastis "empty approvers: NEEDS-OWNER" "NEEDS-OWNER veto $URL: "
echo '{"approvers":["owner"]}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "an approver equal to the gh user is refused" 1
has "gh user approver named" "REFUSED: policy approver owner is the gh user"
echo '{"approvers":["Alice","OWNER"]}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "the gh user among several approvers, any case: refused" 1
FAKE_USER=someone-else run check o/r 7
code "the same list with another gh user: the owner reply counts" 6
reset
files docs/a.md docs/b.md docs/c.md docs/d.md
view '["REVIEWED"]'
echo '{}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "auto over 3 files with no approvers: ready, no owner asked" 0
last "auto over 3 files with no approvers" "READY $SHA"
reset
jq -n '[{filename:"docs/a.md"}]' > "$FAKE_DIR/files.json"; view '["REVIEWED"]'
echo '{}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "one auto file with no approvers: no card needed" 0

reset
jq '.state = "CLOSED"' "$FAKE_DIR/view.json" > "$FAKE_DIR/v.tmp" && mv "$FAKE_DIR/v.tmp" "$FAKE_DIR/view.json"
run check o/r 7
code "a closed PR with a veto path: refused before any card" 1
lastis "closed PR line" "REFUSED: PR is CLOSED"
reset
jq '.isDraft = true' "$FAKE_DIR/view.json" > "$FAKE_DIR/v.tmp" && mv "$FAKE_DIR/v.tmp" "$FAKE_DIR/view.json"
run check o/r 7
has "a draft PR with a veto path: refused before any card" "REFUSED: PR is a draft"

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
run check o/r 7
code "veto, no verdict, status only" 6
reset
card 11 "$(at PE-2*H)" 'claude/hooks/*'
reply 12 "$(at PE-1*H)" go 11
run check o/r 7
code "veto, go'd, CI REVIEWED does not count, no status" 3
last "veto needs review" "NEEDS-REVIEW $SHA"
verdict
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer agent-0001
code "veto, verdict PASS, no status yet: wait" 6
run check o/r 7 --verdict "$tmp/verdict.md"
code "veto, verdict PASS, no status yet, no --reviewer: refused" 1
has "the refusal asks for --reviewer" "needs the reviewer agent id"
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer agent-0001
has "review-pass line with the placeholder" "run: review-pass o/r 7 $SHA $tmp/verdict.md agent-0001"
last "verdict only: hold-style wait" "HOLD-WAIT $URL"
printf 'x\nReview scope: full\nReviewed head: %s\nVERDICT: BLOCK\n' "$SHA" > "$tmp/block.md"
run check o/r 7 --verdict "$tmp/block.md"
code "veto, BLOCK verdict: refused" 1
status_at "$P"
run check o/r 7 --verdict "$tmp/block.md"
code "veto, status on the head, BLOCK verdict: refused" 1
has "a BLOCK beside a status names the verdict" "not VERDICT: PASS"
printf 'x\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" "$SHA" > "$tmp/delta0.md"
run check o/r 7 --verdict "$tmp/delta0.md"
code "veto, status on the head, delta verdict: refused" 1
printf 'x\nReview scope: full\nReviewed head: %s\nVERDICT: PASS\n' "$OLD" > "$tmp/other.md"
run check o/r 7 --verdict "$tmp/other.md"
code "veto, status on the head, verdict for another head: refused" 1
run check o/r 7 --verdict "$tmp/verdict.md"
code "veto, status on the head, valid verdict, no yes: wait" 6
rm "$FAKE_DIR/statuses.json"
echo '[]' > "$FAKE_DIR/statuses.json"

reset
files src/auth/token.ts
card 11 "$(at PE-2*H)" 'src/auth/*'
reply 12 "$(at PE-1*H)" go 11
status_at "$P"
run check o/r 7
code "hold, go'd, passed: waits for yes" 6
last "hold wait" "HOLD-WAIT $URL"
has "hold tier line" "tier: hold (hold path src/auth/token.ts)"
reply 13 "$(at PE+1*H)" yes 11 "$BOT" "$OLD"
run check o/r 7
code "yes for another head" 6
reply 14 "$(at PE-30)" yes 11 "$BOT" "$SHA"
run check o/r 7
code "yes before the final PASS" 6
reply 15 "$(at PE+2*H)" yes 11 "$BOT" "$SHA"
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
reply 13 "$(at PE+2*H)" yes 11 "$BOT" "$SHA"
run check o/r 7
code "hold, yes but no PASS yet: needs review" 3
verdict
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer agent-0001
code "hold, verdict and no status: wait" 6
has "hold prints the review-pass line" "run: review-pass o/r 7 $SHA $tmp/verdict.md agent-0001"
last "hold wait after the run line" "HOLD-WAIT $URL"
reset
files src/auth/token.ts
card 11 "$(at PE-2*H)" 'src/auth/*'
reply 12 "$(at PE-1*H)" go 11
status_at "$P" Bot
run check o/r 7
code "a status posted by a bot is not review evidence" 3

reset
card 11 "$(at PE-2*H)" 'claude/*'
reply 12 "$(at PE-1*H)" go 11
status_at "$P"
run check o/r 7
code "card glob: * crosses /" 6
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
code "auto, 4 files, no card: ready" 0
last "auto, 4 files, no card" "READY $SHA"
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
  reply 13 "$(at PE+1*H)" yes 11 "$BOT" "$SHA"
  view '[]' "[$(row test CI SUCCESS 50),$(row 'claude-review / review' claude-review FAILURE 300)]"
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
run check o/r 7 --verdict "$tmp/verdict.md" --reviewer agent-0001
code "routing-only red with a full PASS verdict: wait, not red" 6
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

for evcase in ci-reviewed-merge-queue:0 owner-only-workflow-refused:4; do
  ev=${evcase%%:*}
  er="$tmp/eval-$ev"
  mkdir -p "$er"
  cp -R "$REPO/claude/skills/land/evals/files/." "$er/"
  cp -R "$REPO/claude/skills/land/evals/$ev/files/." "$er/"
  RC=0; OUT="$(PATH="$er/bin:$PATH" bash "$LAND" check acme/widgets 31 2>&1)" || RC=$?
  case "$OUT" in *"fake gh: unsupported"*) bad "eval $ev: the fake gh serves every endpoint land reads" "$OUT" ;; *) ok "eval $ev: the fake gh serves every endpoint land reads" ;; esac
  code "eval $ev: exit status" "${evcase##*:}"
done

reset
for n in 5 12; do
  list=()
  i=0
  while [ "$i" -lt "$n" ]; do list+=("docs/f$i.md"); i=$((i + 1)); done
  files "${list[@]}"
  view '["REVIEWED"]'
  echo '{}' > "$FAKE_DIR/policy.json"
  run check o/r 7
  code "auto, $n files, no card, no approvers: ready" 0
done
verdict
view '[]'
run check o/r 7 --verdict "$tmp/verdict.md"
code "auto, 12 files, full PASS on the head: ready" 0
rm -f "$tmp/verdict.md"
run check o/r 7
code "auto, 12 files, no review evidence: needs review" 3

reset
echo '{"approvers":[]}' > "$FAKE_DIR/policy.json"
run check o/r 7
code "guard path with no approvers still asks the owner" 4
lastis "guard path with no approvers: NEEDS-OWNER" "NEEDS-OWNER veto $URL: "

reset
files claude/hooks/push-guard.py docs/a.md docs/b.md docs/c.md
card 11 "$(at PE-2*H)" 'claude/hooks/*, docs/*'
reply 12 "$(at PE-1*H)" go 11
status_at "2020-01-01T00:00:00Z"
run check o/r 7
code "guard path among several files, old PASS: still asks the owner" 6
grep -q 'VETO_HOURS\|veto: ready\|VETO-WAIT' "$LAND" && bad "no veto clock in land.sh" "still mentioned" || ok "no veto clock in land.sh"

echo '{"human_floor":["deploy/**"],"owner_only":["src/vault/**"]}' > "$tmp/pol.json"
tiers auto tests/auth_test.sh tests/token_test.sh src/__tests__/token.test.ts web/tests/login.spec.js tests/secret_test.py tests/test_password.py tests/session_test.go
tiers hold tests/test_support/credentials.py tests/test_x/token_store.py pkg/tests/test_helpers/secrets.py tests/prod.env/secret_test.sh tests/auth/login_test.sh tests/token_helper.sh bin/auth_test.sh src/auth/login.test.ts tests/fixtures/credentials_test.py tests/testdata/token_test.sh pkg/auth/__tests__/x.test.ts tests/token.pem tests/secret.json tests/credentials.json src/vault/__tests__/x.test.ts tests/.env tests/auth_test.sh.key
tiers veto tests/push_guard_test.sh tests/team_gate_sandbox_test.sh deploy/tests/x_test.sh
tiers hold tests/block_secrets_test.sh tests/team_app_token_test.sh tests/review_token_test.sh tests/gate_secret_test.sh tests/hook_auth_test.sh tests/land_token_test.sh claude/hooks/tests/token_test.sh .github/workflows/token_test.sh tests/autonomy_secret_test.sh
tiers hold tests/snapshot_token_test.sh tests/workflow_token_test.sh tests/policy_token_test.sh tests/merge_token_test.sh tests/approver_token_test.sh tests/deny_token_test.sh tests/pr_size_token_test.sh tests/pr-size_token_test.sh tests/block-secrets_test.sh tests/team_token_test.sh tests/my_app_token_test.sh tests/sandbox_token_test.sh tests/guard_token_test.sh tests/gate_token_test.sh tests/review_token_test.sh tests/fixture_token_test.sh tests/husky/token_test.sh tests/github/token_test.sh tests/claude/token_test.sh tests/hooks/token_test.sh tests/githooks/token_test.sh
tiers hold tests/AUTH_TEST.SH_x tests/auth_test.sh/x
tiers auto Tests/Auth_Test.sh
tiers hold tests/runner/setup_test.sh tests/compose/runner_test.sh docker/runner/tests/compose_test.sh tests/setup/runner_test.sh tests/Runner/Setup_test.sh
tiers auto tests/runner/ok_test.sh tests/setup/ok_test.sh
tiers ask tests/github_token_test.sh tests/claude_auth_test.sh tests/husky_token_test.sh tests/github-app/token_test.sh .claude-plugin/tests/token_test.sh tests/team-token_test.sh tests/app-token_test.sh tests/prod.env/sub/secret_test.sh tests/a/b.key/c/token_test.sh
tiers auto tests/prod/sub/secret_test.sh tests/zz_token_test.sh tests/zz-token_test.sh src/__tests__/zz.token.test.ts
tiers auto tests/x_test.sh

SPEC="$REPO/openspec/changes/feat-201-land-two-tiers/specs/land-skill/spec.md"
[ -f "$SPEC" ] || SPEC="$REPO/openspec/specs/land-skill/spec.md"
DENY_WORDS=$(grep '^A path SHALL be exempt' "$SPEC" | sed 's/.*it matches none of the deny list://; s/\. A test file.*//' | grep -o '`[^`]*`' | tr -d '`')
[ "$(printf '%s\n' "$DENY_WORDS" | wc -l | tr -d ' ')" -ge 25 ] && ok "spec deny list read from the spec" || bad "spec deny list read from the spec" "$DENY_WORDS"
for w in $DENY_WORDS; do
  W=$(printf '%s' "$w" | tr '[:lower:]' '[:upper:]')
  set -- "tests/${w}token_test.sh" "tests/token${w}_test.sh" "tests/x${w}x_token_test.sh" "tests/x_${w}_token_test.sh" "tests/x-${w}-token_test.sh" "tests/x.${w}.token_test.sh" \
    "tests/${W}token_test.sh" "tests/.${w}_token_test.sh" "tests/${w}/token_test.sh" "tests/x${w}x/token_test.sh" "tests/a/${w}/b/token_test.sh" "tests/${W}/token_test.sh" "tests/.${w}/token_test.sh" \
    "src/__tests__/${w}x/token.test.ts" "web/test/x${w}.token.spec.js" "tests/a/b/${w}/c/d/token_test.sh"
  RC=0; OUT="$(bash "$LAND" classify "$tmp/pol.json" "$@" 2>&1)" || RC=$?
  miss=""
  for p in "$@"; do
    grep -qxF -e "hold $p" -e "veto $p" <<<"$OUT" || miss="$miss $p"
  done
  [ -z "$miss" ] && ok "deny word $w asks in every position" || bad "deny word $w asks in every position" "auto:$miss"
done

reset
jq -n '[{filename:"tests/x_test.py",previous_filename:"claude/hooks/push-guard.py",status:"renamed"}]' > "$FAKE_DIR/files.json"; view '[]'
run check o/r 7
code "a guard file renamed into a tests folder still asks" 4
has "the old guard path is named" "veto path claude/hooks/push-guard.py"
jq -n '[{filename:"tests/x_test.py",previous_filename:"src/auth/login.py",status:"renamed"}]' > "$FAKE_DIR/files.json"; view '[]'
run check o/r 7
code "a sensitive file renamed into a tests folder still asks" 4
has "the old sensitive path is named" "hold path src/auth/login.py"
jq -n '[{filename:"src/auth/login.py",previous_filename:"tests/auth_test.py",status:"renamed"}]' > "$FAKE_DIR/files.json"; view '[]'
run check o/r 7
code "a test file renamed out of the tests folder asks" 4
jq -n '[{filename:"tests/ok_test.sh",previous_filename:"tests/github_token_test.sh",status:"renamed"}]' > "$FAKE_DIR/files.json"; view '[]'
run check o/r 7
code "a test file with a deny word renamed to a plain name asks" 4

reset
run check o/r 7 extra
code "usage error" 2

tiers auto openspec/specs/code-guardrails/spec.md openspec/changes/archive/2026-01-01-code-guardrails/specs/code-guardrails/spec.md \
  openspec/changes/x-gate/proposal.md openspec/changes/x/specs/review-policy/spec.md openspec/changes/x/specs/land-skill/spec.md openspec/specs/pr-checks-gate/spec.md
tiers veto openspec/specs/code-guardrails/check-guard.py openspec/changes/x/guardrail.sh openspec/changes/x/review-pass.yml
tiers hold openspec/specs/secrets/spec.md openspec/changes/x/token-auth.md openspec/changes/x/specs/credentials/spec.md
tiers ask deploy/openspec/changes/x/spec.md src/vault/openspec/specs/x/spec.md

exit $fail

#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/bin/review-pin-bump"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
mkdir "$TMP/bin" "$TMP/home" "$TMP/fx"
export HOME="$TMP/home"
unset FLEET_FILE BOOTSTRAP_REVIEW_SRC
OLD=1111111111111111111111111111111111111111
NEW=cccccccccccccccccccccccccccccccccccccccc
FAR=2222222222222222222222222222222222222222

cat > "$TMP/bin/gh" <<'FAKE'
#!/bin/bash
echo "$*" >> "$GH_LOG"
FX="$FAKE_DIR"
key() { echo "$1" | tr '/' '_'; }
repo_of() { sed -n 's#.*repos/\([^/]*/[^/?]*\)/.*#\1#p' <<<"$*" | head -1; }
case "$*" in
  "pr create"*) cat > "$GH_PRBODY"; echo "https://github.com/o/a/pull/7" ;;
  "pr list"*) cat "$FX/prs.json" 2>/dev/null || echo '[]' ;;
  *"/commits/"*) echo "${FAKE_SHA:-cccccccccccccccccccccccccccccccccccccccc}" ;;
  *"--paginate"*"/labels?"*) [ -z "${FAKE_LABELS_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }; cat "$FX/labels" 2>/dev/null || true ;;
  *"/branches/"*) r=$(repo_of "$*"); [ -f "$FX/$(key "$r").branch" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }; echo name ;;
  *"-X "*) echo '{}' ;;
  *"contents/.github/workflows/review.yml?ref=NO-TICKET"*"--jq .sha"*)
    r=$(repo_of "$*"); if [ -f "$FX/$(key "$r").branch" ]; then echo branchblob; else echo blob123; fi ;;
  *"contents/.github/workflows/review.yml"*"--jq .sha"*) echo blob123 ;;
  *"contents/.github/workflows/review.yml?ref=NO-TICKET"*)
    r=$(repo_of "$*"); f="$FX/$(key "$r").branch"
    case "$*" in *vnd.github.raw*) ;; *) echo '{"content":""}'; exit 0 ;; esac
    if [ -f "$f" ]; then cat "$f"
    elif grep -q 'git/refs' "$GH_LOG"; then cat "$FX/$(key "$r").yml"
    else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"contents/.github/workflows/review.yml"*)
    r=$(repo_of "$*"); f="$FX/$(key "$r").yml"
    case "$*" in *vnd.github.raw*) ;; *) echo '{"content":""}'; exit 0 ;; esac
    [ -z "${FAKE_WARN:-}" ] || echo "gh: warning: upgrade available" >&2
    if [ -f "$f" ]; then cat "$f"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"repos/o/gone "*) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
  *"--jq .default_branch"*) echo main ;;
  *"--jq .object.sha"*) echo basesha ;;
  *) echo '{}' ;;
esac
FAKE
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"
export GH_LOG="$TMP/log" GH_PRBODY="$TMP/prbody" FAKE_DIR="$TMP/fx"

caller() {
  local owner="$1" sha="$2" comment="$3" tools="${4:-$2}"
  printf 'name: review\n\njobs:\n  claude-review:\n    if: github.event.pull_request.head.repo.full_name == github.repository\n'
  printf '    uses: %s/do-no-work/.github/workflows/claude-review.yml@%s%s\n' "$owner" "$sha" "$comment"
  printf '    with:\n      tools-ref: %s\n      runs-on: %s\n' "$tools" "'[\"self-hosted\", \"macOS\", \"runner\"]'"
  printf '    secrets:\n      CLAUDE_CODE_OAUTH_TOKEN: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}\n'
}

reset() {
  find "$TMP/fx" -type f -delete
  : > "$GH_LOG"; : > "$GH_PRBODY"
  unset FAKE_SHA FAKE_WARN FAKE_LABELS_FAIL || true
}
mutations() { grep -cE -- '-X |^pr create' "$GH_LOG" || true; }
put_content() { grep -o 'content=[^ ]*' "$GH_LOG" | head -1 | cut -d= -f2- | base64 -d; }
run() { "$BIN" "$@" > "$TMP/out" 2> "$TMP/err" && RC=0 || RC=$?; }

echo "-- bump"
reset
caller nathan-iel-tran "$OLD" " # do-no-work 1111111" > "$TMP/fx/o_a.yml"
run --repos o/a
{ caller nathan-iel-tran "$NEW" " # do-no-work ccccccc"; } > "$TMP/want.yml"
put_content > "$TMP/got.yml"
check "exit 0" "[ $RC = 0 ]"
check "only the pin lines changed" "cmp -s '$TMP/want.yml' '$TMP/got.yml'"
check "branch created from default head" "grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/NO-TICKET-review-pin-ccccccc -f sha=basesha' '$GH_LOG'"
check "PUT carries the blob sha" "grep -q -- '-f sha=blob123' '$GH_LOG'"
check "only review.yml written" "! grep -E -- '-X PUT' '$GH_LOG' | grep -v 'review.yml'"
reads=$(grep 'contents/.github/workflows/review.yml' "$GH_LOG" | grep -v -e '-X ' || true)
check "every review.yml read uses the raw media type or the blob-sha query" "[ -n \"\$reads\" ] && [ \"\$(grep -c . <<<\"\$reads\")\" = \"\$(grep -c -e vnd.github.raw -e 'jq .sha' <<<\"\$reads\")\" ]"
check "the body read is raw" "grep -q 'vnd.github.raw.*contents/.github/workflows/review.yml' '$GH_LOG'"
check "PR opened on the deterministic branch" "grep -q 'pr create -R o/a --base main --head NO-TICKET-review-pin-ccccccc' '$GH_LOG'"
check "PR body has the template sections" "grep -q '^## What' '$GH_PRBODY' && grep -q '^## Why' '$GH_PRBODY' && grep -q '^## Proof' '$GH_PRBODY' && grep -q '^## Risk + rollback' '$GH_PRBODY' && grep -q '^## Checklist' '$GH_PRBODY'"
check "proof shows before and after" "grep -q -- '^- .*@$OLD' '$GH_PRBODY' && grep -q -- '^+ .*@$NEW' '$GH_PRBODY'"
check "summary row" "grep -qE '^o/a +1111111 +ccccccc +pr-opened +https://github.com/o/a/pull/7' '$TMP/out'"

echo "-- missing comment gets added, trailing newline kept"
reset
{ caller nathan-iel-tran "$OLD" ""; printf '\n\n'; } > "$TMP/fx/o_a.yml"
run --repos o/a
put_content > "$TMP/got.yml"
{ caller nathan-iel-tran "$NEW" " # do-no-work ccccccc"; printf '\n\n'; } > "$TMP/want.yml"
check "comment added and trailing blank lines kept" "cmp -s '$TMP/want.yml' '$TMP/got.yml'"

echo "-- current"
reset
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.yml"
run --repos o/a
check "ok(current) and no mutation" "grep -q 'ok(current)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 0 ]"

echo "-- lockstep"
reset
caller nathan-iel-tran "$OLD" "" "$FAR" > "$TMP/fx/o_a.yml"
run --repos o/a
check "lockstep fails without writing" "grep -q 'FAILED(lockstep)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- empty body"
reset
: > "$TMP/fx/o_a.yml"
run --repos o/a
check "empty body refused, no write" "grep -q 'FAILED(empty-body)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- owner fixed"
reset
caller old-owner "$OLD" "" > "$TMP/fx/o_a.yml"
run --repos o/a
put_content > "$TMP/got.yml"
check "owner rewritten" "grep -q 'uses: nathan-iel-tran/do-no-work/.github/workflows/claude-review.yml@$NEW # do-no-work ccccccc' '$TMP/got.yml'"
check "reported as owner-fixed" "grep -q 'pr-opened,owner-fixed' '$TMP/out'"
reset
caller old-owner "$NEW" "" > "$TMP/fx/o_a.yml"
run --repos o/a
check "owner fix alone still writes" "grep -q 'owner-fixed' '$TMP/out' && [ \$(mutations) -ge 1 ]"

echo "-- no caller and local caller"
reset
run --repos o/missing
check "skip(no-caller), exit 0, no mutation" "grep -q 'skip(no-caller)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 0 ]"
printf 'jobs:\n  r:\n    uses: ./.github/workflows/claude-review.yml\n    with:\n      tools-ref: main\n' > "$TMP/fx/o_a.yml"
run --repos o/a
check "skip(local)" "grep -q 'skip(local)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 0 ]"

echo "-- dry run"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
run --dry-run --repos o/a
check "no mutating call" "[ \$(mutations) = 0 ] && [ $RC = 0 ]"
check "planned calls and diff printed" "grep -q 'dry  branch NO-TICKET-review-pin-ccccccc' '$TMP/out' && grep -q 'dry  write' '$TMP/out' && grep -q 'dry  gh pr create' '$TMP/out' && grep -q -- '^+ .*@$NEW' '$TMP/out' && grep -q planned '$TMP/out'"

echo "-- skip-changelog only when the label exists"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
printf 'REVIEWED\nskip-changelog\n' > "$TMP/fx/labels"
run --repos o/a
check "label passed in the create call" "grep 'pr create' '$GH_LOG' | grep -q -- '--label skip-changelog'"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
printf 'REVIEWED\n' > "$TMP/fx/labels"
run --repos o/a
check "no label when absent" "! grep 'pr create' '$GH_LOG' | grep -q -- '--label'"

echo "-- existing PR"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
caller nathan-iel-tran "$NEW" " # do-no-work ccccccc" > "$TMP/fx/o_a.branch"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc"},{"url":"https://github.com/o/a/pull/2","headRefName":"NO-TICKET-review-pin-aaaaaaa"},{"url":"https://github.com/o/a/pull/1","headRefName":"feat-x"}]' > "$TMP/fx/prs.json"
run --repos o/a
check "current PR: pr-open, no mutation" "grep -qE 'pr-open[ ,]' '$TMP/out' && [ \$(mutations) = 0 ]"
check "stale pin PR reported, not closed" "grep -q 'stale-pr=https://github.com/o/a/pull/2' '$TMP/out' && ! grep -q 'pr close' '$GH_LOG' && ! grep -q 'pull/1' '$TMP/out'"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc"}]' > "$TMP/fx/prs.json"
run --repos o/a
check "stale branch: file updated with the branch blob" "grep -q -- '-X PUT repos/o/a/contents/.github/workflows/review.yml' '$GH_LOG' && grep -q -- '-f sha=branchblob' '$GH_LOG' && grep -q 'pr-updated' '$TMP/out'"
check "no new branch or PR" "! grep -q 'git/refs' '$GH_LOG' && ! grep -q '^pr create' '$GH_LOG'"

echo "-- diff guard"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
guard_out=$(
  exec 2>&1
  set +e
  # shellcheck disable=SC1090 -- path is computed at runtime; sourcing the script under test
  . "$BIN"
  ERRF=$(mktemp)
  rewrite_caller() { printf '%s' "$BODY" | sed -e "s/$OLD/$NEW/g" -e 's/name: review/name: reviewed/'; }
  resolve_target
  process_repo o/a
  print_summary
  echo "fails=$FAILS"
)
check "foreign line change refused" "grep -q 'FAILED(diff-guard' <<<\"\$guard_out\" && grep -q 'fails=1' <<<\"\$guard_out\" && [ \$(mutations) = 0 ]"
guard_out=$(
  exec 2>&1
  set +e
  . "$BIN"
  ERRF=$(mktemp)
  rewrite_caller() { printf '%s\nextra: line\n' "$BODY"; }
  resolve_target
  process_repo o/a
  echo "fails=$FAILS"
)
check "line count change refused" "grep -q 'line count changed' <<<\"\$guard_out\" && [ \$(mutations) = 0 ]"
guard_out=$(
  exec 2>&1
  set +e
  . "$BIN"
  ERRF=$(mktemp)
  rewrite_caller() { :; }
  resolve_target
  process_repo o/a
  echo "fails=$FAILS"
)
check "empty new content refused" "grep -q 'new content is empty' <<<\"\$guard_out\" && [ \$(mutations) = 0 ]"

echo "-- lockstep after rewrite"
reset
{ caller nathan-iel-tran "$OLD" " extra-token"; } > "$TMP/fx/o_a.yml"
run --repos o/a
check "unrewritable uses line fails, never half-bumps" "grep -q 'FAILED(lockstep-after)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- CRLF"
reset
caller nathan-iel-tran "$OLD" " # do-no-work 1111111" | sed 's/$/\r/' > "$TMP/fx/o_a.yml"
run --repos o/a
check "CRLF caller refused, no write" "grep -q 'FAILED(crlf)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- stderr stays out of the body"
reset
caller nathan-iel-tran "$OLD" " # do-no-work 1111111" > "$TMP/fx/o_a.yml"
FAKE_WARN=1 run --repos o/a
put_content > "$TMP/got.yml"
caller nathan-iel-tran "$NEW" " # do-no-work ccccccc" > "$TMP/want.yml"
check "a gh warning on stderr is not written into the file" "cmp -s '$TMP/want.yml' '$TMP/got.yml'"

echo "-- label lookup failure"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
FAKE_LABELS_FAIL=1 run --repos o/a
check "gh failure on labels fails the repo, no PR" "grep -q 'FAILED(pr-create)' '$TMP/out' && ! grep -q '^pr create' '$GH_LOG' && [ $RC = 1 ]"

echo "-- inaccessible repo"
reset
run --repos o/gone
check "inaccessible repo fails instead of skipping" "grep -q 'FAILED(default-branch)' '$TMP/out' && ! grep -q 'skip(no-caller)' '$TMP/out' && [ $RC = 1 ]"

echo "-- fleet file and continue on error"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
caller nathan-iel-tran "$OLD" "" "$FAR" > "$TMP/fx/o_b.yml"
printf '# fleet\no/a  # first\n\no/b\n' > "$TMP/fleet.txt"
FLEET_FILE="$TMP/fleet.txt" run
check "reads FLEET_FILE, one row per repo, exit 1 on a failure" "grep -qE '^o/a +1111111 +ccccccc +pr-opened' '$TMP/out' && grep -q 'FAILED(lockstep)' '$TMP/out' && [ $RC = 1 ]"
check "the good repo was still written" "grep -q 'pr create -R o/a' '$GH_LOG'"
run o/a
check "positional repos accepted" "grep -q 'o/a' '$TMP/out' && ! grep -q 'o/b' '$TMP/out'"
FLEET_FILE="$TMP/none.txt" run
check "missing fleet file exits 2" "[ $RC = 2 ] && grep -q 'no repo list' '$TMP/err'"
run --repos 'bad name'
check "bad repo name exits 2" "[ $RC = 2 ]"

echo "-- ref resolution"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
run --ref v1.2 --dry-run --repos o/a
check "ref resolved through the commits API" "grep -q 'commits/v1.2' '$GH_LOG'"
FAKE_SHA=zzz run --repos o/a
check "non-SHA resolution rejected" "[ $RC = 1 ] && grep -q '40-hex' '$TMP/err'"

echo "-- class guard: contents reads need the raw media type"
bad_reads() {
  local f hits=""
  for f in "$1"/*; do
    [ -f "$f" ] || continue
    grep -q 'contents/' "$f" || continue
    if grep -nE '\.content([^A-Za-z_]|$)|@base64d|base64 +(-d|-D|--decode)' "$f" >/dev/null; then hits="$hits $f"; fi
  done
  printf '%s' "$hits"
}
check "no bin script decodes a contents-API body" "[ -z \"\$(bad_reads '$REPO/bin')\" ]"
mkdir "$TMP/synthetic"
printf '#!/bin/bash\ngh api "repos/$1/contents/README.md" --jq .content | base64 -d\n' > "$TMP/synthetic/bad1"
printf '#!/bin/bash\ngh api "repos/$1/contents/a" | jq -r ".content | @base64d"\n' > "$TMP/synthetic/bad2"
printf '#!/bin/bash\ngh api -H "Accept: application/vnd.github.raw" "repos/$1/contents/a"\n' > "$TMP/synthetic/good"
hits=$(bad_reads "$TMP/synthetic")
check "synthetic bad reads are caught" "grep -q bad1 <<<\"\$hits\" && grep -q bad2 <<<\"\$hits\" && ! grep -q good <<<\"\$hits\""

exit $fail

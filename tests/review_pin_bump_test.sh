#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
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

stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
echo "$*" >> "$GH_LOG"
FX="$FAKE_DIR"
key() { echo "$1" | tr '/' '_'; }
repo_of() { sed -n 's#.*repos/\([^/]*/[^/?]*\)/.*#\1#p' <<<"$*" | head -1; }
sfx() { sed -n 's#.*NO-TICKET-review-pin-[0-9a-f]\{7\}\(-[0-9][0-9]*\).*#\1#p' <<<"$*" | head -1; }
case "$*" in
  "pr create"*) cat > "$GH_PRBODY"; echo "https://github.com/o/a/pull/7" ;;
  "pr edit"*) cat > "$GH_PRBODY" ;;
  *"--input -"*) cat >> "$GH_INPUT"; echo >> "$GH_INPUT"; echo '{}' ;;
  *"/commits/"*".commit.message"*) printf 'chore: the target commit subject\n\nbody line\n' ;;
  "pr list"*) [ -z "${FAKE_PRLIST_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }; cat "$FX/prs.json" 2>/dev/null || echo '[]' ;;
  *"/commits/"*) echo "${FAKE_SHA:-cccccccccccccccccccccccccccccccccccccccc}" ;;
  *"--paginate"*"/labels?"*) [ -z "${FAKE_LABELS_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }; cat "$FX/labels" 2>/dev/null || true ;;
  *"/compare/"*)
    [ -z "${FAKE_COMPARE_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
    r=$(repo_of "$*")
    [ -f "$FX/$(key "$r").branch$(sfx "$*")" ] || { echo "gh: Not Found (HTTP 404)" >&2; exit 1; }
    cat "$FX/$(key "$r").compare$(sfx "$*")" 2>/dev/null || true ;;
  *"/branches/"*)
    [ -z "${FAKE_BRANCH_FAIL:-}" ] || { echo "gh: Server Error (HTTP 502)" >&2; exit 1; }
    r=$(repo_of "$*"); [ -f "$FX/$(key "$r").branch$(sfx "$*")" ] || { echo "gh: Branch not found (HTTP 404)" >&2; exit 1; }; echo name ;;
  *"-X PUT"*"contents/changelog.d/"*) [ -z "${FAKE_FRAGPUT_FAIL:-}" ] || { echo "gh: HTTP 422" >&2; exit 1; }; echo '{}' ;;
  *"-X "*) echo '{}' ;;
  *"contents/CHANGELOG.md?ref=NO-TICKET"*"--jq .sha"*) echo clbranchblob ;;
  *"contents/CHANGELOG.md"*"--jq .sha"*) echo clblob ;;
  *"contents/CHANGELOG.md?ref=NO-TICKET"*)
    r=$(repo_of "$*"); f="$FX/$(key "$r").clbranch"
    if [ -f "$f" ]; then cat "$f"
    elif grep -q 'git/refs' "$GH_LOG" && [ -f "$FX/$(key "$r").cl" ]; then cat "$FX/$(key "$r").cl"
    else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"contents/CHANGELOG.md"*)
    [ -z "${FAKE_CL_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
    r=$(repo_of "$*"); f="$FX/$(key "$r").cl"
    if [ -f "$f" ]; then cat "$f"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"contents/.github/workflows/review.yml?ref=NO-TICKET"*"--jq .sha"*)
    r=$(repo_of "$*"); if [ -f "$FX/$(key "$r").branch$(sfx "$*")" ]; then echo branchblob; else echo blob123; fi ;;
  *"contents/.github/workflows/review.yml"*"--jq .sha"*) echo blob123 ;;
  *"contents/.github/workflows/review.yml?ref=NO-TICKET"*)
    r=$(repo_of "$*"); f="$FX/$(key "$r").branch$(sfx "$*")"
    case "$*" in *vnd.github.raw*) ;; *) echo '{"content":""}'; exit 0 ;; esac
    if [ -f "$f" ]; then cat "$f"
    elif grep -q 'git/refs' "$GH_LOG"; then cat "$FX/$(key "$r").yml"
    else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"contents/.github/workflows/review.yml"*)
    r=$(repo_of "$*"); f="$FX/$(key "$r").yml"
    case "$*" in *vnd.github.raw*) ;; *) echo '{"content":""}'; exit 0 ;; esac
    [ -z "${FAKE_WARN:-}" ] || echo "gh: warning: upgrade available" >&2
    if [ -f "$f" ]; then cat "$f"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"contents/changelog.d?ref="*)
    [ -z "${FAKE_FRAG_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
    r=$(repo_of "$*"); f="$FX/$(key "$r").frags"
    if [ -f "$f.json" ]; then
      filter="" prev=""
      for arg in "$@"; do [ "$prev" != --jq ] || filter="$arg"; prev="$arg"; done
      jq -r "$filter" "$f.json" || exit 1
    elif [ -f "$f" ]; then cat "$f"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi ;;
  *"repos/o/gone "*) echo "gh: Not Found (HTTP 404)" >&2; exit 1 ;;
  *"default_branch"*) echo "main ${FAKE_ARCHIVED:-false}" ;;
  *"--jq .object.sha"*) echo basesha ;;
  *) echo '{}' ;;
esac
FAKE
export PATH="$TMP/bin:$PATH"
export GH_LOG="$TMP/log" GH_PRBODY="$TMP/prbody" GH_INPUT="$TMP/input" FAKE_DIR="$TMP/fx"

caller() {
  local owner="$1" sha="$2" comment="$3" tools="${4:-$2}"
  printf 'name: review\n\njobs:\n  claude-review:\n    if: github.event.pull_request.head.repo.full_name == github.repository\n'
  printf '    uses: %s/do-no-work/.github/workflows/claude-review.yml@%s%s\n' "$owner" "$sha" "$comment"
  printf '    with:\n      tools-ref: %s\n      runs-on: %s\n' "$tools" "'[\"self-hosted\", \"macOS\", \"runner\"]'"
  printf '    secrets:\n      CLAUDE_CODE_OAUTH_TOKEN: ${{ secrets.CLAUDE_CODE_OAUTH_TOKEN }}\n'
}

reset() {
  find "$TMP/fx" -type f -delete
  : > "$GH_LOG"; : > "$GH_PRBODY"; : > "$GH_INPUT"
  unset FAKE_SHA FAKE_WARN FAKE_LABELS_FAIL FAKE_ARCHIVED FAKE_FRAG_FAIL FAKE_COMPARE_FAIL FAKE_PRLIST_FAIL FAKE_CL_FAIL FAKE_BRANCH_FAIL FAKE_FRAGPUT_FAIL || true
}
mutations() { grep -cE -- '-X |^pr create|^pr edit' "$GH_LOG" || true; }
cl_content() { head -1 "$GH_INPUT" | jq -r .content | base64 -d; }
put_content() { grep -o 'content=[^ ]*' "$GH_LOG" | head -1 | cut -d= -f2- | base64 -d; }
run() { bash "$BIN" "$@" > "$TMP/out" 2> "$TMP/err" && RC=0 || RC=$?; }

echo "-- bump"
reset
caller nathan-iel-tran "$OLD" " # do-no-work 1111111" > "$TMP/fx/o_a.yml"
run --repos o/a
{ caller nathan-iel-tran "$NEW" ""; } > "$TMP/want.yml"
put_content > "$TMP/got.yml"
check "exit 0" "[ $RC = 0 ]"
check "only the pin lines changed" "cmp -s '$TMP/want.yml' '$TMP/got.yml'"
check "branch created from default head" "grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/NO-TICKET-review-pin-ccccccc -f sha=basesha' '$GH_LOG'"
check "PUT carries the blob sha" "grep -q -- '-f sha=blob123' '$GH_LOG'"
check "only review.yml written (no CHANGELOG in this repo)" "! grep -E -- '-X PUT' '$GH_LOG' | grep -v 'review.yml'"
reads=$(grep 'contents/.github/workflows/review.yml' "$GH_LOG" | grep -v -e '-X ' || true)
check "every review.yml read uses the raw media type or the blob-sha query" "[ -n \"\$reads\" ] && [ \"\$(grep -c . <<<\"\$reads\")\" = \"\$(grep -c -e vnd.github.raw -e 'jq .sha' <<<\"\$reads\")\" ]"
check "the body read is raw" "grep -q 'vnd.github.raw.*contents/.github/workflows/review.yml' '$GH_LOG'"
check "PR opened on the deterministic branch" "grep -q 'pr create -R o/a --base main --head NO-TICKET-review-pin-ccccccc' '$GH_LOG'"
check "PR body has the template sections" "grep -q '^## What' '$GH_PRBODY' && grep -q '^## Why' '$GH_PRBODY' && grep -q '^## Proof' '$GH_PRBODY' && grep -q '^## Risk + rollback' '$GH_PRBODY' && grep -q '^## Checklist' '$GH_PRBODY'"
check "proof is real output in a details block, not the diff" "grep -q '<details><summary>Full output</summary>' '$GH_PRBODY' && grep -q 'the target commit subject' '$GH_PRBODY' && ! grep -q -- '^[-+] .*uses:' '$GH_PRBODY'"
check "proof counts: new SHA twice, old SHA zero times" "grep -A1 'grep -c $NEW' '$GH_PRBODY' | tail -1 | grep -qx 2 && grep -A1 'grep -c $OLD' '$GH_PRBODY' | tail -1 | grep -qx 0"
check "no CHANGELOG in the repo: NO-TICKET title and Why" "grep -q 'pr create.*--title \\[NO-TICKET\\] ci: bump claude-review to do-no-work ccccccc' '$GH_LOG' && sed -n '/^## Why/{n;p;}' '$GH_PRBODY' | grep -qx NO-TICKET"
check "no CHANGELOG in the repo: no CHANGELOG write" "! grep -q 'contents/CHANGELOG.md' <(grep -- '-X ' '$GH_LOG')"
check "summary row" "grep -qE '^o/a +1111111 +ccccccc +pr-opened +https://github.com/o/a/pull/7' '$TMP/out'"
check "PR list call is the one main makes: no files field" "[ \"\$(grep '^pr list' '$GH_LOG')\" = 'pr list -R o/a --state open --limit 100 --json url,headRefName' ]"

echo "-- no comment is added, trailing newline kept"
reset
{ caller nathan-iel-tran "$OLD" ""; printf '\n\n'; } > "$TMP/fx/o_a.yml"
run --repos o/a
put_content > "$TMP/got.yml"
{ caller nathan-iel-tran "$NEW" ""; printf '\n\n'; } > "$TMP/want.yml"
check "no comment added and trailing blank lines kept" "cmp -s '$TMP/want.yml' '$TMP/got.yml'"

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
check "owner rewritten" "grep -q 'uses: nathan-iel-tran/do-no-work/.github/workflows/claude-review.yml@$NEW$' '$TMP/got.yml'"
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
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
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
caller nathan-iel-tran "$NEW" "" > "$TMP/want.yml"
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

cl_fixture() {
  printf '# Changelog\n\n## [Unreleased]\n\n- chore-3: older.\n- feat-9: other.\n- chore-9: newer.\n\n## v1.0.0\n\n- chore-12: released.\n'
}
CLLINE='- chore-13: `claude-review` caller pinned to do-no-work ccccccc.'

echo "-- changelog entry"
reset
caller nathan-iel-tran "$OLD" " # do-no-work 1111111" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
run --repos o/a
cl_content > "$TMP/got.cl"
{ printf '# Changelog\n\n## [Unreleased]\n\n%s\n- chore-3: older.\n- feat-9: other.\n- chore-9: newer.\n\n## v1.0.0\n\n- chore-12: released.\n' "$CLLINE"; } > "$TMP/want.cl"
check "exit 0" "[ $RC = 0 ]"
check "one line under Unreleased with max chore-N + 1 over the whole file" "cmp -s '$TMP/want.cl' '$TMP/got.cl'"
check "CHANGELOG written via --input - JSON on stdin, never argv" "grep -q 'PUT repos/o/a/contents/CHANGELOG.md --input -' '$GH_LOG' && ! grep -q 'CHANGELOG.md.*content=' '$GH_LOG' && grep -q 'CHANGELOG.md.*--input -' '$GH_LOG'"
check "CHANGELOG PUT carries the branch, blob and message" "head -1 '$GH_INPUT' | jq -e '.branch == \"NO-TICKET-review-pin-ccccccc\" and .sha == \"clbranchblob\" and .message == \"[chore-13] ci: bump claude-review to do-no-work ccccccc\"' >/dev/null"
check "review.yml commit message uses the chore prefix" "grep -q -- '-f message=\\[chore-13\\] ci: bump claude-review to do-no-work ccccccc' '$GH_LOG'"
check "PR title uses the chore prefix" "grep 'pr create' '$GH_LOG' | grep -q -- '--title \\[chore-13\\] ci: bump claude-review to do-no-work ccccccc'"
check "Why starts with chore-N" "sed -n '/^## Why/{n;p;}' '$GH_PRBODY' | grep -qx chore-13"
check "body sections in order" "[ \"\$(grep '^## ' '$GH_PRBODY' | tr '\n' '|')\" = '## What|## Why|## Proof|## Risk + rollback|## Checklist|' ]"
check "risk and rollback lines" "grep -q '^\\*\\*Risk:\\*\\*' '$GH_PRBODY' && grep -q '^\\*\\*Rollback:\\*\\*' '$GH_PRBODY'"
check "the uses line carries no comment" "! put_content | grep -q '#'"
check "body says CHANGELOG entry, PR list has no files field" "grep -qxF -- '- Adds the CHANGELOG entry the repo requires per PR.' '$GH_PRBODY' && ! grep -q 'changelog fragment' '$GH_PRBODY' && [ \"\$(grep '^pr list' '$GH_LOG')\" = 'pr list -R o/a --state open --limit 100 --json url,headRefName' ]"

echo "-- changelog: no Unreleased heading, then no heading"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
printf '# Changelog\n\n## v2.0.0\n\n- feat-1: x.\n' > "$TMP/fx/o_a.cl"
run --repos o/a
cl_content > "$TMP/got.cl"
check "first ## heading when no Unreleased, N starts at 1" "[ \"\$(sed -n 5p '$TMP/got.cl')\" = '- chore-1: \`claude-review\` caller pinned to do-no-work ccccccc.' ] && [ \"\$(wc -l < '$TMP/got.cl' | tr -d ' ')\" = 6 ]"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
printf 'plain notes without headings' > "$TMP/fx/o_a.cl"
run --repos o/a
cl_content > "$TMP/got.cl"
printf 'plain notes without headings\n- chore-1: `claude-review` caller pinned to do-no-work ccccccc.\n' > "$TMP/want.cl"
check "no heading: appended on its own line" "cmp -s '$TMP/want.cl' '$TMP/got.cl'"

echo "-- changelog: large file via the raw path"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
{ printf '# Changelog\n\n## Unreleased\n\n'; i=0; while [ $i -lt 30000 ]; do echo "- fix-$i: filler line to push the file well past one megabyte of text, padding padding padding padding."; i=$((i+1)); done; } > "$TMP/fx/o_a.cl"
BIG=$(wc -c < "$TMP/fx/o_a.cl" | tr -d ' ')
run --repos o/a
cl_content > "$TMP/got.cl"
check "file is over 1 MB" "[ $BIG -gt 1000000 ]"
check "raw read keeps every old line and adds exactly one" "[ \$(wc -l < '$TMP/got.cl' | tr -d ' ') = \$(( \$(wc -l < '$TMP/fx/o_a.cl' | tr -d ' ') + 1 )) ] && grep -q 'chore-1: .claude-review. caller pinned' '$TMP/got.cl' && [ \$(grep -c 'fix-29999' '$TMP/got.cl') = 1 ]"
check "the CHANGELOG body is not in argv" "! grep -q 'filler line' '$GH_LOG'"

echo "-- archived repo"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
FAKE_ARCHIVED=true run --repos o/a
check "skip(archived), exit 0, no read of the caller, no mutation" "grep -q 'skip(archived)' '$TMP/out' && ! grep -q FAILED '$TMP/out' && [ \$(mutations) = 0 ] && ! grep -q 'contents/' '$GH_LOG' && [ $RC = 0 ]"

echo "-- refresh is idempotent"
reset
caller nathan-iel-tran "$OLD" " # do-no-work 1111111" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
caller nathan-iel-tran "$FAR" " # do-no-work 2222222" > "$TMP/fx/o_a.branch"
cl_fixture > "$TMP/fx/o_a.clbranch"
: > "$TMP/fx/o_a.cl.keep"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc"}]' > "$TMP/fx/prs.json"
run --repos o/a
cl_content > "$TMP/got.cl"
check "stale branch refresh adds the entry once" "grep -q 'pr-updated' '$TMP/out' && [ \$(grep -c 'pinned to do-no-work ccccccc' '$TMP/got.cl') = 1 ] && grep -q 'chore-13' '$TMP/got.cl'"
check "PR title and body refreshed" "grep -q 'pr edit https://github.com/o/a/pull/3 -R o/a --title \\[chore-13\\] ci: bump claude-review to do-no-work ccccccc' '$GH_LOG' && sed -n '/^## Why/{n;p;}' '$GH_PRBODY' | grep -qx chore-13"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '# Changelog\n\n## [Unreleased]\n\n%s\n- chore-3: older.\n' "$CLLINE" > "$TMP/fx/o_a.clbranch"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc"}]' > "$TMP/fx/prs.json"
run --repos o/a
check "branch already has the entry: pr-open, no write, no second entry, no edit" "grep -qE 'pr-open[ ,]' '$TMP/out' && [ \$(mutations) = 0 ] && [ ! -s '$GH_INPUT' ]"

echo "-- dry run with a CHANGELOG"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
run --dry-run --repos o/a
check "dry run plans the CHANGELOG write and makes no mutating call" "grep -q 'dry  write CHANGELOG.md on NO-TICKET-review-pin-ccccccc' '$TMP/out' && [ \$(mutations) = 0 ] && [ ! -s '$GH_INPUT' ]"

FRAGLINE='`claude-review` caller pinned to do-no-work ccccccc.'
frag_put_content() { { grep -- '-X PUT' "$GH_LOG" | grep 'contents/changelog.d/' | grep -o 'content=[^ ]*' | head -1 | cut -d= -f2- | base64 -d; } || true; }
cl_writes() { grep -- '-X ' "$GH_LOG" | grep -c 'contents/CHANGELOG.md' || true; }
frag_repo() {
  caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
  printf '# Changelog\n\n## [Unreleased]\n\n- chore-6: older.\n' > "$TMP/fx/o_a.cl"
  printf 'README.md\nchore-7.md\nfeat-3.md\n' > "$TMP/fx/o_a.frags"
}

echo "-- changelog.d: fragment instead of CHANGELOG.md"
reset
frag_repo
run --repos o/a
printf '%s\n' "$FRAGLINE" > "$TMP/want.frag"
frag_put_content > "$TMP/got.frag"
check "exit 0" "[ $RC = 0 ]"
check "fragment chore-8 holds the one entry line, no ID" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-8.md' '$GH_LOG' && cmp -s '$TMP/want.frag' '$TMP/got.frag'"
check "CHANGELOG.md is never written" "[ \$(cl_writes) = 0 ] && [ ! -s '$GH_INPUT' ]"
check "fragment PUT targets the pin branch with the chore title" "grep -- 'changelog.d/chore-8.md' '$GH_LOG' | grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc' && grep -- 'changelog.d/chore-8.md' '$GH_LOG' | grep -q -- '-f message=\\[chore-8\\] ci: bump claude-review to do-no-work ccccccc'"
check "PR title is [chore-8]" "grep 'pr create' '$GH_LOG' | grep -q -- '--title \\[chore-8\\] ci: bump claude-review to do-no-work ccccccc'"
check "Why starts with chore-8 and the checklist names the fragment" "sed -n '/^## Why/{n;p;}' '$GH_PRBODY' | grep -qx chore-8 && grep -q 'changelog.d/chore-8.md changed' '$GH_PRBODY' && ! grep -q 'CHANGELOG.md' '$GH_PRBODY'"
check "body says changelog fragment, never CHANGELOG entry" "grep -qxF -- '- Adds the changelog fragment the repo requires per PR.' '$GH_PRBODY' && ! grep -q 'CHANGELOG entry' '$GH_PRBODY'"
check "caller first, fragment second" "[ \"\$(grep -- '-X PUT' '$GH_LOG' | sed -n 1p | grep -c review.yml)\" = 1 ] && [ \"\$(grep -- '-X PUT' '$GH_LOG' | sed -n 2p | grep -c changelog.d/chore-8.md)\" = 1 ]"
check "the caller is still bumped" "[ \"\$(put_content | grep -c $NEW)\" = 2 ]"

echo "-- changelog.d: ID taken by another open PR's fragment"
reset
frag_repo
printf '[{"url":"https://github.com/o/a/pull/5","headRefName":"chore-8-other","files":[{"path":"changelog.d/chore-8.md"},{"path":"bin/x"}]},{"url":"https://github.com/o/a/pull/6","headRefName":"feat-2","files":[{"path":"changelog.d/feat-40.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
check "chore-9 when an open PR adds chore-8" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-9.md' '$GH_LOG' && ! grep -q 'changelog.d/chore-8.md' '$GH_LOG' && grep 'pr create' '$GH_LOG' | grep -q -- '--title \\[chore-9\\]'"
check "PR list asks for the files" "grep 'pr list' '$GH_LOG' | grep -q 'files'"
reset
frag_repo
printf '# Changelog\n\n## [Unreleased]\n\n- chore-12: older.\n' > "$TMP/fx/o_a.cl"
run --repos o/a
check "CHANGELOG.md ID above every fragment still counts" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-13.md' '$GH_LOG'"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
printf 'README.md\nchore-7.md\n' > "$TMP/fx/o_a.frags"
run --repos o/a
check "no CHANGELOG.md at all: numbered from the fragments, exit 0" "[ $RC = 0 ] && grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-8.md' '$GH_LOG'"

echo "-- changelog.d: refresh keeps fragment and number"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":".github/workflows/review.yml"},{"path":"changelog.d/chore-8.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
check "the branch's changes are read against the default branch" "grep -q 'repos/o/a/compare/main...NO-TICKET-review-pin-ccccccc ' '$GH_LOG'"
check "stale caller refreshed, no second fragment, no CHANGELOG write" "grep -q 'pr-updated' '$TMP/out' && ! grep -q -- '-X PUT repos/o/a/contents/changelog.d' '$GH_LOG' && [ \$(cl_writes) = 0 ] && grep -q -- '-X PUT repos/o/a/contents/.github/workflows/review.yml' '$GH_LOG'"
check "number kept: title and Why stay chore-8, never chore-9" "grep -q 'pr edit https://github.com/o/a/pull/3 -R o/a --title \\[chore-8\\] ci: bump' '$GH_LOG' && sed -n '/^## Why/{n;p;}' '$GH_PRBODY' | grep -qx chore-8 && ! grep -q 'chore-9' '$GH_LOG'"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"changelog.d/chore-8.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
check "branch already complete: pr-open and no mutation" "grep -qE 'pr-open[ ,]' '$TMP/out' && [ \$(mutations) = 0 ] && ! grep -q superseded '$TMP/out'"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":".github/workflows/review.yml"}]}]' > "$TMP/fx/prs.json"
printf 'README.md\nchore-0.md\nchore-7.md\n' > "$TMP/fx/o_a.frags"
run --repos o/a
check "branch without its fragment gets one and is not superseded, even with a chore-0 on the default branch" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-8.md' '$GH_LOG' && grep -q pr-updated '$TMP/out' && ! grep -q superseded '$TMP/out'"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":".github/workflows/review.yml"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
check "current caller, missing fragment: fragment is the only write and the PR is refreshed" "[ \"\$(grep -c -- '-X PUT' '$GH_LOG')\" = 1 ] && grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-8.md' '$GH_LOG' && grep -q 'pr edit https://github.com/o/a/pull/3 -R o/a --title \\[chore-8\\]' '$GH_LOG' && grep -q pr-updated '$TMP/out'"
reset
frag_repo
FAKE_FRAGPUT_FAIL=1 run --repos o/a
check "a failed fragment write fails the repo, no PR opened" "grep -q 'FAILED(write)' '$TMP/out' && ! grep -q '^pr create' '$GH_LOG' && [ $RC = 1 ]"
reset
frag_repo
printf '# Changelog\n\n## [Unreleased]\n\n- chore-80: older.\n' > "$TMP/fx/o_a.cl"
printf 'README.md\nchore-7.md\nchore-81.md\n' > "$TMP/fx/o_a.frags"
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"changelog.d/chore-8.md"}]},{"url":"https://github.com/o/a/pull/5","headRefName":"x","files":[{"path":"changelog.d/chore-82.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
check "chore-8 is not taken by chore-80, chore-81 or chore-82" "grep -qE 'pr-open[ ,]' '$TMP/out' && [ \$(mutations) = 0 ] && ! grep -q superseded '$TMP/out'"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
: > "$GH_LOG"
run --repos o/a
check "refresh keeps the branch's chore-8 when a new number would be chore-83" "grep -q 'pr edit https://github.com/o/a/pull/3 -R o/a --title \\[chore-8\\] ci: bump' '$GH_LOG' && sed -n '/^## Why/{n;p;}' '$GH_PRBODY' | grep -qx chore-8 && grep -q 'changelog.d/chore-8.md changed' '$GH_PRBODY' && ! grep -q 'chore-83' '$GH_LOG'"
reset
frag_repo
printf '[{"url":"https://github.com/o/a/pull/5","headRefName":"feat-x","files":5}]' > "$TMP/fx/prs.json"
run --repos o/a
check "another PR's files field is not a list: fails the repo, no write" "grep -q 'FAILED(pr-list)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":true}]' > "$TMP/fx/prs.json"
run --repos o/a
check "the pin PR's files field is not a list: fails the repo, no write" "grep -q 'FAILED(pr-list)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nCHANGELOG.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":"x"}]' > "$TMP/fx/prs.json"
run --repos o/a
check "superseded PR's files unreadable once it counts as another PR: fails the repo, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

superseded_checks() {
  local frag="$1"
  check "$2: exit 0 and nothing written to the old branch or its PR" "[ $RC = 0 ] && ! grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc -f' '$GH_LOG' && ! grep -q '^pr edit' '$GH_LOG' && ! grep -q '^pr close' '$GH_LOG'"
  check "$2: CHANGELOG.md is never written" "[ \$(cl_writes) = 0 ] && [ ! -s '$GH_INPUT' ]"
  check "$2: fresh branch -2 from the default head" "grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/NO-TICKET-review-pin-ccccccc-2 -f sha=basesha' '$GH_LOG'"
  check "$2: caller and new fragment $frag on -2" "grep -- '-X PUT repos/o/a/contents/.github/workflows/review.yml' '$GH_LOG' | grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc-2 -f' && grep -- '-X PUT repos/o/a/contents/changelog.d/$frag.md' '$GH_LOG' | grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc-2 -f' && [ \"\$(grep -- '-X PUT' '$GH_LOG' | grep -c 'contents/changelog.d/')\" = 1 ]"
  check "$2: PR opened from -2 titled [$frag]" "grep 'pr create -R o/a --base main --head NO-TICKET-review-pin-ccccccc-2 ' '$GH_LOG' | grep -q -- '--title \\[$frag\\] ci: bump'"
}

echo "-- changelog.d: pin PR opened by the CHANGELOG-editing tool is superseded"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nCHANGELOG.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":".github/workflows/review.yml"},{"path":"CHANGELOG.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
superseded_checks chore-8 "old-tool PR"
check "old PR named as superseded and as stale" "grep -qxF 'superseded=https://github.com/o/a/pull/3 (edits CHANGELOG.md)' '$TMP/out' && grep -q 'stale-pr=https://github.com/o/a/pull/3' '$TMP/out'"
check "summary row carries the new PR" "grep -qE '^o/a +1111111 +ccccccc +pr-opened +https://github.com/o/a/pull/7,stale-pr=' '$TMP/out'"
check "checklist names only the caller and the fragment" "grep -q 'changelog.d/chore-8.md changed' '$GH_PRBODY' && ! grep -q 'CHANGELOG.md' '$GH_PRBODY'"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nCHANGELOG.md\n' > "$TMP/fx/o_a.compare"
run --repos o/a
superseded_checks chore-8 "old-tool branch without a PR"
check "branch named when it has no open PR" "grep -qxF 'superseded=NO-TICKET-review-pin-ccccccc (edits CHANGELOG.md)' '$TMP/out' && ! grep -q 'stale-pr' '$TMP/out'"

echo "-- changelog.d: fragment number taken since the pin PR opened"
reset
frag_repo
printf 'README.md\nchore-7.md\nchore-8.md\nfeat-3.md\n' > "$TMP/fx/o_a.frags"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"changelog.d/chore-8.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
superseded_checks chore-9 "taken by a base fragment"
check "reason names the ID" "grep -qxF 'superseded=https://github.com/o/a/pull/3 (chore-8 is taken)' '$TMP/out'"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"changelog.d/chore-8.md"}]},{"url":"https://github.com/o/a/pull/5","headRefName":"chore-8-other","files":[{"path":"changelog.d/chore-8.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
superseded_checks chore-9 "taken by another open PR"
reset
frag_repo
printf '# Changelog\n\n## [Unreleased]\n\n- chore-8: released elsewhere.\n- chore-6: older.\n' > "$TMP/fx/o_a.cl"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"changelog.d/chore-8.md"}]}]' > "$TMP/fx/prs.json"
run --repos o/a
superseded_checks chore-9 "taken by the base CHANGELOG"

echo "-- changelog.d: runs after a supersede reuse the -2 branch"
after_supersede() {
  frag_repo
  caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
  printf '.github/workflows/review.yml\nCHANGELOG.md\n' > "$TMP/fx/o_a.compare"
  caller nathan-iel-tran "$1" "" > "$TMP/fx/o_a.branch-2"
  printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\n' > "$TMP/fx/o_a.compare-2"
  printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"CHANGELOG.md"}]},{"url":"https://github.com/o/a/pull/9","headRefName":"NO-TICKET-review-pin-ccccccc-2","files":[{"path":"changelog.d/chore-8.md"}]}]' > "$TMP/fx/prs.json"
}
reset
after_supersede "$NEW"
run --repos o/a
check "complete -2 branch: pr-open on its PR, no mutation, no -3" "grep -qE '^o/a +1111111 +ccccccc +pr-open +https://github.com/o/a/pull/9,stale-pr=https://github.com/o/a/pull/3' '$TMP/out' && [ \$(mutations) = 0 ] && ! grep -q 'ccccccc-3' '$GH_LOG' && [ $RC = 0 ]"
check "old PR still named" "grep -qxF 'superseded=https://github.com/o/a/pull/3 (edits CHANGELOG.md)' '$TMP/out'"
reset
after_supersede "$FAR"
run --repos o/a
check "stale -2 branch refreshed in place with its number" "grep -- '-X PUT repos/o/a/contents/.github/workflows/review.yml' '$GH_LOG' | grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc-2 -f' && grep -q 'pr edit https://github.com/o/a/pull/9 -R o/a --title \\[chore-8\\] ci: bump' '$GH_LOG' && ! grep -q -- '-X PUT repos/o/a/contents/changelog.d' '$GH_LOG' && ! grep -q 'git/refs' '$GH_LOG'"
reset
after_supersede "$NEW"
printf 'README.md\nchore-7.md\nchore-8.md\nfeat-3.md\n' > "$TMP/fx/o_a.frags"
run --repos o/a
check "-2 superseded in turn: bump goes to -3 with chore-9" "grep -qxF 'superseded=https://github.com/o/a/pull/9 (chore-8 is taken)' '$TMP/out' && grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/NO-TICKET-review-pin-ccccccc-3 ' '$GH_LOG' && grep -- '-X PUT repos/o/a/contents/changelog.d/chore-9.md' '$GH_LOG' | grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc-3 -f' && ! grep -q -- '-f branch=NO-TICKET-review-pin-ccccccc-2 -f' '$GH_LOG'"

echo "-- changelog.d: the pin branch comes from the open PRs of the series"
HEAD1=NO-TICKET-review-pin-ccccccc
lookups() { grep -c '/branches/' "$GH_LOG" || true; }
frag_puts() { { grep -- '-X PUT' "$GH_LOG" | grep -c 'contents/changelog.d/'; } || true; }
pr_json() { printf '{"url":"https://github.com/o/a/pull/%s","headRefName":"%s","files":[{"path":"%s"}]}' "$1" "$2" "$3"; }
prs() { local IFS=,; printf '[%s]' "$*" > "$TMP/fx/prs.json"; }
pin_branch() { caller nathan-iel-tran "$2" "" > "$TMP/fx/o_a.branch$1"; printf '.github/workflows/review.yml\n%s\n' "$3" > "$TMP/fx/o_a.compare$1"; }
reset
frag_repo
pin_branch -2 "$NEW" changelog.d/chore-8.md
prs "$(pr_json 9 "$HEAD1-2" changelog.d/chore-8.md)"
run --repos o/a
check "first branch deleted, -2 open and complete: its PR is reported open, nothing written, no branch lookup" "grep -qE '^o/a +1111111 +ccccccc +pr-open +https://github.com/o/a/pull/9\$' '$TMP/out' && [ \$(mutations) = 0 ] && [ \$(lookups) = 0 ] && ! grep -q -e superseded -e stale-pr '$TMP/out' && [ $RC = 0 ]"
reset
frag_repo
pin_branch -2 "$FAR" changelog.d/chore-8.md
prs "$(pr_json 9 "$HEAD1-2" changelog.d/chore-8.md)"
run --repos o/a
check "first branch deleted, -2 open and stale: refreshed in place, no second PR, first name not created again" "grep -- '-X PUT repos/o/a/contents/.github/workflows/review.yml' '$GH_LOG' | grep -q -- '-f branch=$HEAD1-2 -f' && grep -q 'pr edit https://github.com/o/a/pull/9 -R o/a --title \\[chore-8\\] ci: bump' '$GH_LOG' && [ \$(frag_puts) = 0 ] && ! grep -q -e 'git/refs' -e '^pr create' '$GH_LOG' && [ $RC = 0 ]"
reset
frag_repo
run --repos o/a
check "both branches deleted, no open PR: one fresh first branch, one lookup, one PR" "grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/$HEAD1 -f sha=basesha' '$GH_LOG' && grep -q 'pr create -R o/a --base main --head $HEAD1 --title \\[chore-8\\]' '$GH_LOG' && ! grep -q '$HEAD1-2' '$GH_LOG' && [ \$(lookups) = 1 ] && [ \$(grep -c '^pr create' '$GH_LOG') = 1 ]"
reset
frag_repo
pin_branch "" "$NEW" CHANGELOG.md
pin_branch -2 "$NEW" changelog.d/chore-8.md
prs "$(pr_json 3 "$HEAD1" CHANGELOG.md)"
run --repos o/a
check "-2 PR closed unmerged, branch kept: the branch is reused as it is and a PR is opened from it" "grep -qxF 'superseded=https://github.com/o/a/pull/3 (edits CHANGELOG.md)' '$TMP/out' && grep -q 'pr create -R o/a --base main --head $HEAD1-2 --title \\[chore-8\\]' '$GH_LOG' && [ \$(mutations) = 1 ] && [ \$(lookups) = 1 ] && grep -qE 'pr-opened +https://github.com/o/a/pull/7,stale-pr=https://github.com/o/a/pull/3\$' '$TMP/out'"
reset
frag_repo
pin_branch "" "$NEW" CHANGELOG.md
prs "$(pr_json 3 "$HEAD1" CHANGELOG.md)"
run --repos o/a
check "-2 PR closed and its branch deleted: -2 is created again, looked up once" "grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/$HEAD1-2 -f sha=basesha' '$GH_LOG' && grep -q 'pr create -R o/a --base main --head $HEAD1-2 --title \\[chore-8\\]' '$GH_LOG' && [ \$(lookups) = 1 ] && grep '/branches/' '$GH_LOG' | grep -q '/branches/$HEAD1-2 '"
reset
frag_repo
printf 'README.md\nchore-7.md\nchore-8.md\n' > "$TMP/fx/o_a.frags"
pin_branch "" "$NEW" CHANGELOG.md
pin_branch -2 "$NEW" changelog.d/chore-8.md
prs "$(pr_json 3 "$HEAD1" CHANGELOG.md)"
run --repos o/a
check "-2 PR closed, branch kept, its number taken since: the branch is named as superseded and the bump goes to -3" "grep -qxF 'superseded=$HEAD1-2 (chore-8 is taken)' '$TMP/out' && grep -q 'POST repos/o/a/git/refs -f ref=refs/heads/$HEAD1-3 ' '$GH_LOG' && grep -- '-X PUT repos/o/a/contents/changelog.d/chore-9.md' '$GH_LOG' | grep -q -- '-f branch=$HEAD1-3 -f' && ! grep -q -- '-f branch=$HEAD1-2 -f' '$GH_LOG'"
reset
frag_repo
pin_branch "" "$NEW" CHANGELOG.md
pin_branch -2 "$NEW" changelog.d/chore-8.md
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"%s","files":[{"path":"CHANGELOG.md"},{"path":"changelog.d/chore-8.md"}]}]' "$HEAD1" > "$TMP/fx/prs.json"
run --repos o/a
check "-2 branch without a PR whose number the superseded open PR also adds: superseded, bump goes to -3 with chore-9" "grep -qxF 'superseded=$HEAD1-2 (chore-8 is taken)' '$TMP/out' && grep -- '-X PUT repos/o/a/contents/changelog.d/chore-9.md' '$GH_LOG' | grep -q -- '-f branch=$HEAD1-3 -f'"
reset
frag_repo
pin_branch "" "$NEW" CHANGELOG.md
pin_branch -3 "$NEW" changelog.d/chore-8.md
prs "$(pr_json 3 "$HEAD1" CHANGELOG.md)" "$(pr_json 11 "$HEAD1-3" changelog.d/chore-8.md)"
run --repos o/a
check "gap in the series (-2 gone, -3 open and complete): -3 is reported open, nothing written, no lookup" "grep -qE 'pr-open +https://github.com/o/a/pull/11,stale-pr=https://github.com/o/a/pull/3\$' '$TMP/out' && [ \$(mutations) = 0 ] && [ \$(lookups) = 0 ]"
reset
frag_repo
pin_branch "" "$NEW" changelog.d/chore-8.md
pin_branch -2 "$NEW" changelog.d/chore-9.md
prs "$(pr_json 3 "$HEAD1" changelog.d/chore-8.md)" "$(pr_json 9 "$HEAD1-2" changelog.d/chore-9.md)"
run --repos o/a
check "two usable open pin PRs (the first one's number is free again): the highest suffix stays the pin PR" "grep -qE 'pr-open +https://github.com/o/a/pull/9,stale-pr=https://github.com/o/a/pull/3\$' '$TMP/out' && [ \$(mutations) = 0 ] && ! grep -q superseded '$TMP/out'"
reset
frag_repo
pin_branch -9 "$NEW" changelog.d/chore-8.md
pin_branch -10 "$NEW" changelog.d/chore-9.md
prs "$(pr_json 9 "$HEAD1-9" changelog.d/chore-8.md)" "$(pr_json 10 "$HEAD1-10" changelog.d/chore-9.md)"
run --repos o/a
check "suffixes compare as numbers: -10 is above -9" "grep -qE 'pr-open +https://github.com/o/a/pull/10,stale-pr=https://github.com/o/a/pull/9\$' '$TMP/out' && [ \$(mutations) = 0 ]"
reset
frag_repo
prs "$(pr_json 4 "$HEAD1-2x" bin/x)" "$(pr_json 5 "x$HEAD1" bin/x)" "$(pr_json 6 "$HEAD1-1" bin/x)" "$(pr_json 8 "$HEAD1-02" bin/x)"
run --repos o/a
check "heads that only resemble the series (-2x, a prefix, -1, -02) are not pin branches: never read, bump opens on the first name" "! grep -q '/compare/' '$GH_LOG' && grep -q 'pr create -R o/a --base main --head $HEAD1 --title' '$GH_LOG' && grep -qE 'pr-opened +https://github.com/o/a/pull/7,stale-pr=https://github.com/o/a/pull/4,https://github.com/o/a/pull/6,https://github.com/o/a/pull/8\$' '$TMP/out'"
reset
frag_repo
prs "$(pr_json 9 "$HEAD1-2" changelog.d/chore-8.md)"
run --repos o/a
check "open pin PR whose branch cannot be read (gone): fails the repo, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && grep -q 'read of the changes on $HEAD1-2 failed' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
pin_branch "" "$NEW" CHANGELOG.md
pin_branch -2 "$NEW" changelog.d/chore-8.md
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"%s","files":"x"},%s]' "$HEAD1" "$(pr_json 9 "$HEAD1-2" changelog.d/chore-8.md)" > "$TMP/fx/prs.json"
run --repos o/a
check "open -2 PR, the other pin PR's files unreadable: fails the repo before any branch is read, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && ! grep -q '/compare/' '$GH_LOG' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
pin_branch "" "$NEW" CHANGELOG.md
pin_branch -2 "$NEW" changelog.d/chore-8.md
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"%s","files":"x"}]' "$HEAD1" > "$TMP/fx/prs.json"
run --repos o/a
check "-2 branch without a PR, the superseded PR's files unreadable: fails the repo before -2 is read, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && ! grep -q '/compare/main...$HEAD1-2 ' '$GH_LOG' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- changelog.d: pin branch with several chore fragments, zero-padded IDs"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nchangelog.d/chore-8.md\nchangelog.d/chore-9.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"%s","files":[{"path":"changelog.d/chore-8.md"},{"path":"changelog.d/chore-9.md"}]}]' "$HEAD1" > "$TMP/fx/prs.json"
run --repos o/a
superseded_checks chore-10 "two chore fragments"
check "reason says so" "grep -qxF 'superseded=https://github.com/o/a/pull/3 (adds more than one chore fragment)' '$TMP/out'"
reset
frag_repo
printf 'README.md\nchore-7.md\nchore-08.md\n' > "$TMP/fx/o_a.frags"
pin_branch "" "$FAR" changelog.d/chore-8.md
prs "$(pr_json 3 "$HEAD1" changelog.d/chore-8.md)"
run --repos o/a
superseded_checks chore-9 "taken by a zero-padded base fragment"
check "IDs compare as numbers" "grep -qxF 'superseded=https://github.com/o/a/pull/3 (chore-8 is taken)' '$TMP/out'"
reset
frag_repo
printf 'README.md\nchore-7.md\nchore-09.md\n' > "$TMP/fx/o_a.frags"
run --repos o/a
check "highest ID zero-padded (chore-09): next is chore-10, never read as octal" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-10.md' '$GH_LOG' && grep 'pr create' '$GH_LOG' | grep -q -- '--title \\[chore-10\\] ci: bump' && [ \$(frag_puts) = 1 ] && [ $RC = 0 ]"
reset
frag_repo
printf 'README.md\nchore-9.md\nchore-010.md\n' > "$TMP/fx/o_a.frags"
run --repos o/a
check "chore-010 next to chore-9: next is chore-11" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-11.md' '$GH_LOG' && grep 'pr create' '$GH_LOG' | grep -q -- '--title \\[chore-11\\] ci: bump' && [ $RC = 0 ]"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
printf '# Changelog\n\n## [Unreleased]\n\n- chore-09: padded.\n- chore-3: older.\n' > "$TMP/fx/o_a.cl"
run --repos o/a
cl_content > "$TMP/got.cl"
check "CHANGELOG repo with a zero-padded highest ID: the new line is chore-10" "grep -q -- '^- chore-10: .claude-review. caller pinned' '$TMP/got.cl' && grep 'pr create' '$GH_LOG' | grep -q -- '--title \\[chore-10\\] ci: bump' && [ $RC = 0 ]"

echo "-- changelog.d: nothing carries over from one repo to the next"
reset
frag_repo
pin_branch "" "$FAR" changelog.d/chore-8.md
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_b.yml"
printf 'README.md\nchore-7.md\n' > "$TMP/fx/o_b.frags"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_b.branch"
printf '.github/workflows/review.yml\n' > "$TMP/fx/o_b.compare"
prs "$(pr_json 3 "$HEAD1" changelog.d/chore-8.md)"
run --repos o/a,o/b,o/a
check "o/a keeps its fragment both times, o/b (no fragment yet) gets one" "[ \$(frag_puts) = 1 ] && grep -q -- '-X PUT repos/o/b/contents/changelog.d/chore-8.md' '$GH_LOG' && [ \$(grep -c 'pr-updated' '$TMP/out') = 3 ] && [ $RC = 0 ]"
reset
frag_repo
pin_branch "" "$FAR" changelog.d/chore-8.md
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_b.yml"
printf 'README.md\nchore-7.md\n' > "$TMP/fx/o_b.frags"
run --repos o/a,o/b
check "o/a reuses a branch that has its fragment, o/b (no branch) still gets a fragment" "[ \$(frag_puts) = 1 ] && grep -q -- '-X PUT repos/o/b/contents/changelog.d/chore-8.md' '$GH_LOG' && [ \$(grep -c 'pr-opened' '$TMP/out') = 2 ] && [ $RC = 0 ]"

echo "-- changelog.d that is a file, and the listing filter"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
printf '{"name":"changelog.d","type":"file"}' > "$TMP/fx/o_a.frags.json"
run --repos o/a
cl_content > "$TMP/got.cl"
check "a file named changelog.d is not a fragment directory: CHANGELOG repo" "grep -qF -- '$CLLINE' '$TMP/got.cl' && [ \$(frag_puts) = 0 ] && [ $RC = 0 ]"
reset
frag_repo
printf '[{"name":"README.md"},{"name":"chore-11.md"}]' > "$TMP/fx/o_a.frags.json"
run --repos o/a
check "a directory listing gives the entry names" "grep -q -- '-X PUT repos/o/a/contents/changelog.d/chore-12.md' '$GH_LOG' && [ $RC = 0 ]"

echo "-- changelog.d: supersede in a dry run"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nCHANGELOG.md\n' > "$TMP/fx/o_a.compare"
run --dry-run --repos o/a
check "dry run plans the -2 branch and fragment, makes no mutating call" "grep -q 'dry  branch NO-TICKET-review-pin-ccccccc-2 from main' '$TMP/out' && grep -q 'dry  write changelog.d/chore-8.md on NO-TICKET-review-pin-ccccccc-2' '$TMP/out' && grep -q '^superseded=NO-TICKET-review-pin-ccccccc ' '$TMP/out' && [ \$(mutations) = 0 ]"

echo "-- changelog.d: branch changes read failure"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[]}]' > "$TMP/fx/prs.json"
FAKE_COMPARE_FAIL=1 run --repos o/a
check "a failed read of the branch's changes fails the repo, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- branch lookup failure"
reset
frag_repo
caller nathan-iel-tran "$NEW" "" > "$TMP/fx/o_a.branch"
printf '.github/workflows/review.yml\nCHANGELOG.md\n' > "$TMP/fx/o_a.compare"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc","files":[{"path":"CHANGELOG.md"}]}]' > "$TMP/fx/prs.json"
FAKE_BRANCH_FAIL=1 run --repos o/a
check "changelog.d repo: a 502 on the lookup of the next free name fails the repo, the name is not taken as absent, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && grep -q 'lookup of branch NO-TICKET-review-pin-ccccccc-2 failed: gh: Server Error (HTTP 502)' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
FAKE_BRANCH_FAIL=1 run --repos o/a
check "changelog.d repo, no pin PR: a 502 on the lookup of the first name fails the repo, no branch create, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && grep -q 'lookup of branch NO-TICKET-review-pin-ccccccc failed: gh: Server Error (HTTP 502)' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
FAKE_BRANCH_FAIL=1 run --repos o/a
check "CHANGELOG repo: a 502 on the branch lookup fails the repo, no branch create, no write" "grep -q 'FAILED(branch)' '$TMP/out' && grep -q 'HTTP 502' '$TMP/err' && [ \$(mutations) = 0 ] && [ ! -s '$GH_INPUT' ] && [ $RC = 1 ]"

many_prs() { jq -nc --argjson n "$1" '[range(0; $n) | {url: "https://github.com/o/a/pull/\(. + 100)", headRefName: "feat-\(.)", files: [{path: "bin/x"}]}]'; }
many_files() { jq -nc --argjson n "$1" '[{url: "https://github.com/o/a/pull/5", headRefName: "feat-big", files: [range(0; $n) | {path: "src/f\(.)"}]}]'; }
names() { local i=0; while [ "$i" -lt "$1" ]; do echo "$2$i$3"; i=$((i + 1)); done; }

echo "-- changelog.d: API limits fail the repo"
reset
frag_repo
many_prs 100 > "$TMP/fx/prs.json"
run --repos o/a
check "100 open PRs: fails with the reason, no write" "grep -q 'FAILED(pr-list)' '$TMP/out' && grep -q 'reached the limit of 100 open PRs' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
many_prs 99 > "$TMP/fx/prs.json"
run --repos o/a
check "99 open PRs: bump goes ahead" "grep -q 'pr-opened' '$TMP/out' && [ $RC = 0 ]"
reset
frag_repo
many_files 100 > "$TMP/fx/prs.json"
run --repos o/a
check "an open PR with 100 files: fails with the reason, no write" "grep -q 'FAILED(pr-list)' '$TMP/out' && grep -q 'reached the limit of 100 files in one open PR' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
many_files 99 > "$TMP/fx/prs.json"
run --repos o/a
check "an open PR with 99 files: bump goes ahead" "grep -q 'pr-opened' '$TMP/out' && [ $RC = 0 ]"
reset
frag_repo
names 1000 feat- .md > "$TMP/fx/o_a.frags"
run --repos o/a
check "1000 changelog.d entries: fails with the reason, no write" "grep -q 'FAILED(read-fragments)' '$TMP/out' && grep -q 'reached the limit of 1000 entries' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
names 999 feat- .md > "$TMP/fx/o_a.frags"
run --repos o/a
check "999 changelog.d entries: bump goes ahead" "grep -q 'pr-opened' '$TMP/out' && [ $RC = 0 ]"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
names 300 src/f "" > "$TMP/fx/o_a.compare"
run --repos o/a
check "pin branch changing 300 files: fails with the reason, no write" "grep -q 'FAILED(fragment)' '$TMP/out' && grep -q 'changes 300 files or more' '$TMP/err' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
names 299 src/f "" > "$TMP/fx/o_a.compare"
run --repos o/a
check "pin branch changing 299 files: refreshed" "grep -q -- '-X PUT repos/o/a/contents/.github/workflows/review.yml' '$GH_LOG' && grep -q 'pr-opened' '$TMP/out' && [ $RC = 0 ]"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
many_prs 100 > "$TMP/fx/prs.json"
run --repos o/a
check "CHANGELOG repo with 100 open PRs: handled as on main" "grep -q 'pr-opened' '$TMP/out' && [ $RC = 0 ]"

echo "-- no changelog.d: branch changes are never read"
reset
caller nathan-iel-tran "$OLD" "" > "$TMP/fx/o_a.yml"
cl_fixture > "$TMP/fx/o_a.cl"
caller nathan-iel-tran "$FAR" "" > "$TMP/fx/o_a.branch"
cl_fixture > "$TMP/fx/o_a.clbranch"
printf '[{"url":"https://github.com/o/a/pull/3","headRefName":"NO-TICKET-review-pin-ccccccc"}]' > "$TMP/fx/prs.json"
FAKE_COMPARE_FAIL=1 run --repos o/a
check "CHANGELOG repo refresh makes no compare call and still updates" "! grep -q '/compare/' '$GH_LOG' && grep -q 'pr-updated' '$TMP/out' && [ $RC = 0 ]"

echo "-- changelog.d: listing failure"
reset
frag_repo
FAKE_FRAG_FAIL=1 run --repos o/a
check "a failed changelog.d listing fails the repo and writes nothing" "grep -q 'FAILED(read-fragments)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"

echo "-- changelog.d: CHANGELOG read, PR list and empty directory"
reset
frag_repo
FAKE_CL_FAIL=1 run --repos o/a
check "a failed CHANGELOG.md read fails the repo and writes nothing" "grep -q 'FAILED(read-changelog)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
FAKE_PRLIST_FAIL=1 run --repos o/a
check "a failed PR list fails the repo and writes nothing" "grep -q 'FAILED(pr-list)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
printf 'not json' > "$TMP/fx/prs.json"
run --repos o/a
check "an unreadable PR list fails the repo and writes nothing" "grep -q 'FAILED(pr-list)' '$TMP/out' && [ \$(mutations) = 0 ] && [ $RC = 1 ]"
reset
frag_repo
: > "$TMP/fx/o_a.frags"
run --repos o/a
cl_content > "$TMP/got.cl"
check "an empty changelog.d listing is handled as a CHANGELOG repo" "grep -q -- '- chore-7: .claude-review. caller pinned' '$TMP/got.cl' && ! grep -q -- '-X PUT repos/o/a/contents/changelog.d' '$GH_LOG' && [ $RC = 0 ]"

echo "-- changelog.d: dry run"
reset
frag_repo
run --dry-run --repos o/a
check "dry run plans the fragment write, makes no mutating call" "grep -q 'dry  write changelog.d/chore-8.md on NO-TICKET-review-pin-ccccccc' '$TMP/out' && [ \$(mutations) = 0 ] && ! grep -q 'dry  write CHANGELOG.md' '$TMP/out'"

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

#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $err
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PP="$REPO/bin/pr-push"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"

stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
[ "$1" = pr ] || { echo "gh: unexpected call: $*" >&2; exit 1; }
pos="" repo=""
for a in "${@:3}"; do
  case "$a" in
    -R) repo=next ;;
    --json | --jq | --body-file | .body) ;;
    -*) ;;
    *) if [ "$repo" = next ]; then repo="$a"; elif [ -z "$pos" ] && [ "${prev:-}" != --json ] && [ "${prev:-}" != --jq ] && [ "${prev:-}" != --body-file ]; then pos="$a"; fi ;;
  esac
  prev="$a"
done
echo "$2 pos=$pos repo=$repo" >>"$FAKE_CALLS"
if [ -n "$repo" ] && [ -z "$pos" ]; then echo "gh: argument required when using the --repo flag" >&2; exit 1; fi
case "$2" in
  view) cat "$FAKE_BODY" ;;
  edit)
    while [ $# -gt 0 ]; do
      case "$1" in --body-file) cp "$2" "$FAKE_BODY"; echo edited >>"$FAKE_LOG" ;; esac
      shift
    done ;;
  *) echo "gh: unexpected call: $*" >&2; exit 1 ;;
esac
FAKE
PATH="$TMP/bin:$PATH"
export FAKE_BODY="$TMP/body" FAKE_LOG="$TMP/log" FAKE_CALLS="$TMP/calls"
unset GOFLAGS

ORIGIN="$TMP/origin.git"
GIT="$TMP/repo"
git init -q --bare "$ORIGIN"
git init -q -b feat-1 "$GIT"
git -C "$GIT" config user.email t@example.com
git -C "$GIT" config user.name t
git -C "$GIT" remote add origin "$ORIGIN"
git -C "$GIT" commit -q --allow-empty -m init
git -C "$GIT" commit -q --allow-empty -m second
HEADSHA="$(git -C "$GIT" rev-parse --short=12 HEAD)"
FULL="$(git -C "$GIT" rev-parse HEAD)"

write_body() {
  : >"$FAKE_LOG"
  cat >"$FAKE_BODY" <<'BODY'
## What

one line

## Proof

1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa

<details>
<summary>Full output</summary>

```
## Proof inside the fence
</details>
ok   old
```

</details>

| Branch | File:line | Open: why |
none

## Risk + rollback

**Risk:** low
BODY
}

run() {
  rc=0
  : >"$FAKE_CALLS"
  "$PP" -C "$GIT" "$@" >"$TMP/out" 2>"$TMP/err" || rc=$?
  err="$(cat "$TMP/err")"
}

write_body
cp "$FAKE_BODY" "$TMP/before"
run -- bash -c 'printf "ok   one\nok   two\n"; echo "GOFLAGS=$GOFLAGS"'
check "success: exit 0" '[ "$rc" = 0 ]'
check "success: Proof summary names the pushed head" 'grep -qxF "2 ok, 0 FAIL, exit 0, head $HEADSHA" "$FAKE_BODY"'
check "success: footer inside the fence names the pushed head" 'grep -qxF "pr-proof: 2 ok, 0 FAIL, exit 0, head $HEADSHA" "$FAKE_BODY"'
check "success: stale head is gone" '! grep -q aaaaaaaaaaaa "$FAKE_BODY"'
check "success: Go tests run with -count=1" 'grep -qxF "GOFLAGS=-count=1" "$FAKE_BODY"'
check "success: the body was edited once" '[ "$(grep -c edited "$FAKE_LOG")" = 1 ]'
check "success: the branch was pushed at the stamped head" '[ "$(git -C "$ORIGIN" rev-parse feat-1)" = "$FULL" ]'
check "success: text after the Proof details block is kept" 'grep -qxF "| Branch | File:line | Open: why |" "$FAKE_BODY"'
check "success: old Proof output is gone" '! grep -q "ok   old" "$FAKE_BODY"'
sed -n '/^## Proof$/,$!p' "$TMP/before" >"$TMP/before.other"
sed -n '/^## Proof$/,$!p' "$FAKE_BODY" >"$TMP/after.other"
check "success: sections before Proof are untouched" 'cmp -s "$TMP/before.other" "$TMP/after.other"'
check "success: Risk section is untouched" '[ "$(sed -n "/^## Risk + rollback\$/,\$p" "$FAKE_BODY")" = "$(sed -n "/^## Risk + rollback\$/,\$p" "$TMP/before")" ]'
check "success: What section is untouched" '[ "$(sed -n "1,/^## Proof\$/p" "$FAKE_BODY" | sed -n "1,4p")" = "$(sed -n "1,4p" "$TMP/before")" ]'

write_body
git -C "$GIT" commit -q --allow-empty -m third
HEADSHA="$(git -C "$GIT" rev-parse --short=12 HEAD)"
OLDREMOTE="$(git -C "$ORIGIN" rev-parse feat-1)"
printf 'x\n' >"$GIT/dirty.txt"
run -- bash -c 'printf "ok   one\n"'
check "dirty tree: refuses" '[ "$rc" != 0 ]'
check "dirty tree: says so" 'grep -q "tree is dirty" <<<"$err"'
check "dirty tree: no body edit" '[ ! -s "$FAKE_LOG" ]'
check "dirty tree: no push" '[ "$(git -C "$ORIGIN" rev-parse feat-1)" = "$OLDREMOTE" ]'
rm -f "$GIT/dirty.txt"

run -- bash -c 'printf "ok   one\nFAIL two\n"; exit 1'
check "failing proof: refuses" '[ "$rc" != 0 ]'
check "failing proof: says so" 'grep -q "proof run failed" <<<"$err"'
check "failing proof: body untouched" '[ ! -s "$FAKE_LOG" ] && grep -q aaaaaaaaaaaa "$FAKE_BODY"'
check "failing proof: no push" '[ "$(git -C "$ORIGIN" rev-parse feat-1)" = "$OLDREMOTE" ]'

run -- bash -c 'printf "no counts here\n"'
check "proof with no counts: refuses" '[ "$rc" != 0 ] && [ ! -s "$FAKE_LOG" ]'

printf '## What\n\nx\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "no Proof section: refuses" '[ "$rc" != 0 ]'
check "no Proof section: says so" 'grep -q "no ## Proof section" <<<"$err"'
check "no Proof section: no edit, no push" '[ ! -s "$FAKE_LOG" ] && [ "$(git -C "$ORIGIN" rev-parse feat-1)" = "$OLDREMOTE" ]'

printf '## Proof\n\nhand written\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "Proof without our block: inserts it under the heading" '[ "$rc" = 0 ] && [ "$(sed -n 3p "$FAKE_BODY")" = "1 ok, 0 FAIL, exit 0, head $HEADSHA" ]'
check "Proof without our block: hand text and later sections are kept" 'grep -qxF "hand written" "$FAKE_BODY" && grep -qxF "## Risk" "$FAKE_BODY" && [ "$(grep -c "^## Proof\$" "$FAKE_BODY")" = 1 ]'
cp "$FAKE_BODY" "$TMP/once"
run -- bash -c 'printf "ok   one\n"'
check "Proof without our block: a second run gives the same body" '[ "$rc" = 0 ] && cmp -s "$FAKE_BODY" "$TMP/once"'

printf '## What\n\nx\n\n## Proof\n35 ok, 0 FAIL\n\n## Checklist\n\n- [x] y\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "typed summary and no details: inserts the block, keeps the typed line" '[ "$rc" = 0 ] && grep -qxF "35 ok, 0 FAIL" "$FAKE_BODY" && grep -qxF "<summary>Full output</summary>" "$FAKE_BODY" && grep -qxF "## Checklist" "$FAKE_BODY"'

cat >"$FAKE_BODY" <<'BODY'
## What

<details>
<summary>Notes</summary>

keep-notes

</details>

## Proof

1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa

| Run | Result |
|---|---|
| HAND-TABLE | PASS |

verify: PASS RECEIPT-BEFORE

<details>
<summary>Live check</summary>

keep-live

</details>

<details>
<summary>Full output</summary>

```
old output
pr-proof: 1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa
```

</details>

verify: PASS RECEIPT-AFTER

<details>
<summary>Other</summary>

keep-other

</details>

| Branch | File:line | Open: why |
none

## Risk + rollback

**Risk:** low
BODY
cp "$FAKE_BODY" "$TMP/multi"
run -- bash -c 'printf "ok   one\nok   two\n"'
check "several details blocks: exit 0" '[ "$rc" = 0 ]'
check "several details blocks: summary line restamped in place" '[ "$(grep -cxF "2 ok, 0 FAIL, exit 0, head $HEADSHA" "$FAKE_BODY")" = 1 ] && [ "$(sed -n 12p "$FAKE_BODY")" = "2 ok, 0 FAIL, exit 0, head $HEADSHA" ]'
check "several details blocks: stale head and old output gone" '! grep -q aaaaaaaaaaaa "$FAKE_BODY" && ! grep -q "old output" "$FAKE_BODY"'
check "several details blocks: table, receipts and foreign details kept" '(for k in HAND-TABLE RECEIPT-BEFORE RECEIPT-AFTER keep-notes keep-live keep-other "| Branch | File:line | Open: why |" "**Risk:** low"; do grep -qF -- "$k" "$FAKE_BODY" || exit 1; done)'
check "several details blocks: one Full output block" '[ "$(grep -cxF "<summary>Full output</summary>" "$FAKE_BODY")" = 1 ]'
check "several details blocks: block order is kept" '[ "$(grep -n "RECEIPT-BEFORE\|keep-live\|Full output\|RECEIPT-AFTER\|keep-other" "$FAKE_BODY" | cut -d: -f2- | tr -d "\n")" = "verify: PASS RECEIPT-BEFOREkeep-live<summary>Full output</summary>verify: PASS RECEIPT-AFTERkeep-other" ]'
cp "$FAKE_BODY" "$TMP/multi.once"
run -- bash -c 'printf "ok   one\nok   two\n"'
check "several details blocks: a second run gives the same body" '[ "$rc" = 0 ] && cmp -s "$FAKE_BODY" "$TMP/multi.once"'
check "several details blocks: sections outside Proof are byte-identical" '[ "$(sed -n 1,10p "$FAKE_BODY")" = "$(sed -n 1,10p "$TMP/multi")" ] && [ "$(sed -n "/^## Risk + rollback\$/,\$p" "$FAKE_BODY")" = "$(sed -n "/^## Risk + rollback\$/,\$p" "$TMP/multi")" ]'

printf '## Proof\n\n<details>\n<summary>Full output</summary>\n\n```\nhand pasted\n```\n\n</details>\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "a hand-pasted Full output block without our footer is not replaced" '[ "$rc" = 0 ] && grep -qxF "hand pasted" "$FAKE_BODY" && grep -qxF "1 ok, 0 FAIL, exit 0, head $HEADSHA" "$FAKE_BODY"'

printf '## Proof\n\n<details>\n<summary>Full output</summary>\n\n```\nold\npr-proof: 1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\n```\n\n</details>\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "footer but no summary line: block replaced and summary added above it" '[ "$rc" = 0 ] && [ "$(sed -n 3p "$FAKE_BODY")" = "1 ok, 0 FAIL, exit 0, head $HEADSHA" ] && ! grep -q aaaaaaaaaaaa "$FAKE_BODY" && [ "$(grep -c "^<details>\$" "$FAKE_BODY")" = 1 ]'

printf '## Proof\n\n<details>\n<summary>Full output</summary>\n\n```\nold\npr-proof: 1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\n```\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "unclosed details in Proof: a new block is inserted, the old text is kept" '[ "$rc" = 0 ] && grep -q aaaaaaaaaaaa "$FAKE_BODY" && grep -qxF "1 ok, 0 FAIL, exit 0, head $HEADSHA" "$FAKE_BODY"'

printf '## Proof\n\n```\n<details>\n<summary>Full output</summary>\n\nx\npr-proof: 1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\n\n</details>\n```\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "a Full output block inside a code fence is not replaced" '[ "$rc" = 0 ] && grep -q aaaaaaaaaaaa "$FAKE_BODY" && [ "$(grep -c "^pr-proof: " "$FAKE_BODY")" = 2 ]'

printf '## Proof\n\n<details>\n<summary>Full output</summary>\n\nhand-note-unclosed\n\n1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\n\n<details>\n<summary>Full output</summary>\n\n```\nold\npr-proof: 1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\n```\n\n</details>\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
run -- bash -c 'printf "ok   one\n"'
check "an unclosed Full output details above our block is not swallowed" '[ "$rc" = 0 ] && grep -qxF "hand-note-unclosed" "$FAKE_BODY" && ! grep -q "^old\$" "$FAKE_BODY"'

S_OLD="1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa"
F_OLD="pr-proof: $S_OLD"
NEWSUM() { echo "1 ok, 0 FAIL, exit 0, head $HEADSHA"; }
one() { run -- bash -c 'printf "ok   one\n"'; }

printf '## Proof\n\n1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa (dirty tree)\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n```\n\n</details>\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
one
check "a dirty-tree summary line is recognised as ours" '[ "$rc" = 0 ] && ! grep -q "dirty tree" "$FAKE_BODY" && [ "$(grep -c "^<details>\$" "$FAKE_BODY")" = 1 ] && ! grep -qx old "$FAKE_BODY"'

printf '## Proof\n\n<details>\n<summary>Full output</summary>\n\n```\nhand\n1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\nxxxxxxxxxx1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\n```\n\n</details>\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
one
check "a bare summary-looking line inside a hand block is not our footer" '[ "$rc" = 0 ] && grep -qxF hand "$FAKE_BODY" && [ "$(grep -c "^<details>\$" "$FAKE_BODY")" = 2 ]'

printf '## Proof\n\n<details>\n<summary>Notes</summary>\n\n```\nhand\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$F_OLD" >"$FAKE_BODY"
one
check "a details block with another summary is not replaced even with a footer" '[ "$rc" = 0 ] && grep -qxF hand "$FAKE_BODY" && grep -qxF "<summary>Notes</summary>" "$FAKE_BODY" && [ "$(grep -c "^<details>\$" "$FAKE_BODY")" = 2 ]'

printf '## What\n\n```\n## Proof\n```\n\n## Proof\n\n%s\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$S_OLD" "$F_OLD" >"$FAKE_BODY"
one
check "a fenced ## Proof heading is not the section" '[ "$rc" = 0 ] && [ "$(sed -n 4p "$FAKE_BODY")" = "## Proof" ] && ! grep -qx old "$FAKE_BODY" && grep -qxF "$(NEWSUM)" "$FAKE_BODY"'

printf '## Proof\n\n%s\n\n<details>\n<summary>Full output</summary>\n\n```\nFIRST\n%s\n```\n\n</details>\n\n%s\n\n<details>\n<summary>Full output</summary>\n\n```\nSECOND\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$S_OLD" "$F_OLD" "$S_OLD" "$F_OLD" >"$FAKE_BODY"
one
check "two of our blocks: only the first is restamped" '[ "$rc" = 0 ] && ! grep -qx FIRST "$FAKE_BODY" && grep -qx SECOND "$FAKE_BODY"'

printf '## Proof\n\n```\n<details>\n<summary>Full output</summary>\n\nhand\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$F_OLD" >"$FAKE_BODY"
one
check "a Full output opener inside a fence whose close is outside is not ours" '[ "$rc" = 0 ] && grep -qxF hand "$FAKE_BODY" && grep -qxF "$F_OLD" "$FAKE_BODY"'

printf '## Proof\n\n<details>\n\n<summary>Full output</summary>\n\n```\nold\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$F_OLD" >"$FAKE_BODY"
one
check "a blank line between <details> and <summary> is allowed" '[ "$rc" = 0 ] && ! grep -qx old "$FAKE_BODY" && grep -qxF "$(NEWSUM)" "$FAKE_BODY"'

printf '## Proof\n\n%s\n\n<details>\n<summary>Full output</summary>\n\nnote-kept\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$S_OLD" "$F_OLD" >"$FAKE_BODY"
one
check "an unclosed opener right under a summary line is not taken as our block" '[ "$rc" = 0 ] && grep -qxF note-kept "$FAKE_BODY" && ! grep -qx old "$FAKE_BODY"'

printf '## Proof\n\n%s\n\nnote\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n%s  \n```\n\n</details>\n\n## Risk\n\nlow\n' "$S_OLD" "$F_OLD" >"$FAKE_BODY"
one
check "a footer with trailing spaces still finds its summary line" '[ "$rc" = 0 ] && [ "$(grep -cxF "$(NEWSUM)" "$FAKE_BODY")" = 1 ] && ! grep -q aaaaaaaaaaaa "$FAKE_BODY"'

printf '## Proof\n\n%s\n\nhand copy above\n\n%s\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$S_OLD" "$S_OLD" "$F_OLD" >"$FAKE_BODY"
one
check "an earlier identical hand line is kept when the adjacent summary is ours" '[ "$rc" = 0 ] && [ "$(sed -n 3p "$FAKE_BODY")" = "$S_OLD" ] && [ "$(sed -n 7p "$FAKE_BODY")" = "$(NEWSUM)" ]'

printf '## Proof\n\n```\n%s\n```\n\nnote\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$S_OLD" "$F_OLD" >"$FAKE_BODY"
one
check "a fenced copy of the summary line is not replaced" '[ "$rc" = 0 ] && [ "$(sed -n 4p "$FAKE_BODY")" = "$S_OLD" ] && [ "$(grep -c "^pr-proof: " "$FAKE_BODY")" = 1 ] && [ "$(sed -n 3p "$FAKE_BODY")" = "\`\`\`" ] && [ "$(sed -n "/^<details>/,\$p" "$FAKE_BODY" | grep -c "^$(NEWSUM)\$")" = 0 ]'

printf '## Proof\n\n1 ok, 0 FAIL, exit 0, head bbbbbbbbbbbb\n\nnote\n\n<details>\n<summary>Full output</summary>\n\n```\nold\npr-proof: 1 ok, 0 FAIL, exit 0, head aaaaaaaaaaaa\npr-proof: 1 ok, 0 FAIL, exit 0, head bbbbbbbbbbbb\n```\n\n</details>\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
one
check "the last footer in the block names the summary line" '[ "$rc" = 0 ] && ! grep -q bbbbbbbbbbbb "$FAKE_BODY" && [ "$(sed -n 3p "$FAKE_BODY")" = "$(NEWSUM)" ]'

printf '## Proof\n\nhand\n\n## Risk\n\nlow\n' >"$FAKE_BODY"
one
check "insert: exact body, one blank line either side of the block" '[ "$rc" = 0 ] && [ "$(sed -n 1,2p "$FAKE_BODY" | tr "\n" "|")" = "## Proof||" ] && [ "$(grep -n "^hand\$" "$FAKE_BODY" | cut -d: -f1)" = "$(( $(grep -n "^</details>\$" "$FAKE_BODY" | cut -d: -f1) + 2 ))" ]'

printf '## Proof\n\n<details>\n<summary>Full output</summary>\n\n```\nold\n%s\n```\n\n</details>\n\n## Risk\n\nlow\n' "$F_OLD" >"$FAKE_BODY"
one
check "footer only: the new summary is followed by one blank line, then the block" '[ "$rc" = 0 ] && [ "$(sed -n 3,5p "$FAKE_BODY" | tr "\n" "|")" = "$(NEWSUM)||<details>|" ]'

write_body
run -- bash -c 'printf "ok   one\n"'
check "old-format body: block replaced, text after it kept" '[ "$rc" = 0 ] && grep -qxF "| Branch | File:line | Open: why |" "$FAKE_BODY" && ! grep -q "ok   old" "$FAKE_BODY"'

write_body
run -R o/r -- bash -c 'printf "ok   one\n"'
check "-R without --pr: succeeds, targets the current branch" '[ "$rc" = 0 ] && grep -qxF "view pos=feat-1 repo=o/r" "$FAKE_CALLS" && grep -qxF "edit pos=feat-1 repo=o/r" "$FAKE_CALLS"'
write_body
run -R o/r --pr 7 -- bash -c 'printf "ok   one\n"'
check "-R with --pr: targets that PR" '[ "$rc" = 0 ] && grep -qxF "edit pos=7 repo=o/r" "$FAKE_CALLS"'
write_body
GOFLAGS=-v run -- bash -c 'echo "GOFLAGS=$GOFLAGS"; printf "ok   one\n"'
check "existing GOFLAGS is kept and -count=1 appended" 'grep -qxF "GOFLAGS=-v -count=1" "$FAKE_BODY"'

run
check "no command: refuses" '[ "$rc" != 0 ] && grep -q "give the proof command" <<<"$err"'

exit "$fail"

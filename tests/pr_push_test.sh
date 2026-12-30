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
check "Proof without details: refuses" '[ "$rc" != 0 ] && grep -q "no closing </details>" <<<"$err"'
check "Proof without details: body untouched" '[ ! -s "$FAKE_LOG" ] && grep -q "hand written" "$FAKE_BODY"'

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

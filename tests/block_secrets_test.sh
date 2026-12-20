#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/block-secrets.sh"
fail=0
guard_tmp="$(mktemp -d)"
trap 'rm -rf "$guard_tmp"' EXIT
export CLAUDE_GUARD_LOG="$guard_tmp/guard-log.jsonl"

run() {
  local out; out="$(bash "$HOOK" <<<"$1" 2>/dev/null)"
  [ -n "$out" ] || { echo none; return; }
  jq -r '.hookSpecificOutput.permissionDecision' <<<"$out"
}
check() {
  local got; got="$(run "$3")"
  if [ "$got" = "$2" ]; then echo "ok   $1 -> $2"; else echo "FAIL $1 -> $got (want $2)"; fail=1; fi
}
bash_in() { jq -nc --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}'; }
write_in() { jq -nc --arg c "$1" '{tool_name:"Write",tool_input:{file_path:"/tmp/f",content:$c}}'; }

a36="abcdefghijklmnopqrstuvwxyz0123456789"
check "AWS access key" deny "$(bash_in "export K=AK""IAQRSTUVWXYZ234567")"
check "GitHub token" deny "$(bash_in "curl -H 'x: gh""p_${a36}'")"
check "GitHub fine-grained token" deny "$(write_in "t=github""_pat_abcdefghijklmnopqrstuvwxyz")"
check "Anthropic key" deny "$(bash_in "k=sk""-ant-abcdefghijklmnopqrstuvwxyz")"
check "OpenAI key" deny "$(bash_in "k=sk""-${a36}")"
check "Slack token" deny "$(write_in "t=xox""b-1234567890-abcdef")"
check "Stripe live key" deny "$(bash_in "k=sk""_live_abcdefghijklmnopqrstu")"
check "Google API key" deny "$(bash_in "k=AI""zaSyA-abcdefghijklmnopqrstuvwxyz01234")"
check "Private key block" deny "$(write_in "-----BEGIN RSA PRIV""ATE KEY-----")"
check "Authorization header" deny "$(bash_in "curl -H 'Authorization: Bear""er abcdefghijklmnopqrstuvwxyz'")"
check "JWT" deny "$(bash_in "t=ey""JhbGciOiJIUzI1NiJ9.ey""JzdWIiOiIxMjM0NTY3.abcdefghij")"
check "secret nested in a later JSON field" deny "$(jq -nc --arg c "k=sk""-${a36}" '{tool_input:{edits:[{old_string:"a",new_string:$c}]}}')"
check "placeholder key" none "$(bash_in "export K=AK""IAXXXXXXXXXXXXXXXX")"
check "example key" none "$(bash_in "k=sk""-ant-EXAMPLEabcdefghijklmnopqrstuv")"
check "ordinary command" none "$(bash_in 'git status && ls -la')"
check "ordinary write" none "$(write_in 'just some notes about tokens')"
check "unparseable input fails closed" deny 'not json'
check "missing tool_input fails closed" deny '{"tool_name":"Bash"}'

reason=$(bash "$HOOK" <<<"$(bash_in "k=sk""-ant-abcdefghijklmnopqrstuvwxyz")" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason')
case "$reason" in
  *'Anthropic API key'*'value not shown'*) echo "ok   deny reason names the kind, not the value" ;;
  *) echo "FAIL deny reason: $reason"; fail=1 ;;
esac
case "$reason" in *abcdefghijklmnop*) echo "FAIL reason leaks the value"; fail=1 ;; *) echo "ok   reason does not leak the value" ;; esac

nojq="$(mktemp -d)"
for b in cat bash printf; do ln -sf "$(command -v "$b")" "$nojq/$b"; done
got=$(PATH="$nojq" bash "$HOOK" <<<"$(bash_in 'git status')" 2>/dev/null | grep -o '"permissionDecision":"[a-z]*"' || true)
if [ "$got" = '"permissionDecision":"deny"' ]; then echo "ok   missing jq fails closed"; else echo "FAIL missing jq -> $got"; fail=1; fi

head -c 200000 /dev/zero | tr '\0' a > "$guard_tmp/pad"
big_write() { jq -nc --arg k "$1" --rawfile p "$guard_tmp/pad" '{tool_name:"Write",tool_input:{file_path:"/tmp/f",content:($k + " " + $p)}}'; }
nodisk() { printf '%s' "$1" | bash -c 'ulimit -f 8; exec bash "$0"' "$HOOK" 2>/dev/null; }
decision_of() { if [ -n "$1" ]; then jq -r '.hookSpecificOutput.permissionDecision' <<<"$1"; else echo none; fi; }
got="$(decision_of "$(nodisk "$(big_write "k=AK""IAQRSTUVWXYZ234567")")")"
if [ "$got" = deny ]; then echo "ok   secret in a >64 KiB write is denied when no temp file can be written"; else echo "FAIL secret in a >64 KiB write with no temp disk -> $got (want deny)"; fail=1; fi
got="$(decision_of "$(nodisk "$(big_write "just notes")")")"
if [ "$got" = none ]; then echo "ok   clean >64 KiB write passes when no temp file can be written"; else echo "FAIL clean >64 KiB write with no temp disk -> $got (want none)"; fail=1; fi
exit $fail

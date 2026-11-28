#!/bin/bash
# Feeds tool JSON to block-secrets and checks the decision.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/block-secrets.sh"
fail=0

decide() {
  local out
  out="$(printf '%s' "$1" | bash "$HOOK" 2>/dev/null || true)"
  [ -n "$out" ] || { echo none; return; }
  printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "none"'
}

expect() {
  local got
  got="$(decide "$3")"
  if [ "$got" = "$2" ]; then echo "ok   $1"; else echo "FAIL $1: $got (want $2)"; fail=1; fi
}

bash_cmd() { jq -n --arg c "$1" '{tool_name:"Bash",tool_input:{command:$c}}'; }

AWS="AKIA""ABCDEFGHIJKLMNOP"
GH="ghp_""abcdefghijklmnopqrstuvwxyz0123456789"
ANT="sk-ant-""api03-abcdefghijklmnopqrstuvwx"
KEY="-----BEGIN RSA ""PRIVATE KEY-----" # public-safety: allow (test fixture split to avoid a literal key header)
JWT="ey""JhbGciOiJIUzI1NiJ9.ey""JzdWIiOiIxMjM0NTY3ODkwIn0.abcdefghijk"
BEARER="Author""ization: Bearer abcdefghijklmnopqrstuvwxyz123456"

expect "aws key denied" deny "$(bash_cmd "export K=$AWS")"
expect "github token denied" deny "$(bash_cmd "curl -H 'x: $GH' https://x")"
expect "anthropic key denied" deny "$(bash_cmd "echo $ANT")"
expect "private key block denied" deny "$(bash_cmd "echo '$KEY'")"
expect "jwt denied" deny "$(bash_cmd "echo $JWT")"
expect "bearer header denied" deny "$(bash_cmd "curl -H \"$BEARER\" https://x")"
expect "secret in Write content denied" deny "$(jq -n --arg c "TOKEN=$GH" '{tool_name:"Write",tool_input:{file_path:"/tmp/x",content:$c}}')"
expect "secret in nested input denied" deny "$(jq -n --arg c "$GH" '{tool_input:{a:{b:[$c]}}}')"
expect "placeholder x-run allowed" none "$(bash_cmd 'export T=ghp_xxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxxx')"
expect "EXAMPLE allowed" none "$(bash_cmd "export K=AKIA""EXAMPLEEXAMPLE12")"
expect "plain command allowed" none "$(bash_cmd 'git status')"
expect "pass substitution allowed" none "$(bash_cmd 'export T=$(pass personal/token)')"
expect "unparseable input denied (fail closed)" deny 'not json'
expect "missing tool_input denied (fail closed)" deny '{"tool_name":"Bash"}'

reason="$(bash_cmd "export K=$GH" | bash "$HOOK" | jq -r '.hookSpecificOutput.permissionDecisionReason')"
case "$reason" in
  *"$GH"*) echo "FAIL reason leaks the value"; fail=1 ;;
  *GitHub*) echo "ok   reason names the kind, not the value" ;;
  *) echo "FAIL reason: $reason"; fail=1 ;;
esac

tmp="$(mktemp -d)"
for t in bash cat; do ln -sf "$(type -P "$t")" "$tmp/$t"; done
out="$(bash_cmd 'git status' | PATH="$tmp" bash "$HOOK" 2>/dev/null || true)"
case "$out" in
  *'"permissionDecision":"deny"'*jq*) echo "ok   no jq: fails closed" ;;
  *) echo "FAIL no jq: $out"; fail=1 ;;
esac
exit $fail

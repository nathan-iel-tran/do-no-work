#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
COLLECT="$ROOT/scripts/claude-review-collect.sh"
fail=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# shellcheck source=/dev/null
. "$ROOT/tests/claude_review_fixture.sh"

ok() {
  local name="$1"
  shift
  if "$@"; then
    echo "ok   - $name"
  else
    echo "FAIL - $name"
    fail=1
  fi
}

T_ANT="sk-""ant-oat01-AbCdEf123456_xyzQ"
T_GHS="gh""s_abcdefghijklmnopqrstuv0123456789"
T_PEM_B="-----BEGIN RSA PRIVATE"" KEY-----"
T_PEM_E="-----END RSA PRIVATE"" KEY-----"
T_B64="wJalrXUtnFEMI/K7MDENG+bPxRfiCYEXAMPLEKEYab12"
WS=/runner/work/r/r

jq -n --arg ws "$WS" --arg ant "$T_ANT" --arg ghs "$T_GHS" --arg b64 "$T_B64" --arg diff "$(cr_header src/a.ts)" '
  [{type: "system", subtype: "init", cwd: $ws},
   {type: "assistant", message: {content: [{type: "text", text: ("the token is " + $ant)}]}},
   {type: "assistant", message: {content: [{type: "tool_use", id: "c1", name: "Bash", input: {command: "echo hi"}}]}},
   {type: "user", message: {content: [{type: "tool_result", tool_use_id: "c1", content: ("out " + $ghs + " " + $b64)}]}},
   {type: "assistant", message: {content: [{type: "tool_use", id: "d1", name: "Bash", input: {command: ".claude-review-tools/scripts/claude-review-show.sh diff src/a.ts"}}]}},
   {type: "user", message: {content: [{type: "tool_result", tool_use_id: "d1", content: $diff}]}},
   {type: "assistant", message: {content: [{type: "tool_use", id: "r1", name: "Read", input: {file_path: ($ws + "/src/b.ts"), offset: 3, limit: 4}}]}},
   {type: "user", message: {content: [{type: "tool_result", tool_use_id: "r1", content: "file text"}]}},
   {type: "result", subtype: "success", is_error: false}]' > "$TMP/exec.json"

STRUCTURED=$(jq -n -c --arg t "found $T_ANT and $T_GHS and $T_B64 and $T_PEM_B
MIIEowIBAAKCAQEA
$T_PEM_E done" '{summary: $t, findings: [{path: "src/a.ts", start_line: 1, end_line: 1, category: "logic", severity: "nit", trigger: $t, rule_quote: "", evidence: $t}]}')

out="$TMP/out"
(cd "$TMP" && STRUCTURED_OUTPUT="$STRUCTURED" EXECUTION_FILE="$TMP/exec.json" WORKSPACE="$WS" bash "$COLLECT" "$out") > /dev/null 2>&1
ok "only the two small files are written" test "$(ls "$out" | sort | tr '\n' ' ')" = "execution-facts.json structured-output.json "
ok "no raw execution log is kept" test ! -e "$out/execution.json"
for t in "$T_ANT" "$T_GHS" "$T_B64" "MIIEowIBAAKCAQEA" "$T_PEM_B"; do
  ok "the structured output has no ${t:0:8}... secret shape" bash -c '! grep -qF -e "$1" "$2"' _ "$t" "$out/structured-output.json"
done
ok "the structured output is still valid JSON with the same shape" jq -e '(.summary | type == "string") and (.findings | length == 1)' "$out/structured-output.json"
ok "the redaction is visible" bash -c 'grep -q "\[redacted\]" "$1"' _ "$out/structured-output.json"
ok "the text around a redacted private key survives" bash -c 'jq -r .summary "$1" | grep -q "done"' _ "$out/structured-output.json"
ok "the facts name the paths read, with their windows" test "$(jq -c '.reads' "$out/execution-facts.json")" = '[{"path":"src/b.ts","start":3,"end":6}]'
ok "the facts hold the changed lines the wrapper showed" test "$(jq -c '.shown["src/a.ts"] | length' "$out/execution-facts.json")" = 2
ok "the facts have only the five known keys" test "$(jq -c 'keys' "$out/execution-facts.json")" = '["greps","headers","reads","shown","state"]'
for t in "$T_ANT" "$T_GHS" "$T_B64"; do
  ok "the facts never carry transcript text (${t:0:8}...)" bash -c '! grep -qF -e "$1" "$2"' _ "$t" "$out/execution-facts.json"
done

planted="$TMP/target"
echo "owner-secret" > "$planted"
mkdir -p "$TMP/out2"
ln -s "$planted" "$TMP/out2/structured-output.json"
(cd "$TMP" && STRUCTURED_OUTPUT='{"summary":"s","findings":[]}' EXECUTION_FILE="$TMP/exec.json" WORKSPACE="$WS" bash "$COLLECT" "$TMP/out2") > /dev/null 2>&1
ok "a file or symlink left in the output directory is not written through" test "$(cat "$planted")" = owner-secret
ok "the output directory is recreated" test ! -L "$TMP/out2/structured-output.json"

(cd "$TMP" && STRUCTURED_OUTPUT='not json at all' EXECUTION_FILE="$TMP/nope.json" WORKSPACE="$WS" bash "$COLLECT" "$TMP/out3") > /dev/null 2>&1
ok "output that is not JSON is dropped, not kept raw" test ! -s "$TMP/out3/structured-output.json"
ok "a missing execution file gives missing facts" test "$(jq -r .state "$TMP/out3/execution-facts.json")" = missing
echo "not json" > "$TMP/garbage.json"
(cd "$TMP" && STRUCTURED_OUTPUT='' EXECUTION_FILE="$TMP/garbage.json" WORKSPACE="$WS" bash "$COLLECT" "$TMP/out4") > /dev/null 2>&1
ok "an unparseable execution file gives unparseable facts" test "$(jq -r .state "$TMP/out4/execution-facts.json")" = unparseable
ok "empty model output is dropped" test ! -s "$TMP/out4/structured-output.json"
ok "--help exits 0" bash "$COLLECT" --help

[ "$fail" -eq 0 ] && echo "all passed" || { echo "failed"; exit 1; }

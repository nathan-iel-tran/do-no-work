#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $err
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/review-handback.sh"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc err=$err)"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export REVIEW_HANDBACK_STATE="$TMP/state"
export REVIEW_SAVE_BIN="$REPO/bin/review-save"
mkdir -p "$HOME/.claude/projects/p/sess/subagents"

A=$(printf 'a%.0s' $(seq 1 40))
B=$(printf 'b%.0s' $(seq 1 40))

run() {
  local type="$1" tool="$2" id="$3" msg="$4" tp="${5:-$HOME/.claude/projects/p/sess.jsonl}"
  err=$(jq -n --arg t "$type" --arg tool "$tool" --arg id "$id" --arg m "$msg" --arg tp "$tp" \
    '{hook_event_name:"PreToolUse",tool_name:$tool,agent_type:$t,agent_id:$id,transcript_path:$tp,tool_input:{message:$m}}' |
    bash "$HOOK" 2>&1 >/dev/null)
  rc=$?
}

prompt_with_sha() { printf '%s\n' "{\"type\":\"user\",\"message\":{\"role\":\"user\",\"content\":\"review head $A please\"}}" >"$HOME/.claude/projects/p/sess/subagents/agent-$1.jsonl"; }
prompt_without_sha() { printf '%s\n' '{"type":"user","message":{"role":"user","content":"review this diff from stdin"}}' >"$HOME/.claude/projects/p/sess/subagents/agent-$1.jsonl"; }

good=$'Finding one.\nReview scope: full\nReviewed head: '"$A"$'\nVERDICT: PASS'
run reviewer SubagentHandback idgood0001 "$good"
check "good full report passes" '[ "$rc" = 0 ]'

run reviewer SubagentHandback idnoverd01 $'Finding.\nReview scope: full\nReviewed head: '"$A"
check "missing verdict line is refused" '[ "$rc" = 2 ] && [[ "$err" == *"VERDICT: PASS"* ]]'

run reviewer SubagentHandback idtrail001 "$good"$'\n\nthanks'
check "text after the verdict is refused" '[ "$rc" = 2 ]'

run reviewer SubagentHandback idshort001 $'Review scope: full\nReviewed head: aaaaaaa\nVERDICT: PASS'
check "abbreviated head is refused with the line to write" '[ "$rc" = 2 ] && [[ "$err" == *"Reviewed head: <40 hex"* ]]'

run reviewer SubagentHandback idscope001 $'Reviewed head: '"$A"$'\nVERDICT: PASS'
check "missing scope line is refused" '[ "$rc" = 2 ] && [[ "$err" == *"Review scope"* ]]'

delta=$'Review scope: delta since '"$B"$'\nReviewed head: '"$A"$'\nVERDICT: PASS'
run reviewer SubagentHandback iddelta0001 "$delta"
check "delta without a model line is refused" '[ "$rc" = 2 ] && [[ "$err" == *"Reviewer model:"* ]]'

run reviewer SubagentHandback iddelta0002 $'Prior: 1 fixed\nReviewer model: claude-opus-4-8\n'"$delta"
check "delta with a model line passes" '[ "$rc" = 0 ]'

run reviewer SubagentHandback iddelta0003 $'Prior: 1 fixed\nReviewer model: claude opus\n'"$delta"
check "delta with a model line holding a space is refused" '[ "$rc" = 2 ]'

run reviewer SubagentHandback idprior0001 $'Prior: 3 maybe\n'"$good"
check "bad Prior line is refused" '[ "$rc" = 2 ] && [[ "$err" == *"Prior:"* ]]'

run reviewer SubagentHandback idprior0002 $'Prior: a.sh:4 fixed\nPrior: 7 open\n'"$good"
check "good Prior lines pass" '[ "$rc" = 0 ]'

prompt_without_sha idnosha0001
run reviewer SubagentHandback idnosha0001 $'Looks fine.\nVERDICT: PASS' "$HOME/.claude/projects/p/sess.jsonl"
check "prompt without a sha: a verdict line alone passes" '[ "$rc" = 0 ]'

prompt_with_sha idwithsha01
run reviewer SubagentHandback idwithsha01 $'Looks fine.\nVERDICT: PASS'
check "prompt with a sha: a verdict line alone is refused" '[ "$rc" = 2 ]'

bad=$'no verdict here'
run reviewer SubagentHandback idloop00001 "$bad"
check "first refusal" '[ "$rc" = 2 ]'
run reviewer SubagentHandback idloop00001 "$bad"
check "second refusal" '[ "$rc" = 2 ]'
run reviewer SubagentHandback idloop00001 "$bad"
check "third hand-back passes" '[ "$rc" = 0 ]'

run reviewer SubagentHandback ../../escape "$bad"
check "an unsafe agent id passes and writes no state outside the state dir" '[ "$rc" = 0 ] && [ ! -e "$TMP/escape" ]'

run reviewer SubagentHandback idempty0001 ""
check "an empty message passes" '[ "$rc" = 0 ]'

mkdir -p "$REVIEW_HANDBACK_STATE"; printf 'x' >"$REVIEW_HANDBACK_STATE/idstate0001"
run reviewer SubagentHandback idstate0001 "$bad"
check "a non-numeric state file counts as no refusals yet" '[ "$rc" = 2 ]'

mkdir -p "$HOME/.local/bin"; ln -s "$REPO/bin/review-save" "$HOME/.local/bin/review-save"
err=$(jq -n '{agent_type:"reviewer",tool_name:"SubagentHandback",agent_id:"idlocal0001",tool_input:{message:"x"}}' | env -u REVIEW_SAVE_BIN bash "$HOOK" 2>&1 >/dev/null); rc=$?
check "without REVIEW_SAVE_BIN or PATH the checker is found in ~/.local/bin" '[ "$rc" = 2 ]'

err=$(jq -n '{agent_type:"reviewer",tool_name:"SubagentHandback",agent_id:"idxdg00001",tool_input:{message:"x"}}' | env -u REVIEW_HANDBACK_STATE XDG_RUNTIME_DIR="$TMP/xdg" bash "$HOOK" 2>&1 >/dev/null); rc=$?
check "the refusal count lives under XDG_RUNTIME_DIR when no state dir is set" '[ "$rc" = 2 ] && [ -r "$TMP/xdg/dnw-review-handback-$(id -u)/idxdg00001" ]'

run general-purpose SubagentHandback idother0001 "$bad"
check "another agent type is never refused" '[ "$rc" = 0 ]'

run reviewer Read idother0002 "$bad"
check "another tool is never refused" '[ "$rc" = 0 ]'

err=$(printf 'not json' | bash "$HOOK" 2>&1 >/dev/null); rc=$?
check "unparseable input passes" '[ "$rc" = 0 ]'

err=$(jq -n '{agent_type:"reviewer",tool_name:"SubagentHandback",agent_id:"idcrash0001",tool_input:{message:"x"}}' | REVIEW_SAVE_BIN="$TMP/missing" PATH="/usr/bin:/bin" bash "$HOOK" 2>&1 >/dev/null); rc=$?
check "a missing checker passes the report" '[ "$rc" = 0 ]'

err=$(jq -n '{agent_type:"reviewer",tool_name:"SubagentHandback",agent_id:"idcrash0002",tool_input:{message:"x"}}' | REVIEW_HANDBACK_STATE="/dev/null/x" bash "$HOOK" 2>&1 >/dev/null); rc=$?
check "an unwritable state dir passes the report" '[ "$rc" = 0 ]'

[ "$fail" = 0 ] && echo "review_handback: all ok"
exit "$fail"

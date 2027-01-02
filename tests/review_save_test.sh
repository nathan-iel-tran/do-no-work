#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $out
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
RS="$REPO/bin/review-save"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1 (rc=$rc out=$out)"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export FAKE_DIR="$TMP/fake"
export REVIEW_SAVE_PROJECTS="$TMP/projects"
export REVIEW_SAVE_VERDICTS="$TMP/verdicts"
mkdir -p "$HOME" "$FAKE_DIR" "$TMP/bin" "$REVIEW_SAVE_VERDICTS" "$REVIEW_SAVE_PROJECTS/-proj/sess/subagents"
export PATH="$TMP/bin:$PATH"

A=$(printf 'a%.0s' $(seq 1 40))
B=$(printf 'b%.0s' $(seq 1 40))
C=$(printf 'c%.0s' $(seq 1 40))
Z=$(printf 'f%.0s' $(seq 1 40))
printf '%s\n%s\n%s\n' "$A" "$B" "$C" >"$FAKE_DIR/commits"

stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_DIR/calls"
case "$*" in
  "api --paginate repos/o/r-name/pulls/7/commits --jq .[].sha") cat "$FAKE_DIR/commits" ;;
  *) echo "gh: unexpected $*" >&2; exit 1 ;;
esac
FAKE

SUB="$REVIEW_SAVE_PROJECTS/-proj/sess/subagents"
n=0
line() { jq -cn "$@"; }

mk_sub() {
  local id="$1" type="$2" model="$3" f="$SUB/agent-$1.jsonl"
  printf '{"agentType":"%s","model":"%s","finished":true}\n' "$type" "$model" >"$SUB/agent-$id.meta.json"
  line --arg m "$model" '{type:"user",message:{role:"user",content:"review head please"}}' >"$f"
}

report_ok() {
  local id="$1" model="$2" text="$3" kind="${4:-ok}" t="toolu_$((n += 1))"
  line --arg m "$model" --arg t "$t" --arg x "$text" \
    '{type:"assistant",message:{model:$m,content:[{type:"tool_use",id:$t,name:"SubagentHandback",input:{message:$x}}]}}' >>"$SUB/agent-$id.jsonl"
  if [ "$kind" = ok ]; then
    line --arg t "$t" '{type:"user",message:{role:"user",content:[{type:"tool_result",tool_use_id:$t,content:[{type:"text",text:"{\"success\":true}"}]}]}}' >>"$SUB/agent-$id.jsonl"
  else
    line --arg t "$t" '{type:"user",message:{role:"user",content:[{type:"tool_result",tool_use_id:$t,is_error:true,content:"hook error"}]}}' >>"$SUB/agent-$id.jsonl"
  fi
}

rep() { printf 'Finding about %s.\nReview scope: full\nReviewed head: %s\nVERDICT: %s' "$3" "$1" "$2"; }

go() { out=$(bash "$RS" "$@" 2>&1); rc=$?; }
files() { ls "$REVIEW_SAVE_VERDICTS" | tr '\n' ' '; }
same() { [ "$(cat "$1")" = "$2" ]; }

R1=$(rep "$A" BLOCK one)
mk_sub abuilder01 reviewer claude-opus-5-5
report_ok abuilder01 claude-opus-5-5 "$R1"
go o/r-name 7
check "builder-started reviewer is saved under its agent id" '[ "$rc" = 0 ] && same "$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa-abuilder01.md" "$R1"'
check "the saved file is the report byte for byte, no added newline" '[ "$(wc -c <"$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa-abuilder01.md")" = "${#R1}" ]'

go o/r-name 7
check "second run: exit 0, no file changes, nothing saved twice" '[ "$rc" = 0 ] && [ "$(files)" = "r-name-7-aaaaaaa-abuilder01.md " ] && [[ "$out" == *"already saved"* ]]'

R2=$(rep "$A" PASS two)
mk_sub amain00002 reviewer claude-opus-5-5
report_ok amain00002 claude-opus-5-5 "$R2"
go o/r-name 7
check "two reviews of one head: two files" '[ "$rc" = 0 ] && same "$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa-amain00002.md" "$R2" && [ "$(ls "$REVIEW_SAVE_VERDICTS" | wc -l | tr -d " ")" = 2 ]'

R3=$(rep "$B" BLOCK three)
R4=$(printf 'Prior: 1 fixed\nReviewer model: claude-opus-5-5\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS' "$B" "$C")
mk_sub aresumed03 reviewer claude-opus-5-5
report_ok aresumed03 claude-opus-5-5 "$R3"
report_ok aresumed03 claude-opus-5-5 "$R4"
go o/r-name 7
check "resumed reviewer: both reports saved by their own heads" 'same "$REVIEW_SAVE_VERDICTS/r-name-7-bbbbbbb-aresumed03.md" "$R3" && same "$REVIEW_SAVE_VERDICTS/r-name-7-ccccccc-aresumed03.md" "$R4"'

RF=$(rep "$C" BLOCK fixed)
mk_sub arefused04 reviewer claude-opus-5-5
report_ok arefused04 claude-opus-5-5 "no verdict line here" refused
report_ok arefused04 claude-opus-5-5 "$RF"
go o/r-name 7
check "refused then fixed: only the delivered report is saved" 'same "$REVIEW_SAVE_VERDICTS/r-name-7-ccccccc-arefused04.md" "$RF" && ! grep -rq "no verdict line" "$REVIEW_SAVE_VERDICTS"'

mk_sub aother0005 general-purpose claude-opus-5-5
report_ok aother0005 claude-opus-5-5 "$(rep "$B" PASS other)"
before=$(files)
go o/r-name 7
check "wrong agent type is not saved" '[ "$(files)" = "$before" ]'

mk_sub aforeign06 reviewer claude-opus-5-5
report_ok aforeign06 claude-opus-5-5 "$(rep "$Z" PASS foreign)"
go o/r-name 7
check "a head that is not a commit of the PR is skipped with the reason" '[ "$(files)" = "$before" ] && [[ "$out" == *"not a commit of o/r-name#7"* ]]'

mk_sub amodel0007 reviewer claude-opus-5-5
report_ok amodel0007 claude-opus-5-5 "$(printf 'Reviewer model: claude-opus-9-9\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS' "$A" "$B")"
go o/r-name 7
check "a model line the transcript did not use is skipped" '[ "$(files)" = "$before" ] && [[ "$out" == *"model"* ]]'

mk_sub aplain0008 reviewer claude-opus-5-5
report_ok aplain0008 claude-opus-5-5 "$(printf 'Looks fine.\nReviewed head: %s\nnothing else.' "$A")"
go o/r-name 7
check "a report with no verdict line is skipped" '[ "$(files)" = "$before" ] && [[ "$out" == *"verdict line"* ]]'

mk_sub ainterrupt1 reviewer claude-opus-5-5
go o/r-name 7
check "an interrupted reviewer (user record only) is skipped and does not fail the run" '[ "$rc" = 0 ] && [[ "$out" == *"ainterrupt1: no assistant record yet"* ]]'
rm -f "$SUB/agent-ainterrupt1.jsonl"
go o/r-name 7
check "a reviewer with metadata and no transcript file is skipped, not a failure" '[ "$rc" = 0 ] && [[ "$out" == *"ainterrupt1: no transcript file"* ]]'
rm -f "$SUB/agent-ainterrupt1.meta.json"

mk_sub ahalf00014 reviewer claude-opus-5-5
report_ok ahalf00014 claude-opus-5-5 "$(rep "$A" PASS half)"
printf '{"type":"assistant","message":{"model":"claude-opus' >>"$SUB/agent-ahalf00014.jsonl"
go o/r-name 7
check "a half-written last line does not fail the run" '[ "$rc" = 0 ] && same "$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa-ahalf00014.md" "$(rep "$A" PASS half)"'

D1=$(rep "$C" BLOCK first)
D2=$(rep "$C" PASS second)
mk_sub adup000015 reviewer claude-opus-5-5
report_ok adup000015 claude-opus-5-5 "$D1"
report_ok adup000015 claude-opus-5-5 "$D2"
go o/r-name 7
check "two delivered reports on one head: the last is saved, the earlier skipped with a message" 'same "$REVIEW_SAVE_VERDICTS/r-name-7-ccccccc-adup000015.md" "$D2" && [[ "$out" == *"adup000015 ccccccc: a later report of the same run covers this head"* ]]'

G1=$(rep "$B" BLOCK goodfirst)
mk_sub abadlast16 reviewer claude-opus-5-5
report_ok abadlast16 claude-opus-5-5 "$G1"
report_ok abadlast16 claude-opus-5-5 "$(printf '%s\nthanks' "$G1")"
go o/r-name 7
check "a last report that is skipped does not hide the valid one before it" 'same "$REVIEW_SAVE_VERDICTS/r-name-7-bbbbbbb-abadlast16.md" "$G1"'

mk_sub asuffix017 reviewer "claude-opus-5-5[1m]"
report_ok asuffix017 "claude-opus-5-5[1m]" "$(printf 'Reviewer model: claude-opus-5-5\nReview scope: delta since %s\nReviewed head: %s\nVERDICT: PASS' "$A" "$C")"
go o/r-name 7
check "a model line matches the transcript model without its context suffix" '[ -e "$REVIEW_SAVE_VERDICTS/r-name-7-ccccccc-asuffix017.md" ]'

mk_sub anohead018 reviewer claude-opus-5-5
report_ok anohead018 claude-opus-5-5 $'Finding.\nVERDICT: PASS'
go o/r-name 7
check "a delivered report with no head line is skipped with the reason" '[[ "$out" == *"anohead018: no '"'"'Reviewed head: <40 hex>'"'"' line"* ]]'

go o/r-name
check "a missing pr argument is a usage error" '[ "$rc" = 2 ]'

mk_sub anonobj019 reviewer claude-opus-5-5
report_ok anonobj019 claude-opus-5-5 "$(rep "$A" PASS nonobj)"
printf '123\n' >>"$SUB/agent-anonobj019.jsonl"
go o/r-name 7
check "a JSON line that is not an object is ignored" '[ "$rc" = 0 ] && [ -e "$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa-anonobj019.md" ]'

mk_sub aunknown09 reviewer claude-opus-5-5
printf '%s\n' '{"kind":"something-new"}' >"$SUB/agent-aunknown09.jsonl"
go o/r-name 7
check "an unknown transcript format is refused loudly" '[ "$rc" = 1 ] && [[ "$out" == *"unknown transcript format"* ]] && [[ "$out" == *"aunknown09"* ]]'
rm -f "$SUB/agent-aunknown09.jsonl" "$SUB/agent-aunknown09.meta.json"

printf '%s\n' '{"agentType":"reviewer"' >"$SUB/agent-abadmeta10.meta.json"
go o/r-name 7
check "an unreadable meta file of a transcript is refused loudly" '[ "$rc" = 1 ] && [[ "$out" == *"abadmeta10"* ]]'
rm -f "$SUB/agent-abadmeta10.meta.json"

HL="$REVIEW_SAVE_PROJECTS/-proj/hhhhhhhh-1111-2222-3333-444444444444.jsonl"
RH=$(rep "$B" PASS headless)
{
  line '{type:"agent-setting",agentSetting:"reviewer"}'
  line '{type:"user",message:{role:"user",content:"review"}}'
  line --arg x "$RH" '{type:"assistant",message:{model:"claude-opus-5-5",content:[{type:"text",text:$x}]}}'
} >"$HL"
go o/r-name 7
check "headless reviewer session is saved under its session id" 'same "$REVIEW_SAVE_VERDICTS/r-name-7-bbbbbbb-hhhhhhhh-1111-2222-3333-444444444444.md" "$RH"'

OTHER="$REVIEW_SAVE_PROJECTS/-proj/oooooooo-1111-2222-3333-444444444444.jsonl"
{
  line '{type:"agent-setting",agentSetting:"chief"}'
  line --arg x "$(rep "$A" PASS chief)" '{type:"assistant",message:{model:"claude-opus-5-5",content:[{type:"text",text:$x}]}}'
} >"$OTHER"
before=$(files)
go o/r-name 7
check "a headless session of another agent is ignored" '[ "$(files)" = "$before" ]'
rm -f "$OTHER"

old=$(rep "$A" BLOCK oldcopy)
mk_sub aoldsame11 reviewer claude-opus-5-5
report_ok aoldsame11 claude-opus-5-5 "$old"
printf '%s\n' "$old" >"$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa.md"
go o/r-name 7
check "a report already saved the old way is not saved again" '[ ! -e "$REVIEW_SAVE_VERDICTS/r-name-7-aaaaaaa-aoldsame11.md" ] && [[ "$out" == *"already saved"* ]]'

mk_sub aclash0012 reviewer claude-opus-5-5
report_ok aclash0012 claude-opus-5-5 "$(rep "$C" PASS clash)"
printf 'altered\n' >"$REVIEW_SAVE_VERDICTS/r-name-7-ccccccc-aclash0012.md"
go o/r-name 7
check "a saved file that differs from its report is never overwritten and fails" '[ "$rc" = 1 ] && [ "$(cat "$REVIEW_SAVE_VERDICTS/r-name-7-ccccccc-aclash0012.md")" = altered ] && [[ "$out" == *"differs"* ]]'

rm -rf "$REVIEW_SAVE_PROJECTS"; mkdir -p "$REVIEW_SAVE_PROJECTS"
go o/r-name 7
check "no reviewer report at all exits 1" '[ "$rc" = 1 ] && [[ "$out" == *"no reviewer report"* ]]'

go o/r-name notanumber
check "bad pr number is a usage error" '[ "$rc" = 2 ]'
go "bad repo" 7
check "bad repo is a usage error" '[ "$rc" = 2 ]'

go --verify
check "--verify without arguments is a usage error" '[ "$rc" = 2 ]'
go --verify bad "$TMP/commits-none"
check "--verify with a bad agent id is a usage error" '[ "$rc" = 2 ]'
go --verify goodid0001
check "--verify with no file is a usage error" '[ "$rc" = 2 ]'
rc=0; out=$(printf 'Review scope: full\nReviewed head: %s\nVERDICT: PASS' "$A" | bash "$RS" --check-report 2>&1) || rc=$?
check "--check-report accepts a good report" '[ "$rc" = 0 ]'
rc=0; out=$(printf 'Review scope: full\nVERDICT: PASS' | bash "$RS" --check-report 2>&1) || rc=$?
check "--check-report refuses and names the line" '[ "$rc" = 1 ] && [[ "$out" == *"Reviewed head"* ]]'
rc=0; out=$(printf 'fine\nVERDICT: PASS' | bash "$RS" --check-report --no-head 2>&1) || rc=$?
check "--check-report --no-head takes the verdict line alone" '[ "$rc" = 0 ]'

[ "$fail" = 0 ] && echo "review_save: all ok"
exit "$fail"

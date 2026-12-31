#!/bin/bash
set -euo pipefail
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"

echo "-- cross-host claims"

CBIN="$TMP/claimbin"
mkdir -p "$CBIN"
cat >"$CBIN/gh" <<'EOF'
#!/bin/bash
set -uo pipefail
G="$FAKE/gh"
[ "${1:-}" = api ] || exec "$BASE_GH" "$@"
shift
args=("$@")
method=GET path="" body=""
while [ $# -gt 0 ]; do
  case "$1" in
    -X) method="$2"; shift 2 ;;
    -f) case "$2" in body=*) body="${2#body=}" ;; esac; shift 2 ;;
    -F) shift 2 ;;
    -*) shift ;;
    *) [ -n "$path" ] || path="$1"; shift ;;
  esac
done
case "$method $path" in
  "POST repos/"*"/issues/"*"/comments" | "PATCH repos/"*"/issues/comments/"* | "DELETE repos/"*"/issues/comments/"* | "GET repos/"*"/issues/"*"/comments") ;;
  *) exec "$BASE_GH" api "${args[@]}" ;;
esac
{ printf 'gh api'; for a in "${args[@]}"; do printf ' %s' "${a//$'\n'/\\n}"; done; printf '\n'; } >>"$G/calls.log"
die() { echo "$1" >&2; exit 1; }
[ "$method" = GET ] || [ ! -f "$G/fail_$method" ] || die "gh: HTTP 500"
iso() { jq -rn --argjson t "$(cat "$G/clock" 2>/dev/null || echo 1767225600)" '$t | todate'; }
append() {
  local f="$1" login="$2" text="$3" id
  mkdir -p "$G/comments"
  [ -f "$f" ] || echo '[]' >"$f"
  id=$(($(cat "$G/comment_seq" 2>/dev/null || echo 1000) + 1))
  echo "$id" >"$G/comment_seq"
  jq -c --argjson id "$id" --arg l "$login" --arg b "$text" --arg t "$(iso)" '. + [{id: $id, user: {login: $l}, body: $b, created_at: $t, updated_at: $t}]' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
  LAST_ID="$id"
}
store_of() {
  local f
  for f in "$G"/comments/*.json; do
    [ -f "$f" ] || continue
    if jq -e --argjson id "${path##*/}" 'any(.[]; .id == $id)' "$f" >/dev/null; then printf '%s\n' "$f"; return 0; fi
  done
  return 1
}
rival() {
  local r="$G/$1"
  [ -f "$r" ] || return 0
  append "$G/comments/$k.json" "$(jq -r .login "$r")" "$(jq -r .body "$r")"
  rm -f "$r"
}
login="$(cat "$G/login" 2>/dev/null || echo alice)"
case "$method" in
  POST)
    k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/comments$#\1__\2__\3#')"
    rival rival_before
    [ ! -f "$G/post_bad" ] || { echo '{}'; exit 0; }
    append "$G/comments/$k.json" "$login" "$body"
    jq -c --argjson id "$LAST_ID" 'map(select(.id == $id)) | .[0]' "$G/comments/$k.json"
    rival rival_after
    ;;
  PATCH)
    f="$(store_of)" || die "gh: Not Found (HTTP 404)"
    jq -c --argjson id "${path##*/}" --arg b "$body" --arg t "$(iso)" 'map(if .id == $id then .body = $b | .updated_at = $t else . end)' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    echo '{}'
    ;;
  DELETE)
    f="$(store_of)" || die "gh: Not Found (HTTP 404)"
    jq -c --argjson id "${path##*/}" 'map(select(.id != $id))' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
    ;;
  GET)
    k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/comments$#\1__\2__\3#')"
    [ ! -f "$G/comments_fail_$k" ] || die "gh: HTTP 502"
    f="$G/comments/$k.json"
    [ -f "$f" ] || { echo '[]'; exit 0; }
    size="$(cat "$G/page_size" 2>/dev/null || echo 100)"
    pages=$((($(jq length "$f") + size - 1) / size))
    [ "$pages" -gt 0 ] || pages=1
    for ((p = 0; p < pages; p++)); do
      [ "$(cat "$G/read_fail_page" 2>/dev/null || echo 0)" != "$((p + 1))" ] || die "gh: HTTP 502"
      jq -c --argjson s "$size" --argjson p "$p" '.[$p * $s:($p + 1) * $s]' "$f"
    done
    ;;
esac
EOF
chmod +x "$CBIN/gh"
export BASE_GH="$FAKEBIN/gh"

HA="" HB=""
use_dir() {
  T="$1"
  export HOME="$T/home" TEAM_CONFIG_DIR="$T/cfg" TEAM_STATE_DIR="$T/state" TMPDIR="$T/tmp" FAKE="$T/fake"
  export PATH="$CBIN:$FAKEBIN:$ORIG_PATH"
}
world() {
  new_env
  HA="$T"
  new_env
  HB="$T"
  rm -rf "$HB/fake/gh"
  ln -s "$HA/fake/gh" "$HB/fake/gh"
  local h
  for h in "$HA" "$HB"; do
    use_dir "$h"
    cfg '. + {cross_host_claims: true, claim_stale_minutes: 30}'
  done
  use_dir "$HA"
  export FAKE_CLAUDE_MODE=sleep
  trusted_issue o/app 1 ready
}
G() { printf '%s' "$HA/fake/gh"; }
advance() { echo $(($(cat "$(G)/clock" 2>/dev/null || echo 1767225600) + $1)) >"$(G)/clock"; }
ckey() { printf 'o__app__1'; }
cfile() { printf '%s/comments/o__app__1.json' "$(G)"; }
claims_in() { jq -r '[.[] | select(.body | startswith("<!-- dnw-claim"))] | length' "$(cfile)"; }
host_id() { cat "$1/state/host-id"; }
claim_line() { printf '<!-- dnw-claim:v1 host=%s nonce=%s -->\nTeam dispatcher claim.' "$1" "$2"; }
rival() { jq -nc --arg l "$2" --arg b "$3" '{login: $l, body: $b}' >"$(G)/$1"; }
rival_claim() { rival "$1" "${2:-Bob}" "$(claim_line bbbbbbbbbbbbbbbb 1111111111111111)"; }
verb_calls() { grep -cE -- "$1" "$(G)/calls.log" || true; }
started() { wait_for claude_started eng; }
no_engineer() { ! claude_started eng; }
not_claimed() { ! has "$(labels_of o/app 1)" claimed:eng; }
wake_calls() { grep -cE 'issue edit|issue comment|pr create|pr comment' "$(G)/calls.log" || true; }

echo "-- off"
new_env
trusted_issue o/app 1 ready
export FAKE_CLAUDE_MODE=sleep
tick
base_calls="$(sed "s#$T#T#g" "$FAKE/gh/calls.log")"
check "off: no host id, no claim directory" none_exist "$T/state/host-id" "$T/state/claims"
new_env
cfg '. + {cross_host_claims: false}'
trusted_issue o/app 1 ready
tick
check "off: key false makes the same calls as no key" eq "$(sed "s#$T#T#g" "$FAKE/gh/calls.log")" "$base_calls"
check "off: no claim comment call" test "$(grep -c 'issue' "$FAKE/gh/calls.log" || true)" -gt 0
check "off: no host id file" none_exist "$T/state/host-id" "$T/state/claims"
check "off: no comments API call" eq "$(grep -c 'comments' "$FAKE/gh/calls.log" || true)" 0

echo "-- take"
world
use_dir "$HA"
tick
check "take: tick ok" eq "$RC" 0
check "take: engineer started" started
check "take: one claim comment" eq "$(claims_in)" 1
check "take: claimed:eng set" has "$(labels_of o/app 1)" claimed:eng
check "take: host id is 16 hex digits" eq "$(host_id "$HA" | grep -cE '^[0-9a-f]{16}$')" 1
check "take: claim names the host id" has "$(jq -r '.[0].body' "$(cfile)")" "host=$(host_id "$HA")"
check "take: claim leaks no path, host or user name" lacks "$(cat "$(cfile)")" "$HA"
check "take: claim leaks no host name" lacks "$(cat "$(cfile)")" "$(hostname)"
check "take: one post, one read" eq "$(verb_calls 'api -X POST')$(verb_calls 'api repos/o/app/issues/1/comments')" "11"
id1="$(host_id "$HA")"
check "take: host id is stable across ticks" eq "$(tick && host_id "$HA")" "$id1"
check "take: host ids differ between hosts" test "$(use_dir "$HB" && tick && host_id "$HB")" != "$id1"
use_dir "$HA"

echo "-- order"
world
rival_claim rival_after
tick
check "after: a later claim loses to ours" started
check "after: we hold the labels" has "$(labels_of o/app 1)" claimed:eng
world
rival_claim rival_before
tick
check "before: an earlier claim wins" no_engineer
check "before: no label edit" not_claimed
check "before: loser deletes its claim" eq "$(claims_in)" 1
check "before: the remaining claim is the rival's" has "$(jq -r '.[0].body' "$(cfile)")" bbbbbbbbbbbbbbbb
check "before: losing is not an error" eq "$RC" 0
check "before: no issue edit" eq "$(verb_calls 'issue edit')" 0

echo "-- two real hosts"
world
tick
check "real: first host runs" started
set_labels o/app 1 ready
add_events o/app 1 alice
use_dir "$HB"
tick
check "real: second host loses to a live claim" eq "$(claude_started eng && echo y || echo n)" n
check "real: second host leaves one claim" eq "$(claims_in)" 1
check "real: second host not an error" eq "$RC" 0
check "real: second host keeps no claim file" none_exist "$HB/state/claims/$(ckey)"

echo "-- renewal"
world
tick
before="$(jq -r '.[0].updated_at' "$(cfile)")"
advance 600
tick
check "renew: updated_at moves" test "$(jq -r '.[0].updated_at' "$(cfile)")" != "$before"
check "renew: one patch" eq "$(verb_calls 'api -X PATCH')" 1
check "renew: still one claim" eq "$(claims_in)" 1
advance 4000
tick
check "renew: a lone host past the stale limit keeps its claim" eq "$(rec "$(ckey)" .status)" running
check "renew: engineer alive" alive_pid "$(cat "$HA/state/runs/$(ckey).pid")"

echo "-- stale takeover and waking"
world
tick
pidA="$(cat "$HA/state/runs/$(ckey).pid")"
advance 1900
set_labels o/app 1 ready
add_events o/app 1 alice
use_dir "$HB"
FAKE_CLAUDE_MODE=sleep tick
check "takeover: second host starts after a stale claim" started
check "takeover: second host holds the labels" has "$(labels_of o/app 1)" claimed:eng
use_dir "$HA"
edits="$(wake_calls)"
tick
check "wake: engineer stopped" wait_for gone "$pidA"
check "wake: record superseded" eq "$(rec "$(ckey)" .status)" superseded
check "wake: worktree kept" test -d "$HA/state/worktrees/$(ckey)"
check "wake: no label, comment or PR call" eq "$(wake_calls)" "$edits"
check "wake: other host's claim stays" eq "$(claims_in)" 1
check "wake: claim file gone" none_exist "$HA/state/claims/$(ckey)"
check "wake: team-status says superseded" has "$("$REPO/bin/team-status")" superseded
check "wake: a second wake does nothing more" eq "$(tick && wake_calls)" "$edits"

echo "-- release"
world
export FAKE_CLAUDE_MODE=blocked FAKE_REASON=nope
tick
wait_run "$(ckey)"
tick
check "release: blocked run drops its claim in the same tick" eq "$(claims_in)" 0
check "release: claim file removed" none_exist "$HA/state/claims/$(ckey)"
world
export FAKE_CLAUDE_MODE=handoff
tick
wait_run "$(ckey)"
tick
check "release: a handoff keeps its claim" eq "$(claims_in)" 1

echo "-- crash"
world
use_dir "$HA"
tick
set_labels o/app 1 ready
rm -f "$HA/state/runs/$(ckey).json" "$HA/state/runs/$(ckey).pid"
check "crash: file left after posting is released" test -f "$HA/state/claims/$(ckey)"
tick
check "crash: orphan claim deleted, a new one wins" eq "$(claims_in)" 1
world
tick
set_labels o/app 1 ready
rm -rf "$HA/state/claims" "$HA/state/runs/$(ckey).json" "$HA/state/runs/$(ckey).pid"
tick
check "crash: own claim with no file does not block the host" eq "$(claims_in)" 1

echo "-- failures"
world
: >"$(G)/fail_POST"
tick
check "post fails: error, no start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
check "post fails: no label edit" eq "$(verb_calls 'issue edit')" 0
world
: >"$HA/fake/gh/comments_fail_o__app__1"
tick
check "read fails: error, no start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
check "read fails: claim withdrawn" eq "$(claims_in)" 0
check "read fails: no label edit" eq "$(verb_calls 'issue edit')" 0
world
echo 1 >"$(G)/page_size"
echo 2 >"$(G)/read_fail_page"
add_comment o/app 1 carol "chat"
tick
check "page 2 fails: error, no start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
world
rival_claim rival_before
: >"$(G)/fail_DELETE"
tick
check "withdraw fails: error, no start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
check "withdraw fails: file kept for a retry" test -f "$HA/state/claims/$(ckey)"
rm -f "$(G)/fail_DELETE"
tick
check "withdraw retry: file released" none_exist "$HA/state/claims/$(ckey)"
world
tick
: >"$(G)/fail_PATCH"
tick
check "renew fails: error counted" eq "$RC" 1
check "renew fails: engineer left alone" eq "$(rec "$(ckey)" .status)" running
rm -f "$(G)/fail_PATCH"
world
tick
: >"$HA/fake/gh/comments_fail_o__app__1"
tick
check "renew read fails: error, run kept" eq "$RC$(rec "$(ckey)" .status)" 1running

echo "-- state and resume paths"
world
: >"$(G)/post_bad"
tick
check "post answer without an id: error, no start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
world
mkdir -p "$HA/state"
echo 'not-a-host-id' >"$HA/state/host-id"
tick
check "damaged host id: error, no start, no comment call" eq "$RC$(claude_started eng && echo y || echo n)$(verb_calls 'comments')" 1n0
world
tick
echo 'garbage' >"$HA/state/claims/$(ckey)"
tick
check "unreadable claim file: error, run left alone" eq "$RC$(rec "$(ckey)" .status)" 1running
world
tick
rm -f "$HA/state/claims/$(ckey)"
tick
check "running run with no claim takes one" test -f "$HA/state/claims/$(ckey)"
check "running run with no claim: the old comment is replaced" eq "$(claims_in)" 1
world
export FAKE_CLAUDE_MODE=handoff
tick
wait_run "$(ckey)"
set_labels o/app 1 ""
tick
check "handoff whose issue lost claimed:eng: claim released" none_exist "$HA/state/claims/$(ckey)"
check "handoff whose issue lost claimed:eng: comment deleted" eq "$(claims_in)" 0
world
mkdir -p "$HA/state/runs"
jq -nc '{repo: "o/app", issue: 1, status: "handoff", runs: 1, started: "2026-01-01T00:00:00Z", ended: "2026-01-01T00:01:00Z", pr: "", reason: "", worktree: "none"}' >"$HA/state/runs/$(ckey).json"
jq -nc '{title: "Issue 1", body: "Do the thing"}' >"$HA/state/runs/$(ckey).approved"
set_labels o/app 1 claimed:eng
rival_claim rival_before
tick
check "resume without a claim loses to a live one" eq "$(rec "$(ckey)" .status)" handoff
check "resume without a claim leaves one claim" eq "$(claims_in)" 1
advance 1900
tick
check "resume takes the claim once the other is stale" has "$(jq -r '[.[] | select(.body | startswith("<!-- dnw-claim"))] | .[-1].body' "$(cfile)")" "host=$(host_id "$HA")"

echo "-- trust and shape"
world
rival_claim rival_before mallory
tick
check "forged: untrusted lower claim is ignored" started
world
rival_claim rival_after Bob
rival rival_before Bob '<!-- dnw-claim:v1 host=zz -->'
tick
check "malformed: trusted bad claim stops the start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
world
rival rival_before mallory '<!-- dnw-claim:v1 host=zz -->'
tick
check "malformed by an outsider: ignored" started
world
echo mallory >"$(G)/login"
tick
check "own claim by an author outside label_actors: error, no start" eq "$RC$(claude_started eng && echo y || echo n)" 1n
world
echo 2 >"$(G)/page_size"
for i in 1 2 3 4; do add_comment o/app 1 carol "chat $i"; done
rival_claim rival_before
tick
check "pages: a claim on a later page still wins" no_engineer

echo
# shellcheck disable=SC2154 # pass and fail are set by the sourced fixture
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/claude-notify.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT

mkdir -p "$tmp/bin"
stub_install "$tmp/bin" curl <<'SH'
#!/bin/bash
url=""; data=""
while [ $# -gt 0 ]; do
  case "$1" in -d) data="$2"; shift ;; http*) url="$1" ;; esac
  shift
done
case "$url" in
  */users/@me/channels) echo '{"id":"chan1"}' ;;
  */messages) printf '%s' "$data" >>"$FAKE_CURL_OUT"; echo '{"id":"msg1"}' ;;
esac
SH
printf 'DISCORD_BOT_TOKEN=x\nDISCORD_OWNER_ID=1\n' >"$tmp/env"

export CLAUDE_NOTIFY_ENV="$tmp/env" CLAUDE_NOTIFY_STATE="$tmp/state" CLAUDE_NOTIFY_SYNC=1
export CURL="$tmp/bin/curl" FAKE_CURL_OUT="$tmp/out"

content() { python3 -I -c 'import json,sys;print(json.loads(sys.stdin.read())["content"])' <"$tmp/out"; }
send_hook() {
  rm -f "$tmp/out"; rm -rf "$tmp/state"
  bash "$HOOK" <<<"$1" >/dev/null 2>&1 || true
  [ -f "$tmp/out" ] || return 0
  content
}
check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1"; printf '  want: %s\n  got:  %s\n' "$2" "$3"; fail=1; fi
}
contains() {
  case "$3" in *"$2"*) echo "ok   $1" ;; *) echo "FAIL $1 (missing: $2)"; printf '  got: %s\n' "$3"; fail=1 ;; esac
}
lacks() {
  case "$3" in *"$2"*) echo "FAIL $1 (found: $2)"; fail=1 ;; *) echo "ok   $1" ;; esac
}
host=WSL; [ "$(uname -s)" = Darwin ] && host=macOS
dot="·"
fence='```'

perm() { jq -nc --arg c "$1" --arg cwd "${2:-/home/u/Github/do-no-work-fmt}" \
  '{hook_event_name:"PermissionRequest",session_id:"1f53a849-aaaa",cwd:$cwd,tool_name:"Bash",tool_input:{command:$c}}'; }
note() { jq -nc --arg t "$1" --arg m "$2" \
  '{hook_event_name:"Notification",session_id:"1f29474f-bbbb",cwd:"/home/u/Github",notification_type:$t,message:$m}'; }

got="$(send_hook "$(perm 'gh pr merge 12')")"
want="### 🔐 Approval needed $dot do-no-work-fmt
-# $host $dot 1f53a849 $dot Bash
$fence
gh pr merge 12
$fence"
check "approval format" "$want" "$got"

got="$(send_hook "$(perm "echo $fence ; rm x \`id\`")")"
fences="$(grep -c '```' <<<"$got" || true)"
check "backticks cannot break out of the block" "2" "$fences"
contains "backticks are replaced, text kept" "echo ’’’ ; rm x ’id’" "$got"

hdr="Authori""zation: Bear""er abcdefghijklmnopqrstuvwx"
got="$(send_hook "$(perm "curl -H \"$hdr\" https://x")")"
contains "approval still redacts" "[REDACTED]" "$got"
lacks "approval leaks no token" "abcdefghijklmnopqrstuvwx" "$got"

got="$(send_hook "$(perm "export GH_TO""KEN=supersecretvalue1")")"
lacks "assignment secret redacted" "supersecretvalue1" "$got"

long="$(printf 'a%.0s ' $(seq 1 200))"
got="$(send_hook "$(perm "$long")")"
contains "long detail truncated" "…" "$got"

got="$(send_hook "$(note idle_prompt 'Claude is waiting for your input')")"
want="### ⏳ Waiting for you $dot Github
-# $host $dot 1f29474f"
check "waiting drops the default body" "$want" "$got"

got="$(send_hook "$(note '' 'Custom ask')")"
contains "waiting keeps a custom body" "Custom ask" "$got"
contains "waiting header" "### ⏳ Waiting for you $dot Github" "$got"

got="$(send_hook "$(note auth_success 'Signed in')")"
want="### 🔔 auth_success $dot Github
-# $host $dot 1f29474f
Signed in"
check "other notification type" "$want" "$got"

send_hook "$(note idle_prompt 'Claude is waiting for your input')" >/dev/null
rm -f "$tmp/out"
bash "$HOOK" <<<"$(note idle_prompt 'Claude is waiting for your input')" >/dev/null 2>&1
if [ -f "$tmp/out" ]; then echo "FAIL dedupe within window"; fail=1; else echo "ok   dedupe within window"; fi

got="$(send_hook '{"hook_event_name":"Stop","session_id":"s"}')"
check "unknown event sends nothing" "" "$got"

rm -f "$tmp/out"
bash "$HOOK" --message "hello there" >/dev/null 2>&1
check "--message sends text unchanged" "hello there" "$(content)"
exit $fail

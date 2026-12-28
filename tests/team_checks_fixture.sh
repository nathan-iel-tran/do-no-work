#!/bin/bash
# shellcheck disable=SC2034,SC2153 # the suites that source this file read its variables and set REPO
. "$REPO/tests/exec_cache_lib.sh"

export GIT_ALLOW_PROTOCOL=file:https:ssh GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_TODAY TEAM_FENCE TEAM_CFG GH_TOKEN GITHUB_TOKEN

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

fx_gh() {
  cat >"$FAKEBIN/gh" <<'EOF'
#!/bin/bash
set -uo pipefail
G="$FAKE/gh"
all="$*"
. "$FAKE_GH_LIB"
{ printf 'gh'; for a in "$@"; do printf ' %s' "${a//$'\n'/\\n}"; done; printf '\n'; } >>"$G/calls.log"
fk() { printf '%s__%s' "${1%%/*}" "${1#*/}"; }
die() { echo "$1" >&2; exit "${2:-1}"; }
repo="" body="" pos=() add=() del=() kv=()
while [ $# -gt 0 ]; do
  case "$1" in
    -R) repo="$2"; shift 2 ;;
    --add-label) add+=("$2"); shift 2 ;;
    --remove-label) del+=("$2"); shift 2 ;;
    --body) body="$2"; shift 2 ;;
    --body-file) body="$(cat "$2")"; shift 2 ;;
    -f | -F) kv+=("$2"); shift 2 ;;
    --json | --limit | --state | --sort | --order | --color | --description | --jq | -q | -H | --label | --owner) shift 2 ;;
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
        printf 'ISSUE %s#%s: %s\n' "$repo" "$n" "${body//$'\n'/\\n}" >>"$G/comments.log"
        printf 'https://github.com/%s/issues/%s#issuecomment-1\n' "$repo" "$n"
        ;;
      *) die "fake gh: unhandled: $*" 99 ;;
    esac
    ;;
  label) ;;
  repo)
    case "${pos[1]:-}" in
      view) fake_repo_view "${pos[2]}" ;;
      *) git clone -q "$FAKE/remotes/${pos[2]%%/*}__${pos[2]#*/}.git" "${pos[3]}" || die "gh: clone failed" ;;
    esac
    ;;
  pr)
    pk "${pos[2]:-}"
    k="$PK"
    case "${pos[1]:-}" in
      view)
        case "$all" in
          *headRefOid*)
            n=$(($(cat "$G/headcalls" 2>/dev/null || echo 0) + 1))
            echo "$n" >"$G/headcalls"
            if [ -f "$G/head_flip" ] && [ "$n" -ge 2 ]; then
              jq -c '.headRefOid = "ffffffffffffffffffffffffffffffffffffffff"' "$G/prs/$k.json"
              exit 0
            fi
            ;;
        esac
        cat "$G/prs/$k.json" || die "gh: Could not resolve to a PullRequest"
        ;;
      comment)
        [ ! -f "$G/prcomment_fail" ] || die "gh: HTTP 500"
        printf 'PR %s: %s\n' "${pos[2]}" "${body//$'\n'/\\n}" >>"$G/comments.log"
        printf '%s\n' "$body" >"$G/prs/$k.comment.txt"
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
        jq -c '{data: {repository: {issue: {title, body, lastEditedAt: (.lastEditedAt // null)}}}}' "$G/issues/$k.json" || die "gh: Could not resolve to an issue"
        ;;
      repos/*/issues/*/events)
        k="$(printf '%s' "$path" | sed -E 's#^repos/([^/]+)/([^/]+)/issues/([0-9]+)/events$#\1__\2__\3#')"
        if [ -f "$G/events/$k.json" ]; then cat "$G/events/$k.json"; else echo '[]'; fi
        ;;
      repos/*/rules/branches/*)
        pk2="$(fk "$(printf '%s' "$path" | sed -E 's#^repos/([^/]+/[^/]+)/.*#\1#')")"
        if [ -f "$G/protection/$pk2.rules_fail" ]; then
          rules_msg="$(cat "$G/protection/$pk2.rules_fail")"
          die "gh: ${rules_msg:-HTTP 500}"
        fi
        if [ -f "$G/protection/$pk2.rules" ]; then cat "$G/protection/$pk2.rules"; else echo '[{"type":"deletion"},{"type":"non_fast_forward"},{"type":"pull_request"}]'; fi
        ;;
      repos/*/branches/*/protection)
        pk2="$(fk "$(printf '%s' "$path" | sed -E 's#^repos/([^/]+/[^/]+)/.*#\1#')")"
        printf '%s\n' "$path" >>"$G/protection/classic.calls"
        if [ -f "$G/protection/$pk2.classic_fail" ]; then
          classic_msg="$(cat "$G/protection/$pk2.classic_fail")"
          die "gh: ${classic_msg:-Resource not accessible by personal access token (HTTP 403)}"
        fi
        if [ -f "$G/protection/$pk2.classic" ]; then cat "$G/protection/$pk2.classic"; else die "gh: Branch not protected (HTTP 404)"; fi
        ;;
      repos/*/contents/.github/workflows/review.yml) echo 'uses: claude-review.yml' ;;
      repos/*/contents/scripts/*)
        [ ! -f "$G/checker_fail" ] || die "gh: HTTP 502"
        name="${path#*/contents/scripts/}"
        name="${name%%\?*}"
        printf '%s\n' "$path" >>"$G/checker_fetches.log"
        cat "$FAKE/checker/$name" || die "gh: Not Found (HTTP 404)"
        ;;
      *) die "fake gh: unhandled: $*" 99 ;;
    esac
    ;;
  *) die "fake gh: unhandled: $*" 99 ;;
esac
EOF
}

fx_claude() {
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
env | grep -E '^(DNW_TEAM_ROLE|TEAM_KEY|DNW_TEAM_IO)=' >"$C/calls/$tag.env" || true
env | sort >"$C/calls/$tag.fullenv"
[ -n "${FAKE_EDIT_TEAM_JSON:-}" ] && { mkdir -p .claude; printf '%s\n' "$FAKE_EDIT_TEAM_JSON" >.claude/team.json; }
mkdir -p "$DNW_TEAM_IO"
if [ -n "${FAKE_COMMIT_FILE:-}" ]; then
  cpath="${FAKE_COMMIT_FILE%%=*}"
  [ -z "${FAKE_BRANCH:-}" ] || git switch -q -c "$FAKE_BRANCH"
  mkdir -p "$(dirname "$cpath")"
  printf '%s\n' "${FAKE_COMMIT_FILE#*=}" >"$cpath"
  git add -A -- "$cpath" && git commit -q -m "engineer change"
  sha="${FAKE_HEAD_OVERRIDE:-$(git rev-parse HEAD)}"
  [ -z "${FAKE_DIRTY:-}" ] || printf 'dirty\n' >>README.md
  jq -c --arg h "$sha" --arg n "${FAKE_PR_BRANCH:-${FAKE_BRANCH:-eng-branch}}" --argjson c "${FAKE_PR_CROSS:-false}" \
    '. + {headRefOid: $h, headRefName: $n, isCrossRepository: $c}' "$FAKE/gh/prs/o__app__34.json" >"$FAKE/gh/prs/o__app__34.json.tmp"
  mv "$FAKE/gh/prs/o__app__34.json.tmp" "$FAKE/gh/prs/o__app__34.json"
fi
[ -z "${FAKE_DROP_SANDBOX:-}" ] || rm -f "$TMPDIR/bwrap.on" "$TMPDIR/sbx.on"
[ -z "${FAKE_DROP_PROTECTION:-}" ] || printf '[]\n' >"$FAKE/gh/protection/o__app.rules"
[ -z "${FAKE_BASELINE_COPY:-}" ] || cp "$TEAM_STATE_DIR/gitcfg/o__app" "$FAKE_BASELINE_COPY"
[ -z "${FAKE_PLANT_CONFIG:-}" ] || git config "${FAKE_PLANT_CONFIG%% *}" "${FAKE_PLANT_CONFIG#* }"
[ -z "${FAKE_ENGINEER_CMD:-}" ] || eval "$FAKE_ENGINEER_CMD"
case "${FAKE_CLAUDE_MODE:-pr}" in
  pr) printf '{"status":"pr","pr":"%s"}\n' "$FAKE_PR_URL" >"$DNW_TEAM_IO/result.json" ;;
  handoff) printf '{"status":"handoff"}\n' >"$DNW_TEAM_IO/result.json"; printf 'commit: abc123\n' >"$DNW_TEAM_IO/HANDOFF.md" ;;
  blocked) jq -nc --arg r "$FAKE_REASON" '{status: "blocked", reason: $r}' >"$DNW_TEAM_IO/result.json" ;;
  nores) ;;
esac
[ -z "${FAKE_CLAUDE_STDOUT:-}" ] || cat "$FAKE_CLAUDE_STDOUT"
exit "${FAKE_CLAUDE_EXIT:-0}"
EOF
}

fx_chain_exit_trap() {
  local add="$1" prev
  prev="$(trap -p EXIT)"
  if [ -n "$prev" ]; then
    eval "set -- $prev"
    prev="$3"
  fi
  # shellcheck disable=SC2064 # the trap text is built now on purpose: it carries the earlier trap and a fixed path
  trap "${prev:+$prev$'\n'}$add" EXIT
}

fx_init() {
  export FAKE_GH_LIB="$REPO/tests/team_fake_gh_repo.sh"
  TMP="$(mktemp -d)"
  fx_chain_exit_trap "rm -rf '$TMP'"
  FAKEBIN="$TMP/fakebin"
  ORIG_PATH="$PATH"
  mkdir -p "$FAKEBIN"
  fx_gh
  fx_claude
  cat >"$FAKEBIN/swr" <<'EOF'
#!/bin/bash
mkdir -p "$FAKE/removed"
mv "$1" "$FAKE/removed/"
EOF
  cat >"$FAKEBIN/pre-commit" <<'EOF'
#!/bin/bash
D="$(cat "$(dirname "$0")/bwrap.dir")"
F="${FAKE:-$D/../fake}"
printf '%s|%s\n' "$(pwd -P)" "$*" >>"$F/precommit.calls"
if [ -f "$F/precommit_missing" ]; then echo "pre-commit: command not found" >&2; exit 127; fi
if [ "${1:-}" = run ]; then
  printf 'GIT_DIR=%s GIT_WORK_TREE=%s\n' "${GIT_DIR:-}" "${GIT_WORK_TREE:-}" >>"$D/precommit.env"
  cfg=.pre-commit-config.yaml prev=""
  for a in "$@"; do
    [ "$prev" = -c ] && cfg="$a"
    prev="$a"
  done
  [ ! -f "$cfg" ] || cp "$cfg" "$D/precommit.cfg.seen"
  if grep -q strict-hook "$cfg" 2>/dev/null; then echo "strict-hook.......Failed" >&2; exit 1; fi
  if [ -f "$F/precommit_run_fail" ]; then echo "trailing-whitespace.......Failed - files were modified by this hook" >&2; exit 1; fi
  echo "all hooks passed"
  exit 0
fi
if [ -f "$F/precommit_fail" ]; then echo "Cowardly refusing to install hooks with core.hooksPath set" >&2; exit 1; fi
exit 0
EOF
  cat >"$FAKEBIN/bwrap" <<'BWRAP'
#!/bin/bash
D="$(cat "$(dirname "$0")/bwrap.dir")"
if [ ! -f "$D/bwrap.on" ]; then echo "bwrap: setting up uid map: Permission denied" >&2; exit 1; fi
printf '%s\n' "$*" >>"$D/bwrap.calls"
if [ -f "$D/bwrap.real" ]; then exec "$(cat "$D/bwrap.real")" "$@"; fi
while [ $# -gt 0 ]; do
  if [ "$1" = -- ]; then shift; break; fi
  shift
done
exec "$@"
BWRAP
  cat >"$FAKEBIN/uname" <<'UNAME'
#!/bin/bash
if [ "${1:-}" = -s ]; then
  if [ -f "$TMPDIR/uname.darwin" ]; then echo Darwin; else echo Linux; fi
  exit 0
fi
PATH=/usr/bin:/bin exec uname "$@"
UNAME
  cat >"$FAKEBIN/sandbox-exec" <<'SBX'
#!/bin/bash
D="$(cat "$(dirname "$0")/bwrap.dir")"
if [ ! -f "$D/sbx.on" ]; then echo "sandbox-exec: sandbox_apply: Operation not permitted" >&2; exit 71; fi
printf '%s\n' "$*" >>"$D/sbx.calls"
case "${1:-}" in
  -f) cp "$2" "$D/sbx.profile"; shift 2 ;;
  -p) shift 2 ;;
esac
exec "$@"
SBX
  printf '#!/bin/bash\nexit 0\n' >"$FAKEBIN/socat"
  chmod +x "$FAKEBIN/gh" "$FAKEBIN/claude" "$FAKEBIN/swr" "$FAKEBIN/pre-commit" "$FAKEBIN/bwrap" "$FAKEBIN/uname" "$FAKEBIN/sandbox-exec" "$FAKEBIN/socat"
  BASE='{"owners":["o"],"allow_repos":["o/*"],"label_actors":["alice"],"engine_repo":"o/engine","eng_env":["FAKE*","GIT_*"],"allow_unsandboxed_checks":true}'
  # shellcheck source=tests/fixtures/team-app/setup.sh
  . "$REPO/tests/fixtures/team-app/setup.sh"
  fake_app_init "$FAKEBIN"
  BASE="$(jq -c --argjson app "$FAKE_APP_CFG" '. + $app' <<<"$BASE")"
  N=0
  T="" OUT="" ERR="" RC=0
}

rkey() { printf '%s__%s__%s' "${1%%/*}" "${1#*/}" "$2"; }
rk() { printf '%s__%s' "${1%%/*}" "${1#*/}"; }

FX_SEED_REMOTE=""
fx_build_seed_remote() {
  FX_SEED_REMOTE="$TMP/seed-remote.git"
  git init -q -b main "$TMP/seed-work"
  printf 'hello\n' >"$TMP/seed-work/README.md"
  git -C "$TMP/seed-work" add README.md
  git -C "$TMP/seed-work" commit -q -m init
  git clone -q --bare "$TMP/seed-work" "$FX_SEED_REMOTE"
}

fx_remote() {
  [ -n "$FX_SEED_REMOTE" ] || fx_build_seed_remote
  cp -R "$FX_SEED_REMOTE" "$FAKE/remotes/$(rk "$1").git"
}

fx_remote_file() {
  local repo="$1" path="$2" content="$3" branch="${4:-main}" k work
  k="$(rk "$repo")"
  work="$FAKE/work-$k-$RANDOM"
  git clone -q "$FAKE/remotes/$k.git" "$work"
  if [ "$branch" != main ]; then git -C "$work" checkout -q -b "$branch"; fi
  mkdir -p "$work/$(dirname "$path")"
  printf '%s\n' "$content" >"$work/$path"
  git -C "$work" add -A
  git -C "$work" commit -q -m "add $path"
  git -C "$work" push -q origin "HEAD:$branch"
  rm -rf "$work"
}

fx_team_json() {
  local src="$1" work n i name run
  work="$FAKE/work-team-$RANDOM"
  git clone -q "$FAKE/remotes/o__app.git" "$work"
  mkdir -p "$work/.claude" "$work/scripts"
  n="$(jq '(.checks // []) | length' <<<"$src")"
  for ((i = 0; i < n; i++)); do
    name="$(jq -r ".checks[$i].name" <<<"$src")"
    run="$(jq -r ".checks[$i].run" <<<"$src")"
    printf '#!/bin/bash\n%s\n' "$run" >"$work/scripts/$name.sh"
    chmod +x "$work/scripts/$name.sh"
  done
  jq -c 'if has("checks") then .checks |= map(.run = "./scripts/\(.name).sh") else . end' <<<"$src" >"$work/.claude/team.json"
  git -C "$work" add -A
  git -C "$work" commit -q -m "add team.json and check scripts"
  git -C "$work" push -q origin HEAD:main
  rm -rf "$work"
}

fx_new_env() {
  N=$((N + 1))
  T="$TMP/e$N"
  mkdir -p "$T/home" "$T/cfg" "$T/state" "$T/bin" "$T/tmp" "$T/fake/seed" "$T/fake/remotes" \
    "$T/fake/gh/issues" "$T/fake/gh/events" "$T/fake/gh/prs" "$T/fake/gh/protection" "$T/fake/claude/calls" "$T/fake/checker"
  : >"$T/fake/gh/calls.log"
  : >"$T/fake/gh/comments.log"
  cp "$REPO/tests/fixtures/fleet-comment-check/"* "$T/fake/checker/"
  printf '%s' "$T/tmp" >"$FAKEBIN/bwrap.dir"
  cp "$REPO/bin/team-lib.sh" "$REPO/bin/team-authority.sh" "$REPO/bin/team-recovery-lib.sh" "$T/bin/"
  fx_install "$REPO/bin/team-dispatch" "$T/bin"
  fx_install "$FAKEBIN/swr" "$T/bin/safe-worktree-remove"
  export HOME="$T/home" TEAM_CONFIG_DIR="$T/cfg" TEAM_STATE_DIR="$T/state" TMPDIR="$T/tmp" FAKE="$T/fake"
  export PATH="$FAKEBIN:$ORIG_PATH"
  export FAKE_PR_URL="https://github.com/o/app/pull/34"
  unset FAKE_CLAUDE_MODE FAKE_CLAUDE_EXIT FAKE_REASON FAKE_EDIT_TEAM_JSON FAKE_CLAUDE_STDOUT TEAM_FENCE FAKE_COMMIT_FILE FAKE_HEAD_OVERRIDE FAKE_DIRTY FAKE_BRANCH FAKE_PR_BRANCH FAKE_PR_CROSS FAKE_PLANT_CONFIG FAKE_BASELINE_COPY FAKE_DROP_SANDBOX FAKE_DROP_PROTECTION FAKE_ENGINEER_CMD WSL_DISTRO_NAME WSL_INTEROP
  printf '%s\n' "$BASE" >"$TEAM_CONFIG_DIR/config.json"
  fx_remote o/app
  fx_issue o/app 1
  fx_pr
}

fx_protection() { printf '%s\n' "$2" >"$FAKE/gh/protection/o__app.$1"; }

fx_cfg() { jq -c "$1" <<<"$BASE" >"$TEAM_CONFIG_DIR/config.json"; }

fx_issue() {
  jq -nc --arg repo "$1" --argjson n "$2" '
    {repository: {name: ($repo | split("/")[1]), nameWithOwner: $repo}, number: $n, title: "Issue \($n)", body: "Do the thing",
     labels: [{name: "ready"}], url: "https://github.com/\($repo)/issues/\($n)", state: "OPEN", createdAt: "2026-01-01T00:01:00Z"}' \
    >"$FAKE/gh/issues/$(rkey "$1" "$2").json"
  printf '[{"event":"labeled","label":{"name":"ready"},"actor":{"login":"alice"},"created_at":"2026-01-01T00:00:00Z"}]\n' \
    >"$FAKE/gh/events/$(rkey "$1" "$2").json"
}

fx_pr() {
  jq -nc --arg b "$GOOD_BODY" '{body: $b, state: "OPEN"}' >"$FAKE/gh/prs/o__app__34.json"
}

GOOD_BODY=$'## Summary\nDid it\n\n## Lessons\n- one fact'

tick() {
  RC=0
  OUT="$("$T/bin/team-dispatch" "$@" 2>"$T/err")" || RC=$?
  ERR="$(cat "$T/err")"
  cat "$T/err" >>"$T/err.all"
}
errall() { cat "$T/err.all"; }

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

fx_run() {
  tick --once o/app#1
  if [ -f "$TEAM_STATE_DIR/runs/o__app__1.pid" ]; then
    wait_run o__app__1
    tick
  fi
}

rec() { jq -r "$2" "$TEAM_STATE_DIR/runs/$1.json"; }
claude_file() { local f; for f in "$FAKE/claude/calls"/eng.*."$1"; do if [ -e "$f" ]; then echo "$f"; return 0; fi; done; }
nclaude() { local f n=0; for f in "$FAKE/claude/calls"/eng.*.args; do [ ! -e "$f" ] || n=$((n + 1)); done; echo "$n"; }
comments() { cat "$FAKE/gh/comments.log"; }
tools_arg() { grep -F 'Bash(git:*)' "$(claude_file args)" | head -n 1; }
wt1() { printf '%s' "$TEAM_STATE_DIR/worktrees/o__app__1"; }

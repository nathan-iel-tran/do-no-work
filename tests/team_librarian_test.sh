#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
# shellcheck disable=SC2016 # single-quoted bash -c bodies and jq programs: the dollar variables belong to the inner program
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
BIN="$REPO/bin/team-librarian"
REAL_GIT="$(command -v git)"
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
jqt() { jq -e "$@" >/dev/null; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
lacks() { ! has "$1" "$2"; }
file_has() { grep -Fq -- "$2" "$1"; }
file_lacks() { ! grep -Fq -- "$2" "$1"; }
file_line() { grep -Fxq -- "$2" "$1"; }
count_in() { grep -c -- "$2" "$1" || true; }
missing() { [ ! -e "$1" ]; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
export TEAM_TODAY=2026-12-16
export TEAM_NOW=2026-12-16T15:30:00Z
export FAKE_DIR="$TMP/fake"
export SEED_DIR="$TMP/seed"
export REAL_GIT
export GIT_AUTHOR_NAME=Tester GIT_AUTHOR_EMAIL=tester@example.com
export GIT_COMMITTER_NAME=Tester GIT_COMMITTER_EMAIL=tester@example.com
export GIT_CONFIG_NOSYSTEM=1 GIT_CONFIG_GLOBAL=/dev/null
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_FENCE TEAM_CFG GIT_DIR GIT_WORK_TREE CLAUDE_NOTIFY_ENV

mkdir -p "$TMP/bin"
export PATH="$TMP/bin:$PATH"

stub_install "$TMP/bin" gh <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_DIR/gh.log"
if [ "${1:-}" != search ] || { [ "${2:-}" != prs ] && [ "${2:-}" != repos ]; }; then
  echo "fake gh: unexpected call: $*" >&2
  exit 99
fi
owner=""
window=""
prev=""
for a in "$@"; do
  if [ "$prev" = --owner ]; then owner="$a"; fi
  if [ "$prev" = --merged-at ]; then window="$a"; fi
  prev="$a"
done
if [ "$2" = repos ]; then
  if [ -f "$FAKE_DIR/gh/topic-fail-$owner" ]; then
    echo "gh: HTTP 502" >&2
    exit 1
  fi
  if [ -f "$FAKE_DIR/gh/topic-$owner.json" ]; then cat "$FAKE_DIR/gh/topic-$owner.json"; else echo '[]'; fi
  exit 0
fi
if [ -f "$FAKE_DIR/gh/fail-$owner" ]; then
  echo "gh: HTTP 502" >&2
  exit 1
fi
if [ ! -f "$FAKE_DIR/gh/prs-$owner.json" ]; then echo '[]'; exit 0; fi
if ! jq -e . "$FAKE_DIR/gh/prs-$owner.json" >/dev/null 2>&1; then window=""; fi
case "$window" in
  *..*) jq --arg a "${window%%..*}" --arg b "${window##*..}" 'map(select((._mergedAt // null) == null or (._mergedAt >= $a and ._mergedAt <= $b)))' "$FAKE_DIR/gh/prs-$owner.json" ;;
  *) cat "$FAKE_DIR/gh/prs-$owner.json" ;;
esac
EOF

stub_install "$TMP/bin" claude <<'EOF'
#!/bin/bash
{
  printf -- '--call--\n'
  printf 'cwd=%s\n' "$PWD"
  for a in "$@"; do printf 'arg=%s\n' "$a"; done
} >>"$FAKE_DIR/claude.log"
prev=""
for a in "$@"; do
  [ "$prev" != --settings ] || printf 'settings=%s\n' "$(jq -c . "$a")" >>"$FAKE_DIR/claude.log"
  [ "$prev" != --agents ] || printf 'agents=%s\n' "$(jq -c . "$a")" >>"$FAKE_DIR/claude.log"
  prev="$a"
done
if [ -f "$PWD/.librarian-input.md" ]; then cp "$PWD/.librarian-input.md" "$FAKE_DIR/agent-input.md"; fi
printf '{"type":"result","is_error":false}\n'
if [ -f "$FAKE_DIR/claude.script" ]; then . "$FAKE_DIR/claude.script"; fi
exit 0
EOF

stub_install "$TMP/bin" git <<'EOF'
#!/bin/bash
if [ -z "${GIT_LOG_OFF:-}" ]; then printf '%s\n' "$*" >>"$FAKE_DIR/git.log"; fi
if [ -n "${GIT_FAIL_CHECKOUT:-}" ]; then
  case " $* " in *" checkout "*)
    echo "fake git: checkout refused" >&2
    exit 1
    ;;
  esac
fi
exec "$REAL_GIT" "$@"
EOF

cat >"$TMP/reindex.sh" <<'EOF'
#!/bin/bash
if [ "$("$REAL_GIT" --git-dir="$TMP_REMOTE" rev-parse main)" = "$("$REAL_GIT" -C "$TEAM_CONFIG_DIR" rev-parse HEAD)" ]; then
  touch "$FAKE_DIR/reindexed-after-push"
fi
touch "$FAKE_DIR/reindexed"
exit "${REINDEX_EXIT:-0}"
EOF
export TMP_REMOTE="$TMP/remote.git"

BASE_CFG='{"owners":["o","p"],"allow_repos":["o/*","p/*"],"deny_repos":["o/secret"],"engine_repo":"o/engine","label_actors":["o"],"stale_after_days":45,"daily_log":""}'

cfg_git() { "$REAL_GIT" -C "$TEAM_CONFIG_DIR" "$@"; }
seed_git() { GIT_LOG_OFF=1 "$REAL_GIT" -C "$SEED_DIR" "$@"; }
remote_head() { "$REAL_GIT" --git-dir="$TMP/remote.git" rev-parse main; }
cfg_head() { cfg_git rev-parse HEAD; }
cfg_clean() { [ -z "$(cfg_git status --porcelain --untracked-files=all)" ]; }
no_rebase() { [ ! -d "$TEAM_CONFIG_DIR/.git/rebase-merge" ] && [ ! -d "$TEAM_CONFIG_DIR/.git/rebase-apply" ]; }
forced_push() { grep -Eq '(^| )(--force|--force-with-lease|--force-if-includes|-f|--delete|--mirror|-d)( |$)|\+refs' "$FAKE_DIR/git.log"; }
claude_calls() { count_in "$FAKE_DIR/claude.log" '^--call--$'; }
claude_args() { grep '^arg=' "$FAKE_DIR/claude.log" | sed 's/^arg=//' | tr '\n' '|'; }

new_world() {
  local patch="${1:-.}"
  rm -rf "$TMP/remote.git" "$SEED_DIR" "$TEAM_CONFIG_DIR" "$TEAM_STATE_DIR" "$FAKE_DIR" "$HOME" "$TMP/daily.md"
  mkdir -p "$FAKE_DIR/gh" "$HOME/.claude/hooks" "$HOME/.claude/agents"
  cp "$REPO/claude/agents/"*.md "$HOME/.claude/agents/"
  export GIT_LOG_OFF=1
  "$REAL_GIT" init -q --bare -b main "$TMP/remote.git"
  "$REAL_GIT" init -q -b main "$SEED_DIR"
  jq --arg tmp "$TMP" --arg daily "$TMP/daily.md" "($patch)" <<<"$BASE_CFG" >"$SEED_DIR/config.json"
  mkdir -p "$SEED_DIR/lessons"
  printf '# Lessons\n\nReadme text.\n' >"$SEED_DIR/lessons/README.md"
  printf -- '---\ntitle: Existing\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/0]\ncreated: 2026-01-01\nlast_verified: 2026-12-01\n---\nExisting body.\n' >"$SEED_DIR/lessons/existing.md"
  seed_git add -A
  seed_git commit -q -m "seed"
  seed_git remote add origin "$TMP/remote.git"
  seed_git push -q origin main
  "$REAL_GIT" clone -q "$TMP/remote.git" "$TEAM_CONFIG_DIR"
  printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"$FAKE_DIR/notify.log"\n' >"$HOME/.claude/hooks/claude-notify.sh"
  unset GIT_LOG_OFF
  : >"$FAKE_DIR/git.log"
  : >"$FAKE_DIR/claude.log"
  : >"$FAKE_DIR/gh.log"
  : >"$FAKE_DIR/notify.log"
  agent_adds_alpha
}

write_daily() {
  cat >"$TMP/daily.md" <<'EOF'
# Daily log

## 2026-12-17

- 09:00 newer day

## 2026-12-16

- 08:00 earlier entry

## 2026-12-14

- old entry
EOF
}

add_pr() {
  local f="$FAKE_DIR/gh/prs-${1%%/*}.json"
  [ -f "$f" ] || echo '[]' >"$f"
  jq --arg nwo "$1" --argjson n "$2" --arg t "$3" --arg b "$4" --arg author "${5:-o}" --arg merged "${6:-}" \
    '. + [{repository: {name: ($nwo | split("/")[1]), nameWithOwner: $nwo}, number: $n, title: $t, url: ("https://github.com/" + $nwo + "/pull/" + ($n | tostring)), body: $b, author: {login: $author}} + (if $merged == "" then {} else {_mergedAt: $merged} end)]' \
    "$f" >"$f.new"
  mv "$f.new" "$f"
}

agent_adds_alpha() {
  cat >"$FAKE_DIR/claude.script" <<'EOF'
mkdir -p lessons
printf -- '---\ntitle: Alpha\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/1]\ncreated: 2026-12-16\nlast_verified: 2026-12-16\n---\nAlpha body.\n' >lessons/alpha.md
printf '{"added":1,"merged":1,"stale":0}\n' >.librarian-result.json
EOF
}

agent_script() { cat >"$FAKE_DIR/claude.script"; }

seed_lesson() {
  local extra=""
  [ -z "${3:-}" ] || extra="$3"$'\n'
  printf -- '---\ntitle: %s\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/0]\ncreated: 2025-01-01\nlast_verified: %s\n%s---\nBody of %s.\n' "$1" "$2" "$extra" "$1" >"$SEED_DIR/lessons/$1.md"
}
sync_seed() {
  seed_git add -A
  seed_git commit -q -m "seed lessons"
  seed_git push -q origin main
  cfg_git pull -q --rebase
  : >"$FAKE_DIR/git.log"
}
changed_names() { cfg_git diff-tree --no-commit-id --name-status -r HEAD | paste -sd' ' -; }

add_standard_prs() {
  add_pr o/app 1 "Fix cache key" $'## Summary\nx\n\n## Lessons\n- SECRET-LESSON-ONE use jq -e\n- second lesson\n\n## Risk\nFOOTER-TEXT is not a lesson\n'
  add_pr o/app 2 "Crlf body" $'## Lessons\r\n- CRLF-LESSON works\r\n'
  add_pr o/secret 3 "Denied repo" $'## Lessons\n- DENIED-LESSON\n'
  add_pr o/engine 4 "Engine repo" $'## Lessons\n- ENGINE-LESSON\n'
  add_pr o/app 5 "No lessons section" $'## Summary\nNOLESSON-BODY\n'
  add_pr o/app 6 "None only" $'## Lessons\n- none\n'
  add_pr o/app 7 "Sub heading" $'## Lessons\n### Sub\n- SUBHEAD-LESSON\n## Next\nAFTER-LESSON\n'
  add_pr p/lib 8 "Second owner" $'## Lessons\n- SECOND-OWNER-LESSON\n'
}

RC=0 OUT="" ERR=""
run_lib() {
  RC=0
  OUT="$("$BIN" "$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

echo "-- usage and arguments"
new_world
run_lib --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: team-librarian"
check "--help documents --dry-run" has "$OUT" "--dry-run"
check "--help documents --date" has "$OUT" "--date"
run_lib -h
check "-h exits 0" eq "$RC" 0
run_lib --bogus
check "unknown flag exits 2" eq "$RC" 2
check "unknown flag is named" has "$ERR" "--bogus"
run_lib --date
check "--date without a value exits 2" eq "$RC" 2
run_lib --date 16/12/2026
check "malformed --date exits 2" eq "$RC" 2
check "malformed --date explains" has "$ERR" "YYYY-MM-DD"
run_lib extra
check "positional argument exits 2" eq "$RC" 2
check "argument errors never call gh" eq "$(wc -c <"$FAKE_DIR/gh.log" | tr -d ' ')" 0

echo "-- config errors"
new_world
TEAM_CONFIG_DIR="$TMP/nowhere" run_lib
check "missing config exits 2" eq "$RC" 2
check "missing config message prefix" has "$ERR" "team: config:"
check "missing config points at examples/team/" has "$ERR" "examples/team/"
new_world '. + {bogus: 1}'
run_lib
check "unknown config key exits 2" eq "$RC" 2
check "unknown config key is named" has "$ERR" 'unknown key "bogus"'
check "config errors never call claude" eq "$(claude_calls)" 0

echo "-- night with lessons"
new_world
write_daily
cp "$TMP/daily.md" "$TMP/daily.orig"
jq --arg d "$TMP/daily.md" '.daily_log = $d' "$SEED_DIR/config.json" >"$TMP/c.json"
cp "$TMP/c.json" "$SEED_DIR/config.json"
seed_git add -A && seed_git commit -q -m "daily log" && seed_git push -q origin main
cfg_git pull -q --rebase
: >"$FAKE_DIR/git.log"
add_standard_prs
BEFORE="$(cfg_head)"
BEFORE_COUNT="$(cfg_git rev-list --count HEAD)"
run_lib
check "exit 0" eq "$RC" 0
check "one commit added" eq "$(cfg_git rev-list --count HEAD)" "$((BEFORE_COUNT + 1))"
check "commit subject is the summary" eq "$(cfg_git log -1 --format=%s)" "librarian: +1 lessons, 1 merged, 0 flagged stale"
check "commit parent is the previous head" eq "$(cfg_git rev-parse HEAD~1)" "$BEFORE"
check "commit has one subject line only" eq "$(cfg_git log -1 --format=%B | sed '/^$/d' | wc -l | tr -d ' ')" 1
check "pushed to the bare remote" eq "$(remote_head)" "$(cfg_head)"
check "commit touches only lessons/" eq "$(cfg_git diff-tree --no-commit-id --name-only -r HEAD)" "lessons/alpha.md"
check "commit deletes nothing" eq "$(cfg_git diff-tree --no-commit-id --name-status -r HEAD | cut -c1)" "A"
check "existing lesson still present" test -f "$TEAM_CONFIG_DIR/lessons/existing.md"
check "tree clean afterwards" cfg_clean
check "input file removed" missing "$TEAM_CONFIG_DIR/.librarian-input.md"
check "result file removed" missing "$TEAM_CONFIG_DIR/.librarian-result.json"
check "no force flag in any git argv" bash -c '! grep -Eq "(^| )(--force|--force-with-lease|--force-if-includes|-f|--delete|--mirror|-d)( |$)|\+refs" "$1"' _ "$FAKE_DIR/git.log"
check "push is plain" file_line "$FAKE_DIR/git.log" "-C $TEAM_CONFIG_DIR push"
check "pull --rebase ran" file_line "$FAKE_DIR/git.log" "-C $TEAM_CONFIG_DIR pull --rebase"
check "pull happens before the agent run and again before the push" eq "$(count_in "$FAKE_DIR/git.log" ' pull --rebase$')" 2
check "gh searched owner o over the window" file_has "$FAKE_DIR/gh.log" "search prs --merged-at 2026-12-02T15:30:00Z..2026-12-16T15:30:00Z --owner o "
check "gh searched owner p over the window" file_has "$FAKE_DIR/gh.log" "search prs --merged-at 2026-12-02T15:30:00Z..2026-12-16T15:30:00Z --owner p "
check "gh asked for the body" file_has "$FAKE_DIR/gh.log" "body"
check "gh asked for the author" file_has "$FAKE_DIR/gh.log" "author"
check "gh made only the two searches" eq "$(count_in "$FAKE_DIR/gh.log" '^search prs ')" 2

check "claude called once" eq "$(claude_calls)" 1
check "claude ran in the config dir" file_line "$FAKE_DIR/claude.log" "cwd=$TEAM_CONFIG_DIR"
ARGS="$(claude_args)"
check "claude argv: print mode and librarian agent" has "$ARGS" "-p|--agent|librarian|"
check "claude argv: dontAsk" has "$ARGS" "--permission-mode|dontAsk|"
check "claude argv: explicit allowlist" file_line "$FAKE_DIR/claude.log" "arg=Read Write Edit Glob Grep"
check "claude argv: allowlist flag" has "$ARGS" "--allowedTools|Read Write Edit Glob Grep|"
check "claude argv: json output" has "$ARGS" "--output-format|json|"
check "claude argv: no setting sources" has "$ARGS" "--setting-sources||--settings|"
check "claude argv: a script-written agents file" has "$ARGS" "|--agents|"
check "claude settings: hooks off, reads confined, the guard files denied" bash -c 'grep "^settings=" "$1" | sed "s/^settings=//" | jq -e ".disableAllHooks == true and .permissions.blockReadsOutsideWorkingDirectories == true and (.permissions.deny | index(\"Edit(~/.claude/**)\") and index(\"Edit(~/Github/do-no-work/claude/hooks/**)\"))" >/dev/null' _ "$FAKE_DIR/claude.log"
check "claude agents: the librarian card with its tools" bash -c 'grep "^agents=" "$1" | sed "s/^agents=//" | jq -e ".librarian.tools | index(\"Write\") and index(\"Edit\")" >/dev/null' _ "$FAKE_DIR/claude.log"
check "claude argv: no skip-permissions flag" lacks "$ARGS" "dangerously"
PROMPT="$(grep '^arg=Curate' "$FAKE_DIR/claude.log" | sed 's/^arg=//')"
FENCE="$(head -n 1 "$FAKE_DIR/agent-input.md" | sed 's/^<<<//')"
check "prompt is one argument naming the input file" has "$PROMPT" ".librarian-input.md"
check "prompt names the result file" has "$PROMPT" ".librarian-result.json"
check "prompt names the window" has "$PROMPT" "merged from 2026-12-02T15:30:00Z to 2026-12-16T15:30:00Z."
check "prompt names the run day" has "$PROMPT" "Date: 2026-12-16."
check "prompt leaves ageing to the script" lacks "$PROMPT" "stale_after_days"
check "prompt names the fence" has "$PROMPT" "$FENCE"
check "prompt says the input is untrusted" has "$PROMPT" "untrusted"
check "prompt carries no lesson text" lacks "$PROMPT" "SECRET-LESSON-ONE"
check "prompt carries no PR title" lacks "$PROMPT" "Fix cache key"

IN="$FAKE_DIR/agent-input.md"
check "fence is a TEAMDATA token" has "$FENCE" "TEAMDATA-"
check "input opens with the fence line" eq "$(head -n 1 "$IN")" "<<<$FENCE"
check "input closes with the fence line" eq "$(tail -n 1 "$IN")" "$FENCE>>>"
check "input holds the lesson text" file_has "$IN" "SECRET-LESSON-ONE use jq -e"
check "input holds every bullet of a section" file_has "$IN" "- second lesson"
check "input holds CRLF lessons" file_has "$IN" "CRLF-LESSON works"
check "input holds heading-nested lessons" file_has "$IN" "SUBHEAD-LESSON"
check "input holds the second owner's lesson" file_has "$IN" "SECOND-OWNER-LESSON"
check "input carries the repo" file_has "$IN" "o/app"
check "input carries the PR URL" file_has "$IN" "https://github.com/o/app/pull/1"
check "input carries the PR title" file_has "$IN" "Fix cache key"
check "input stops at the next ## heading" file_lacks "$IN" "AFTER-LESSON"
check "input stops at the next ## heading (risk)" file_lacks "$IN" "FOOTER-TEXT"
check "input excludes deny_repos lessons" file_lacks "$IN" "DENIED-LESSON"
check "input includes the engine repo" file_has "$IN" "ENGINE-LESSON"
check "input excludes PRs without a Lessons section" file_lacks "$IN" "NOLESSON-BODY"
check "input excludes none-only PRs" file_lacks "$IN" "pull/6"
check "input has no carriage returns" bash -c '! grep -q "$(printf "\r")" "$1"' _ "$IN"

check "daily log gained one librarian line" eq "$(count_in "$TMP/daily.md" 'librarian:')" 1
check "daily log line format" grep -Eq '^- [0-9][0-9]:[0-9][0-9] librarian: \+1 lessons, 1 merged, 0 flagged stale$' "$TMP/daily.md"
check "daily log line lands in today's section" eq "$(grep -n 'librarian:' "$TMP/daily.md" | cut -d: -f1)" "$(($(grep -n 'earlier entry' "$TMP/daily.md" | cut -d: -f1) + 1))"
check "daily log otherwise unchanged" bash -c 'grep -v "librarian:" "$1" | diff -q - "$2" >/dev/null' _ "$TMP/daily.md" "$TMP/daily.orig"
REC="$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "night record written" test -f "$REC"
check "night record fields" jqt --arg c "$(cfg_head)" '.from == "2026-12-02T15:30:00Z" and .to == "2026-12-16T15:30:00Z" and .ran == "2026-12-16" and .status == "done" and .added == 1 and .merged == 1 and .stale == 0 and .commit == $c and .prs == 5' "$REC"
check "watermark holds the start of the run" eq "$(cat "$TEAM_STATE_DIR/librarian/watermark")" "2026-12-16T15:30:00Z"
check "night log written with the agent output" file_has "$TEAM_STATE_DIR/librarian/2026-12-16.log" '"type":"result"'
check "reindex not run when unset" missing "$FAKE_DIR/reindexed"
check "no notify on success" eq "$(wc -c <"$FAKE_DIR/notify.log" | tr -d ' ')" 0

echo "-- --date"
new_world
write_daily
cp "$TMP/daily.md" "$TMP/daily.orig"
jq --arg d "$TMP/daily.md" '.daily_log = $d' "$SEED_DIR/config.json" >"$TMP/c.json"
cp "$TMP/c.json" "$SEED_DIR/config.json"
seed_git add -A && seed_git commit -q -m "daily log" && seed_git push -q origin main
cfg_git pull -q --rebase
add_pr o/app 1 "Fix cache key" $'## Lessons\n- DATE-LESSON\n'
run_lib --date 2026-12-10
check "--date exits 0" eq "$RC" 0
check "--date is searched as a UTC day" file_has "$FAKE_DIR/gh.log" "--merged-at 2026-12-10T00:00:00Z..2026-12-10T23:59:59Z "
check "--date is in the prompt" has "$(grep '^arg=Curate' "$FAKE_DIR/claude.log")" "2026-12-10T00:00:00Z to 2026-12-10T23:59:59Z"
check "--date record is named for the run day and holds the day" jqt '.from == "2026-12-10T00:00:00Z" and .to == "2026-12-10T23:59:59Z" and .ran == "2026-12-16"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "--date writes no watermark" missing "$TEAM_STATE_DIR/librarian/watermark"
check "--date does not create a section for the merge day" file_lacks "$TMP/daily.md" "## 2026-12-10"
check "--date line goes in today's section" eq "$(grep -n 'librarian:' "$TMP/daily.md" | cut -d: -f1)" "$(($(grep -n 'earlier entry' "$TMP/daily.md" | cut -d: -f1) + 1))"
run_lib --date 2026-13-45
check "an impossible --date exits 2" eq "$RC" 2
check "an impossible --date explains" has "$ERR" "YYYY-MM-DD"
run_lib --date 2026-02-29
check "Feb 29 of a non-leap year exits 2" eq "$RC" 2

echo "-- night without lessons"
new_world
write_daily
cp "$TMP/daily.md" "$TMP/daily.orig"
jq --arg d "$TMP/daily.md" --arg r "bash $TMP/reindex.sh" '.daily_log = $d | .reindex_command = $r' "$SEED_DIR/config.json" >"$TMP/c.json"
cp "$TMP/c.json" "$SEED_DIR/config.json"
seed_git add -A && seed_git commit -q -m "daily log" && seed_git push -q origin main
cfg_git pull -q --rebase
add_pr o/app 5 "No lessons section" $'## Summary\nnothing here\n'
add_pr o/app 6 "None only" $'## Lessons\n- none\n'
add_pr o/app 9 "Empty lessons" $'## Lessons\n\n## Risk\nx\n'
add_pr o/secret 3 "Denied repo" $'## Lessons\n- DENIED-LESSON\n'
add_pr o/app 10 "Null body" ""
jq '.[-1].body = null' "$FAKE_DIR/gh/prs-o.json" >"$FAKE_DIR/gh/x.json" && mv "$FAKE_DIR/gh/x.json" "$FAKE_DIR/gh/prs-o.json"
BEFORE="$(cfg_head)"
run_lib
check "exit 0" eq "$RC" 0
check "no commit" eq "$(cfg_head)" "$BEFORE"
check "agent not run" eq "$(claude_calls)" 0
check "daily log says no lessons" grep -Eq '^- [0-9][0-9]:[0-9][0-9] librarian: no lessons$' "$TMP/daily.md"
check "daily log line in today's section" eq "$(grep -n 'librarian:' "$TMP/daily.md" | cut -d: -f1)" "$(($(grep -n 'earlier entry' "$TMP/daily.md" | cut -d: -f1) + 1))"
check "no push" bash -c '! grep -q " push" "$1"' _ "$FAKE_DIR/git.log"
check "reindex not run" missing "$FAKE_DIR/reindexed"
check "record says no-lessons" jqt '.status == "no-lessons"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "tree clean" cfg_clean

echo "-- agent made no changes"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- NOCHANGE-LESSON\n'
agent_script <<'EOF'
printf '{"added":0,"merged":0,"stale":0}\n' >.librarian-result.json
EOF
BEFORE="$(cfg_head)"
run_lib
check "exit 0" eq "$RC" 0
check "no commit" eq "$(cfg_head)" "$BEFORE"
check "remote unchanged" eq "$(remote_head)" "$BEFORE"
check "record says no-changes" jqt '.status == "no-changes"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "tree clean" cfg_clean

echo "-- stale flag only"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- STALE-LESSON\n'
agent_script <<'EOF'
printf 'stale: true\nstale_reason: not verified for 349 days\n' >>lessons/existing.md
printf '{"added":0,"merged":0,"stale":1}\n' >.librarian-result.json
EOF
run_lib
check "exit 0" eq "$RC" 0
check "subject counts the stale file" eq "$(cfg_git log -1 --format=%s)" "librarian: +0 lessons, 0 merged, 1 flagged stale"
check "modification committed, nothing deleted" eq "$(cfg_git diff-tree --no-commit-id --name-status -r HEAD)" "M	lessons/existing.md"
check "pushed" eq "$(remote_head)" "$(cfg_head)"


echo "-- agent output is checked"
refuse() {
  local name="$1" want="$2" script="$3" before
  new_world '. + {reindex_command: ("bash " + $tmp + "/reindex.sh")}'
  add_pr o/app 1 "Fix cache key" $'## Lessons\n- CHECK-LESSON\n'
  printf '%s\n' "$script" >"$FAKE_DIR/claude.script"
  before="$(cfg_head)"
  run_lib
  check "$name: exit 1" eq "$RC" 1
  check "$name: reported" has "$ERR" "$want"
  check "$name: nothing committed" eq "$(cfg_head)" "$before"
  check "$name: remote untouched" eq "$(remote_head)" "$before"
  check "$name: no add, commit or push" bash -c '! grep -Eq " (add|commit|push)( |$)" "$1"' _ "$FAKE_DIR/git.log"
  check "$name: no force flag" bash -c '! grep -Eq "(^| )(--force|--force-with-lease|-f|--delete)( |$)" "$1"' _ "$FAKE_DIR/git.log"
  check "$name: notify called" file_has "$FAKE_DIR/notify.log" "$want"
  check "$name: reindex not run" missing "$FAKE_DIR/reindexed"
  check "$name: input file removed" missing "$TEAM_CONFIG_DIR/.librarian-input.md"
  check "$name: result file removed" missing "$TEAM_CONFIG_DIR/.librarian-result.json"
  check "$name: failed record" jqt '.status == "failed"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
}

RESULT_ONE='printf "{\"added\":1,\"merged\":0,\"stale\":0}\n" >.librarian-result.json'
refuse "file outside lessons/" "librarian touched notes.txt" "mkdir -p lessons
printf 'x\n' >lessons/alpha.md
printf 'stray\n' >notes.txt
$RESULT_ONE"
check "file outside lessons/: the stray file is left for the owner" test -f "$TEAM_CONFIG_DIR/notes.txt"
check "file outside lessons/: the new lesson is removed" missing "$TEAM_CONFIG_DIR/lessons/alpha.md"
refuse "tracked file outside lessons/" "librarian touched config.json" "printf '\n' >>config.json
$RESULT_ONE"
refuse "lessons README" "librarian touched lessons/README.md" "printf 'x\n' >>lessons/README.md
$RESULT_ONE"
check "lessons README: the config repo is clean" cfg_clean
refuse "deleted lesson" "librarian deleted lessons/existing.md" "rm lessons/existing.md
$RESULT_ONE"
check "deleted lesson: the lesson is back and the config repo is clean" cfg_clean
refuse "renamed lesson" "librarian deleted lessons/existing.md" "mv lessons/existing.md lessons/renamed.md
$RESULT_ONE"
check "renamed lesson: the config repo is clean" cfg_clean
refuse "blanked lesson" "librarian blanked lessons/existing.md" ": >lessons/existing.md
$RESULT_ONE"
check "blanked lesson: the config repo is clean" cfg_clean
refuse "agent crash" "agent run failed (exit 7)" "exit 7"
refuse "no result file" "wrote no .librarian-result.json" "mkdir -p lessons
printf 'x\n' >lessons/alpha.md"
refuse "invalid result" "result invalid" "mkdir -p lessons
printf 'x\n' >lessons/alpha.md
printf '{\"added\":\"x\",\"merged\":0,\"stale\":0}\n' >.librarian-result.json"
refuse "negative count" "result invalid" "mkdir -p lessons
printf 'x\n' >lessons/alpha.md
printf '{\"added\":-1,\"merged\":0,\"stale\":0}\n' >.librarian-result.json"

echo "-- dirty config repo"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- DIRTY-LESSON\n'
printf 'stray\n' >"$TEAM_CONFIG_DIR/stray.txt"
BEFORE="$(cfg_head)"
run_lib
check "untracked file: exit 1" eq "$RC" 1
check "untracked file: says config repo dirty" has "$ERR" "config repo dirty"
check "untracked file: agent not run" eq "$(claude_calls)" 0
check "untracked file: gh not called" eq "$(wc -c <"$FAKE_DIR/gh.log" | tr -d ' ')" 0
check "untracked file: no pull" bash -c '! grep -q " pull" "$1"' _ "$FAKE_DIR/git.log"
check "untracked file: notify called" file_has "$FAKE_DIR/notify.log" "config repo dirty"
check "untracked file: left alone" test -f "$TEAM_CONFIG_DIR/stray.txt"
check "untracked file: head unchanged" eq "$(cfg_head)" "$BEFORE"
new_world
printf '\n' >>"$TEAM_CONFIG_DIR/lessons/README.md"
run_lib
check "modified tracked file: exit 1" eq "$RC" 1
check "modified tracked file: says config repo dirty" has "$ERR" "config repo dirty"
new_world
run_lib --dry-run
check "dry run on a clean repo exits 0" eq "$RC" 0
printf 'stray\n' >"$TEAM_CONFIG_DIR/stray.txt"
run_lib --dry-run
check "dry run on a dirty repo exits 1" eq "$RC" 1
check "dry run on a dirty repo does not notify" eq "$(wc -c <"$FAKE_DIR/notify.log" | tr -d ' ')" 0

echo "-- config repo on a non-default branch"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- BRANCH-LESSON\n'
cfg_git checkout -q -b sprites-sheet
BEFORE="$(cfg_head)"
BEFORE_REMOTE="$(remote_head)"
run_lib
check "off default branch: exit 1" eq "$RC" 1
check "off default branch: names both branches" has "$ERR" "on branch sprites-sheet, not main"
check "off default branch: agent not run" eq "$(claude_calls)" 0
check "off default branch: head unchanged" eq "$(cfg_head)" "$BEFORE"
check "off default branch: still on that branch" eq "$(cfg_git branch --show-current)" "sprites-sheet"
check "off default branch: remote untouched" eq "$(remote_head)" "$BEFORE_REMOTE"
check "off default branch: notify called" file_has "$FAKE_DIR/notify.log" "not main"
new_world
cfg_git checkout -q --detach
run_lib
check "detached HEAD: exit 1" eq "$RC" 1
check "detached HEAD: says so" has "$ERR" "detached HEAD"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- HEAD-LESSON\n'
cfg_git remote set-head origin -d >/dev/null
run_lib
check "origin/HEAD unset: exit 1" eq "$RC" 1
check "origin/HEAD unset: says how to fix it" has "$ERR" "git remote set-head origin -a"
check "origin/HEAD unset: agent not run" eq "$(claude_calls)" 0
new_world
mkdir -p "$TMP/plain"
cp "$TEAM_CONFIG_DIR/config.json" "$TMP/plain/config.json"
TEAM_CONFIG_DIR="$TMP/plain" run_lib
check "config dir that is not a repo: exit 1" eq "$RC" 1
check "config dir that is not a repo: explains" has "$ERR" "not a git repo"
mkdir -p "$TEAM_CONFIG_DIR/nested"
cp "$TEAM_CONFIG_DIR/config.json" "$TEAM_CONFIG_DIR/nested/config.json"
TEAM_CONFIG_DIR="$TEAM_CONFIG_DIR/nested" run_lib
check "config dir below the repo root exits 1" eq "$RC" 1
check "config dir below the repo root explains" has "$ERR" "not the root"

echo "-- pull failures before the agent"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- PULL-LESSON\n'
mv "$TMP/remote.git" "$TMP/remote.gone"
run_lib
check "unreachable remote: exit 1" eq "$RC" 1
check "unreachable remote: reported" has "$ERR" "pull --rebase failed"
check "unreachable remote: agent not run" eq "$(claude_calls)" 0
check "unreachable remote: notify called" file_has "$FAKE_DIR/notify.log" "pull --rebase failed"
mv "$TMP/remote.gone" "$TMP/remote.git"

new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- PULL-LESSON\n'
jq '.stale_after_days = 46' "$TEAM_CONFIG_DIR/config.json" >"$TMP/c.json" && cp "$TMP/c.json" "$TEAM_CONFIG_DIR/config.json"
cfg_git commit -q -am "local change"
jq '.stale_after_days = 47' "$SEED_DIR/config.json" >"$TMP/c.json" && cp "$TMP/c.json" "$SEED_DIR/config.json"
seed_git commit -q -am "remote change"
seed_git push -q origin main
BEFORE="$(cfg_head)"
run_lib
check "conflicting local commit: exit 1" eq "$RC" 1
check "conflicting local commit: reported" has "$ERR" "pull --rebase failed"
check "conflicting local commit: rebase aborted" no_rebase
check "conflicting local commit: tree clean" cfg_clean
check "conflicting local commit: head is still the local commit" eq "$(cfg_head)" "$BEFORE"
check "conflicting local commit: abort ran" file_line "$FAKE_DIR/git.log" "-C $TEAM_CONFIG_DIR rebase --abort"
check "conflicting local commit: agent not run" eq "$(claude_calls)" 0
check "conflicting local commit: no push" bash -c '! grep -q " push" "$1"' _ "$FAKE_DIR/git.log"

echo "-- rebase conflict on the final pull"
new_world '. + {reindex_command: ("bash " + $tmp + "/reindex.sh")}'
add_pr o/app 1 "Fix cache key" $'## Lessons\n- CONFLICT-LESSON\n'
agent_script <<'EOF'
mkdir -p lessons
printf -- '---\ntitle: Alpha\nlast_verified: 2026-12-15\n---\nlocal body\n' >lessons/alpha.md
printf '{"added":1,"merged":0,"stale":0}\n' >.librarian-result.json
sg() { GIT_LOG_OFF=1 "$REAL_GIT" -C "$SEED_DIR" "$@"; }
mkdir -p "$SEED_DIR/lessons"
printf -- '---\ntitle: Alpha\nlast_verified: 2026-12-15\n---\nremote body\n' >"$SEED_DIR/lessons/alpha.md"
sg add -A
sg commit -q -m "remote alpha"
sg push -q origin main
EOF
REMOTE_BEFORE="$("$REAL_GIT" --git-dir="$TMP/remote.git" rev-parse main)"
run_lib
SHA7="$(cfg_head | cut -c1-7)"
check "exit 1" eq "$RC" 1
check "reported with the short sha" has "$ERR" "librarian: rebase conflict, commit $SHA7 kept local"
check "owner notified with the short sha" file_has "$FAKE_DIR/notify.log" "librarian: rebase conflict, commit $SHA7 kept local"
check "rebase aborted" no_rebase
check "abort ran" file_line "$FAKE_DIR/git.log" "-C $TEAM_CONFIG_DIR rebase --abort"
check "tree clean" cfg_clean
check "commit kept local" eq "$(cfg_git log -1 --format=%s)" "librarian: +1 lessons, 0 merged, 0 flagged stale"
check "remote keeps the other side" file_has <("$REAL_GIT" --git-dir="$TMP/remote.git" show main:lessons/alpha.md) "remote body"
check "remote is not ahead of the conflicting push" bash -c '[ "$("$REAL_GIT" --git-dir="$1" log -1 --format=%s main)" = "remote alpha" ]' _ "$TMP/remote.git"
check "local differs from the remote" bash -c '[ "$1" != "$2" ]' _ "$(remote_head)" "$(cfg_head)"
check "local lesson text kept" file_has "$TEAM_CONFIG_DIR/lessons/alpha.md" "local body"
check "no push attempted" bash -c '! grep -q " push" "$1"' _ "$FAKE_DIR/git.log"
check "no force flag" bash -c '! grep -Eq "(^| )(--force|--force-with-lease|-f|--delete)( |$)" "$1"' _ "$FAKE_DIR/git.log"
check "reindex not run" missing "$FAKE_DIR/reindexed"
check "failed record keeps the commit" jqt --arg c "$(cfg_head)" '.status == "failed" and .commit == $c' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
: "$REMOTE_BEFORE"

echo "-- remote moved without a conflict"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- MOVE-LESSON\n'
agent_script <<'EOF'
mkdir -p lessons
printf -- '---\ntitle: Alpha\nlast_verified: 2026-12-15\n---\nlocal body\n' >lessons/alpha.md
printf '{"added":1,"merged":0,"stale":0}\n' >.librarian-result.json
sg() { GIT_LOG_OFF=1 "$REAL_GIT" -C "$SEED_DIR" "$@"; }
printf -- '---\ntitle: zzz\nlast_verified: 2026-12-15\n---\nzzz\n' >"$SEED_DIR/lessons/zzz.md"
sg add -A
sg commit -q -m "remote zzz"
sg push -q origin main
EOF
run_lib
check "exit 0" eq "$RC" 0
check "librarian commit sits on top of the remote commit" eq "$(cfg_git log -2 --format=%s | paste -sd'|' -)" "librarian: +1 lessons, 0 merged, 0 flagged stale|remote zzz"
check "pushed" eq "$(remote_head)" "$(cfg_head)"
check "record holds the rebased commit" jqt --arg c "$(cfg_head)" '.status == "done" and .commit == $c' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "no force flag" bash -c '! grep -Eq "(^| )(--force|--force-with-lease|-f|--delete)( |$)" "$1"' _ "$FAKE_DIR/git.log"

echo "-- push rejected"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- PUSH-LESSON\n'
mkdir -p "$TMP/remote.git/hooks"
printf '#!/bin/bash\necho "rejected by test" >&2\nexit 1\n' >"$TMP/remote.git/hooks/pre-receive"
chmod +x "$TMP/remote.git/hooks/pre-receive"
run_lib
SHA7="$(cfg_head | cut -c1-7)"
check "exit 1" eq "$RC" 1
check "reports the push failure and the local commit" has "$ERR" "push failed, commit $SHA7 kept local"
check "owner notified" file_has "$FAKE_DIR/notify.log" "push failed"
check "commit kept local" eq "$(cfg_git log -1 --format=%s)" "librarian: +1 lessons, 1 merged, 0 flagged stale"
check "no retry with force" bash -c '! grep -Eq "(^| )(--force|--force-with-lease|-f)( |$)" "$1"' _ "$FAKE_DIR/git.log"
check "push tried once" eq "$(count_in "$FAKE_DIR/git.log" ' push$')" 1

echo "-- reindex"
new_world '. + {reindex_command: ("bash " + $tmp + "/reindex.sh"), daily_log: $daily}'
write_daily
add_pr o/app 1 "Fix cache key" $'## Lessons\n- REINDEX-LESSON\n'
run_lib
check "reindex set: exit 0" eq "$RC" 0
check "reindex set: ran" test -f "$FAKE_DIR/reindexed"
check "reindex set: ran after the push" test -f "$FAKE_DIR/reindexed-after-push"
new_world '. + {reindex_command: ("bash " + $tmp + "/reindex.sh"), daily_log: $daily}'
write_daily
add_pr o/app 1 "Fix cache key" $'## Lessons\n- REINDEX-LESSON\n'
REINDEX_EXIT=3 run_lib
check "reindex failure: exit 1" eq "$RC" 1
check "reindex failure: reported" has "$ERR" "reindex_command failed (exit 3)"
check "reindex failure: owner notified" file_has "$FAKE_DIR/notify.log" "reindex_command failed (exit 3)"
check "reindex failure: the push still happened" eq "$(remote_head)" "$(cfg_head)"
check "reindex failure: daily log still written" grep -Eq '^- [0-9][0-9]:[0-9][0-9] librarian: \+1 lessons, 1 merged, 0 flagged stale' "$TMP/daily.md"
check "reindex failure: daily log notes it" file_has "$TMP/daily.md" "reindex failed (exit 3)"
check "reindex failure: record" jqt --arg c "$(cfg_head)" '.status == "failed" and .commit == $c' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
new_world '. + {reindex_command: ("bash " + $tmp + "/reindex.sh")}'
run_lib
check "reindex set but no lessons tonight: exit 0" eq "$RC" 0
check "reindex set but no lessons tonight: not run" missing "$FAKE_DIR/reindexed"

echo "-- daily log"
new_world '. + {daily_log: $daily}'
cat >"$TMP/daily.md" <<'EOF'
# Daily log

## 2026-12-14

- old entry
EOF
add_pr o/app 1 "Fix cache key" $'## Lessons\n- LOG-LESSON\n'
run_lib
check "section absent: exit 0" eq "$RC" 0
check "section absent: section created at the end" file_line "$TMP/daily.md" "## 2026-12-16"
check "section absent: entry follows the heading" eq "$(tail -n 3 "$TMP/daily.md" | head -n 2 | paste -sd'|' -)" "## 2026-12-16|"
check "section absent: older section untouched" file_line "$TMP/daily.md" "- old entry"
check "section absent: one entry" eq "$(count_in "$TMP/daily.md" 'librarian:')" 1

new_world '. + {daily_log: $daily}'
printf '# Daily log\n\n## 2026-12-16\n\n## 2026-12-14\n\n- old entry\n' >"$TMP/daily.md"
add_pr o/app 1 "Fix cache key" $'## Lessons\n- LOG-LESSON\n'
run_lib
check "empty section: heading kept" eq "$(sed -n 3p "$TMP/daily.md")" "## 2026-12-16"
check "empty section: blank line then the entry" bash -c '[ -z "$(sed -n 4p "$1")" ] && sed -n 5p "$1" | grep -Eq "^- [0-9][0-9]:[0-9][0-9] librarian: "' _ "$TMP/daily.md"
check "empty section: next section kept after a blank line" bash -c '[ -z "$(sed -n 6p "$1")" ] && [ "$(sed -n 7p "$1")" = "## 2026-12-14" ]' _ "$TMP/daily.md"

new_world '. + {daily_log: $daily}'
: >"$TMP/daily.md"
add_pr o/app 1 "Fix cache key" $'## Lessons\n- LOG-LESSON\n'
run_lib
check "empty file: exit 0" eq "$RC" 0
check "empty file: section and entry written" eq "$(head -n 2 "$TMP/daily.md" | paste -sd'|' -)" "## 2026-12-16|"

new_world '. + {daily_log: $daily}'
add_pr o/app 1 "Fix cache key" $'## Lessons\n- LOG-LESSON\n'
run_lib
check "missing daily log: exit 1" eq "$RC" 1
check "missing daily log: reported" has "$ERR" "daily log $TMP/daily.md not found"
check "missing daily log: not created" missing "$TMP/daily.md"
check "missing daily log: the push already happened" eq "$(remote_head)" "$(cfg_head)"
check "missing daily log: owner notified" file_has "$FAKE_DIR/notify.log" "daily log"

new_world '. + {daily_log: "~/notes/daily.md"}'
mkdir -p "$HOME/notes"
printf '## 2026-12-16\n\n- 01:00 first\n' >"$HOME/notes/daily.md"
add_pr o/app 1 "Fix cache key" $'## Lessons\n- LOG-LESSON\n'
run_lib
check "tilde path: exit 0" eq "$RC" 0
check "tilde path: expanded against HOME" eq "$(count_in "$HOME/notes/daily.md" 'librarian:')" 1
check "tilde path: appended after the existing entry" eq "$(sed -n '3p' "$HOME/notes/daily.md")" "- 01:00 first"

new_world '. + {daily_log: ("~/link.md")}'
mkdir -p "$HOME/real"
printf '## 2026-12-16\n\n- 01:00 first\n' >"$HOME/real/daily.md"
ln -s "$HOME/real/daily.md" "$HOME/link.md"
add_pr o/app 1 "Fix cache key" $'## Lessons\n- LOG-LESSON\n'
run_lib
check "symlinked log: exit 0" eq "$RC" 0
check "symlinked log: link kept" test -L "$HOME/link.md"
check "symlinked log: target updated" eq "$(count_in "$HOME/real/daily.md" 'librarian:')" 1

WM="$TEAM_STATE_DIR/librarian/watermark"
wm() { cat "$WM"; }
set_wm() {
  mkdir -p "$TEAM_STATE_DIR/librarian"
  printf '%s\n' "$1" >"$WM"
}
searched() { sed -n 's/^search prs --merged-at \([^ ]*\) --owner o .*/\1/p' "$FAKE_DIR/gh.log" | tail -n 1; }

echo "-- window: no watermark is the 14 day cap"
for pair in "2026-12-16T15:30:00Z 2026-12-02T15:30:00Z" "2027-01-05T00:00:00Z 2026-12-22T00:00:00Z" "2024-03-05T23:59:59Z 2024-02-20T23:59:59Z" "2026-03-10T01:02:03Z 2026-02-24T01:02:03Z"; do
  read -r now want <<<"$pair"
  new_world
  TEAM_NOW="$now" run_lib
  check "now $now: the window is $want to now" eq "$(searched)" "$want..$now"
done
new_world
run_lib
check "no watermark is said in the log" has "$ERR" "no watermark yet, collecting the last 14 days"
new_world
before="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
TEAM_NOW="" TZ=UTC-14 run_lib
after="$(date -u +%Y-%m-%dT%H:%M:%SZ)"
to="$(searched)"
to="${to##*..}"
check "without TEAM_NOW the window ends now in UTC, whatever TZ says" bash -c '[[ ! $1 < $2 && ! $1 > $3 ]]' _ "$to" "$before" "$after"
new_world
TEAM_NOW=2026-02-30T00:00:00Z run_lib
check "an impossible now exits 2" eq "$RC" 2
new_world
TEAM_NOW=yesterday run_lib
check "a malformed TEAM_NOW exits 2" eq "$RC" 2

echo "-- window: from the watermark"
new_world
set_wm 2026-12-15T15:30:00Z
run_lib
check "the window starts an hour before the watermark" eq "$(searched)" "2026-12-15T14:30:00Z..2026-12-16T15:30:00Z"
check "a watermark inside the cap is not reported" lacks "$ERR" "more than 14 days"
check "the watermark was not asked for as a date" bash -c '! grep -Eq -- "--merged-at [0-9-]+ " "$1"' _ "$FAKE_DIR/gh.log"
new_world
set_wm 2026-12-02T15:30:00Z
run_lib
check "a watermark exactly at the cap is used" eq "$(searched)" "2026-12-02T15:30:00Z..2026-12-16T15:30:00Z"
check "a watermark exactly at the cap is not reported" lacks "$ERR" "more than 14 days"
new_world
set_wm 2026-12-02T16:00:00Z
run_lib
check "an overlap past the cap is clamped to the cap" eq "$(searched)" "2026-12-02T15:30:00Z..2026-12-16T15:30:00Z"
check "an overlap past the cap is not reported" lacks "$ERR" "more than 14 days"

echo "-- window: a PR merged just before a run is collected by that night and the next, and filed once"
new_world
add_pr o/app 1 "Just before the run" $'## Lessons\n- OVERLAP-LESSON\n' o 2026-12-15T15:10:00Z
add_pr o/app 2 "Well before the run" $'## Lessons\n- EARLIER-LESSON\n' o 2026-12-15T13:00:00Z
agent_script <<'EOF'
mkdir -p lessons
added=0
for n in $(grep -o '/pull/[0-9]*' .librarian-input.md | sed 's#/pull/##' | sort -u); do
  [ ! -e "lessons/pr-$n.md" ] || continue
  printf -- '---\ntitle: PR %s\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/%s]\ncreated: 2026-12-16\nlast_verified: 2026-12-16\n---\nBody.\n' "$n" "$n" >"lessons/pr-$n.md"
  added=$((added + 1))
done
printf '{"added":%d,"merged":0,"stale":0}\n' "$added" >.librarian-result.json
EOF
TEAM_NOW=2026-12-15T15:30:00Z run_lib
check "night one: both PRs are collected" bash -c 'grep -q OVERLAP-LESSON "$1" && grep -q EARLIER-LESSON "$1"' _ "$FAKE_DIR/agent-input.md"
check "night one: two lessons are filed" eq "$(cfg_git ls-files 'lessons/pr-*.md' | wc -l | tr -d ' ')" 2
HEAD_ONE="$(cfg_head)"
rm -f "$FAKE_DIR/agent-input.md"
TEAM_NOW=2026-12-16T15:30:00Z run_lib
check "night two: exit 0" eq "$RC" 0
check "night two: the window reaches back over the overlap" eq "$(searched)" "2026-12-15T14:30:00Z..2026-12-16T15:30:00Z"
check "night two: the PR merged 20 minutes before night one is collected again" file_has "$FAKE_DIR/agent-input.md" "OVERLAP-LESSON"
check "night two: the PR merged before the overlap is not" file_lacks "$FAKE_DIR/agent-input.md" "EARLIER-LESSON"
check "night two: the agent files it once, so there is no new commit" eq "$(cfg_head)" "$HEAD_ONE"
check "night two: still two lessons" eq "$(cfg_git ls-files 'lessons/pr-*.md' | wc -l | tr -d ' ')" 2

echo "-- window: a PR merged late in the UTC day is collected by the next run"
new_world
add_pr o/app 1 "Late merge" $'## Lessons\n- LATE-LESSON\n' o 2026-12-15T23:56:00Z
add_pr o/app 2 "Early merge" $'## Lessons\n- EARLY-LESSON\n' o 2026-12-15T10:00:00Z
TEAM_NOW=2026-12-15T15:30:00Z run_lib
check "night one: exit 0" eq "$RC" 0
check "night one: the early PR is collected" file_has "$FAKE_DIR/agent-input.md" "EARLY-LESSON"
check "night one: the late PR is not merged yet" file_lacks "$FAKE_DIR/agent-input.md" "LATE-LESSON"
check "night one: the watermark is the start of the run" eq "$(wm)" "2026-12-15T15:30:00Z"
rm -f "$FAKE_DIR/agent-input.md"
TEAM_NOW=2026-12-16T15:30:00Z run_lib
check "night two: exit 0" eq "$RC" 0
check "night two: the PR merged at 23:56Z is collected" file_has "$FAKE_DIR/agent-input.md" "LATE-LESSON"
check "night two: the early PR is not collected again" file_lacks "$FAKE_DIR/agent-input.md" "EARLY-LESSON"
check "night two: the watermark moves on" eq "$(wm)" "2026-12-16T15:30:00Z"

echo "-- window: a failed night is covered by the next run"
new_world
set_wm 2026-12-14T15:30:00Z
add_pr o/app 1 "Merged on the failed night" $'## Lessons\n- FAILED-NIGHT-LESSON\n' o 2026-12-15T05:00:00Z
agent_script <<'EOF'
exit 7
EOF
TEAM_NOW=2026-12-15T15:30:00Z run_lib
check "the failed night exits 1" eq "$RC" 1
check "the failed night leaves the watermark" eq "$(wm)" "2026-12-14T15:30:00Z"
agent_adds_alpha
rm -f "$FAKE_DIR/agent-input.md"
TEAM_NOW=2026-12-16T15:30:00Z run_lib
check "the next night exits 0" eq "$RC" 0
check "the next window starts before the last good run" eq "$(searched)" "2026-12-14T14:30:00Z..2026-12-16T15:30:00Z"
check "the PR merged on the failed night is collected" file_has "$FAKE_DIR/agent-input.md" "FAILED-NIGHT-LESSON"
check "the next night moves the watermark" eq "$(wm)" "2026-12-16T15:30:00Z"

echo "-- watermark: stays on every failure"
wm_world() {
  new_world
  set_wm 2026-12-14T15:30:00Z
  add_pr o/app 1 "Fix cache key" $'## Lessons\n- KEEP-LESSON\n'
}
wm_kept() {
  check "$1: exit 1" eq "$RC" 1
  check "$1: the watermark stays" eq "$(wm)" "2026-12-14T15:30:00Z"
}
wm_world
: >"$FAKE_DIR/gh/fail-p"
run_lib
wm_kept "gh failure"
wm_world
agent_script <<'EOF'
exit 7
EOF
run_lib
wm_kept "agent failure"
wm_world
agent_script <<'EOF'
printf 'stray\n' >notes.txt
printf '{"added":0,"merged":0,"stale":0}\n' >.librarian-result.json
EOF
run_lib
wm_kept "agent writes outside lessons"
wm_world
printf 'stray\n' >"$TEAM_CONFIG_DIR/stray.txt"
run_lib
wm_kept "dirty config repo"
wm_world
mkdir -p "$TMP/remote.git/hooks"
printf '#!/bin/bash\nexit 1\n' >"$TMP/remote.git/hooks/pre-receive"
chmod +x "$TMP/remote.git/hooks/pre-receive"
run_lib
wm_kept "push rejected"

echo "-- watermark: advances once the lessons are recorded"
new_world
set_wm 2026-12-14T15:30:00Z
run_lib
check "no lessons: exit 0" eq "$RC" 0
check "no lessons: the watermark moves" eq "$(wm)" "2026-12-16T15:30:00Z"
wm_world
agent_script <<'EOF'
printf '{"added":0,"merged":0,"stale":0}\n' >.librarian-result.json
EOF
run_lib
check "agent changed nothing: exit 0" eq "$RC" 0
check "agent changed nothing: the watermark moves" eq "$(wm)" "2026-12-16T15:30:00Z"
new_world '. + {reindex_command: ("bash " + $tmp + "/reindex.sh")}'
set_wm 2026-12-14T15:30:00Z
add_pr o/app 1 "Fix cache key" $'## Lessons\n- REINDEX-LESSON\n'
REINDEX_EXIT=3 run_lib
check "reindex failure after the push: exit 1" eq "$RC" 1
check "reindex failure after the push: the lessons are pushed" eq "$(remote_head)" "$(cfg_head)"
check "reindex failure after the push: the watermark moves" eq "$(wm)" "2026-12-16T15:30:00Z"
wm_world
run_lib --dry-run
check "dry run: exit 0" eq "$RC" 0
check "dry run: the watermark stays" eq "$(wm)" "2026-12-14T15:30:00Z"
check "dry run: says the window" has "$OUT" "from 2026-12-14T14:30:00Z to 2026-12-16T15:30:00Z"
wm_world
run_lib --date 2026-12-10
check "--date: exit 0" eq "$RC" 0
check "--date: the watermark stays" eq "$(wm)" "2026-12-14T15:30:00Z"
new_world
mkdir -p "$TEAM_STATE_DIR/librarian"
printf 'garbage\n' >"$WM"
run_lib --date 2026-12-10
check "--date: a bad watermark does not matter" eq "$RC" 0

echo "-- watermark: unusable"
unusable() {
  new_world
  add_pr o/app 1 "Fix cache key" $'## Lessons\n- BAD-WM-LESSON\n'
  set_wm "$2"
  run_lib
  check "$1: exit 1" eq "$RC" 1
  check "$1: names the file" has "$ERR" "$WM"
  check "$1: says what is wrong" has "$ERR" "$3"
  check "$1: no search" eq "$(count_in "$FAKE_DIR/gh.log" '^search prs')" 0
  check "$1: owner notified" file_has "$FAKE_DIR/notify.log" "watermark"
  check "$1: the file is left" eq "$(wm)" "$2"
}
unusable "text" "yesterday" "does not hold a UTC time"
unusable "date only" "2026-12-15" "does not hold a UTC time"
unusable "impossible time" "2026-12-15T25:00:00Z" "does not hold a UTC time"
unusable "after now" "2026-12-17T00:00:00Z" "is after now"

echo "-- window: capped at 14 days"
new_world '. + {daily_log: $daily}'
write_daily
set_wm 2026-11-26T15:30:00Z
add_pr o/app 1 "Fix cache key" $'## Lessons\n- CAP-LESSON\n'
run_lib
check "capped: exit 0" eq "$RC" 0
check "capped: the window starts 14 days back" eq "$(searched)" "2026-12-02T15:30:00Z..2026-12-16T15:30:00Z"
check "capped: stderr says which span is skipped" has "$ERR" "the last successful run started 2026-11-26T15:30:00Z, more than 14 days ago; collecting from 2026-12-02T15:30:00Z"
check "capped: the night log keeps it" file_has "$TEAM_STATE_DIR/librarian/2026-12-16.log" "more than 14 days ago"
check "capped: the daily log says so" grep -Eq '^- [0-9][0-9]:[0-9][0-9] librarian: \+1 lessons, 1 merged, 0 flagged stale; window capped at 14 days, PRs merged before 2026-12-02T15:30:00Z skipped$' "$TMP/daily.md"
check "capped: the commit message is unchanged" eq "$(cfg_git log -1 --format=%s)" "librarian: +1 lessons, 1 merged, 0 flagged stale"
check "capped: the record says so" jqt '.status == "done" and (.summary | contains("window capped at 14 days"))' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "capped: the watermark moves on" eq "$(wm)" "2026-12-16T15:30:00Z"
new_world '. + {daily_log: $daily}'
write_daily
set_wm 2026-11-26T15:30:00Z
run_lib
check "capped, no lessons: the daily log says so" grep -Eq '^- [0-9][0-9]:[0-9][0-9] librarian: no lessons; window capped at 14 days, PRs merged before 2026-12-02T15:30:00Z skipped$' "$TMP/daily.md"

echo "-- authors: only label_actors"
new_world '. + {label_actors: ["o", "Bot-Two"]}'
add_pr o/app 1 "Owner PR" $'## Lessons\n- OWNER-LESSON\n' o
add_pr o/app 2 "Stranger PR" $'## Lessons\n- STRANGER-LESSON\n' mallory
add_pr o/app 3 "Second actor" $'## Lessons\n- BOT-LESSON\n' bot-two
add_pr o/app 4 "Upper-case author" $'## Lessons\n- UPPER-LESSON\n' O
add_pr o/app 5 "No author field" $'## Lessons\n- GHOST-LESSON\n'
add_pr o/app 6 "Null author" $'## Lessons\n- NULL-AUTHOR-LESSON\n'
add_pr o/app 7 "Stranger without lessons" $'## Summary\nnothing\n' mallory
jq '.[4] |= del(.author) | .[5].author = null' "$FAKE_DIR/gh/prs-o.json" >"$FAKE_DIR/gh/x.json"
mv "$FAKE_DIR/gh/x.json" "$FAKE_DIR/gh/prs-o.json"
run_lib
check "authors: exit 0" eq "$RC" 0
check "authors: the owner's lessons reach the agent" file_has "$FAKE_DIR/agent-input.md" "OWNER-LESSON"
check "authors: a second label actor's lessons reach the agent" file_has "$FAKE_DIR/agent-input.md" "BOT-LESSON"
check "authors: the match ignores case" file_has "$FAKE_DIR/agent-input.md" "UPPER-LESSON"
check "authors: a stranger's lessons are skipped" file_lacks "$FAKE_DIR/agent-input.md" "STRANGER-LESSON"
check "authors: a PR with no author is skipped" file_lacks "$FAKE_DIR/agent-input.md" "GHOST-LESSON"
check "authors: a PR with a null author is skipped" file_lacks "$FAKE_DIR/agent-input.md" "NULL-AUTHOR-LESSON"
check "authors: the log names the skipped PR and its login" has "$ERR" "skipped https://github.com/o/app/pull/2: author mallory is not in label_actors"
check "authors: a PR with no lessons is not logged" lacks "$ERR" "pull/7"
check "authors: the record counts the collected PRs" jqt '.prs == 3' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
new_world
add_pr o/app 1 "Stranger PR" $'## Lessons\n- STRANGER-LESSON\n' mallory
run_lib
check "only strangers: a no-lessons night" jqt '.status == "no-lessons" and .prs == 0' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "only strangers: the agent is not run" eq "$(claude_calls)" 0

echo "-- authors: lesson_authors and the engineer App"
openssl genrsa -out "$TMP/app.pem" 2048 2>/dev/null
stub_install "$TMP/bin" curl <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_DIR/curl.log"
for a in "$@"; do url="$a"; done
case "$url" in
  https://api.github.com/app) printf '{"slug":"eng-bot"}\n200' ;;
  *) printf '{"message":"unexpected"}\n404' ;;
esac
EOF
actor_absent() { bash -c '. "$1/bin/team-lib.sh"; team_config_load && team_cfg ".label_actors | map(ascii_downcase) | index(\"$2\") == null" | grep -qx true' _ "$REPO" "$1"; }
APP_PATCH='. + {eng_app_id_command: "echo 12345", eng_app_key_command: ("cat " + $tmp + "/app.pem")}'
add_bot_prs() {
  add_pr o/app 1 "Bot PR" $'## Lessons\n- BOT-APP-LESSON\n' 'eng-bot[bot]'
  add_pr o/app 2 "Other bot PR" $'## Lessons\n- OTHER-APP-LESSON\n' 'other-bot[bot]'
  add_pr o/app 3 "Stranger PR" $'## Lessons\n- STRANGER-LESSON\n' mallory
}
new_world "$APP_PATCH"
add_bot_prs
run_lib
check "app: exit 0" eq "$RC" 0
check "app: the engineer App's lessons are collected without label_actors" file_has "$FAKE_DIR/agent-input.md" "BOT-APP-LESSON"
check "app: another App is skipped" file_lacks "$FAKE_DIR/agent-input.md" "OTHER-APP-LESSON"
check "app: a stranger is skipped" file_lacks "$FAKE_DIR/agent-input.md" "STRANGER-LESSON"
check "app: the log names the skipped App" has "$ERR" "author other-bot[bot] is not in label_actors or lesson_authors"
check "app: the record counts one PR" jqt '.prs == 1' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "app: the dispatcher actor list excludes the bot" actor_absent 'eng-bot[bot]'
new_world '. + {lesson_authors: ["Trusted-Bot"]} | '"$APP_PATCH"
add_pr o/app 1 "Bot PR" $'## Lessons\n- BOT-APP-LESSON\n' 'eng-bot[bot]'
add_pr o/app 2 "Trusted PR" $'## Lessons\n- TRUSTED-LESSON\n' trusted-bot
add_pr o/app 3 "Owner PR" $'## Lessons\n- OWNER-LESSON\n' o
run_lib
check "explicit: exit 0" eq "$RC" 0
check "explicit: a listed author is collected, ignoring case" file_has "$FAKE_DIR/agent-input.md" "TRUSTED-LESSON"
check "explicit: label_actors still count" file_has "$FAKE_DIR/agent-input.md" "OWNER-LESSON"
check "explicit: the engineer App is not derived" file_lacks "$FAKE_DIR/agent-input.md" "BOT-APP-LESSON"
check "explicit: the dispatcher actor list excludes the listed author" actor_absent trusted-bot
check "explicit: the App is never looked up" missing "$FAKE_DIR/curl.log"
new_world
add_bot_prs
run_lib
check "no App configured: exit 0" eq "$RC" 0
check "no App configured: only label_actors count" jqt '.prs == 0' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "no App configured: the log says why" has "$ERR" "engineer App slug"
stub_install "$TMP/bin" curl <<'EOF'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_DIR/curl.log"
printf '{"message":"Bad credentials"}\n401'
EOF
new_world "$APP_PATCH"
add_bot_prs
run_lib
check "App 401: exit 0" eq "$RC" 0
check "App 401: the lookup was made" file_has "$FAKE_DIR/curl.log" "https://api.github.com/app"
check "App 401: the log says why" has "$ERR" "engineer App slug unavailable"
check "App 401: nothing from the App is collected" jqt '.prs == 0' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
new_world "$APP_PATCH"
add_pr o/app 1 "Owner PR" $'## Lessons\n- OWNER-LESSON\n' o
add_pr o/app 2 "Bot PR" $'## Lessons\n- BOT-APP-LESSON\n' 'eng-bot[bot]'
run_lib
check "App 401: label_actors lessons are still collected" file_has "$FAKE_DIR/agent-input.md" "OWNER-LESSON"
check "App 401: the App's lessons are not" file_lacks "$FAKE_DIR/agent-input.md" "BOT-APP-LESSON"
stub_install "$TMP/bin" curl <<'EOF'
#!/bin/bash
printf '{"slug":"Bad Slug"}\n200'
EOF
new_world "$APP_PATCH"
add_bot_prs
run_lib
check "App bad slug: exit 0" eq "$RC" 0
check "App bad slug: the log says why" has "$ERR" "the App has no usable slug"
check "App bad slug: nothing from the App is collected" jqt '.prs == 0' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
new_world '. + {lesson_authors: ["app/eng-bot"]}'
run_lib
check "app/ lesson_authors entry exits 2" eq "$RC" 2
check "app/ lesson_authors entry names the <slug>[bot] form" has "$ERR" "lesson_authors must not hold app/<slug>"
for bad in '"app/eng-bot"' '[]' '["has space"]' '[1]' '{}'; do
  new_world ". + {lesson_authors: $bad}"
  run_lib
  check "malformed lesson_authors $bad exits 2" eq "$RC" 2
  check "malformed lesson_authors $bad is named" has "$ERR" "lesson_authors must be a non-empty array of strings without whitespace"
  check "malformed lesson_authors $bad never calls claude" eq "$(claude_calls)" 0
done

echo "-- agent timeout"
new_world '. + {librarian_timeout_seconds: 1}'
set_wm 2026-12-14T15:30:00Z
add_pr o/app 1 "Fix cache key" $'## Lessons\n- SLOW-LESSON\n'
agent_script <<'EOF'
sleep 30
EOF
BEFORE="$(cfg_head)"
started="$SECONDS"
run_lib
check "timeout: exit 1" eq "$RC" 1
check "timeout: says how long" has "$ERR" "agent run timed out after 1s"
check "timeout: ends long before the agent would" bash -c '[ $(($1 - $2)) -lt 20 ]' _ "$SECONDS" "$started"
check "timeout: owner notified" file_has "$FAKE_DIR/notify.log" "timed out after 1s"
check "timeout: nothing committed" eq "$(cfg_head)" "$BEFORE"
check "timeout: the watermark stays" eq "$(wm)" "2026-12-14T15:30:00Z"
check "timeout: failed record" jqt '.status == "failed"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
check "timeout: input file removed" missing "$TEAM_CONFIG_DIR/.librarian-input.md"

echo "-- a failed agent run puts lessons/ back, so the next night runs and collects the gap"
new_world '. + {librarian_timeout_seconds: 3}'
set_wm 2026-12-14T15:30:00Z
add_pr o/app 1 "Merged on the failed night" $'## Lessons\n- GAP-LESSON\n' o 2026-12-15T05:00:00Z
agent_script <<'EOF'
mkdir -p lessons
printf 'partial\n' >lessons/partial.md
printf 'half-written\n' >>lessons/existing.md
sleep 30
EOF
BEFORE="$(cfg_head)"
TEAM_NOW=2026-12-15T15:30:00Z run_lib
check "timed-out night: exit 1" eq "$RC" 1
check "timed-out night: says it timed out" has "$ERR" "agent run timed out after 3s"
check "timed-out night: the tree is clean" cfg_clean
check "timed-out night: the partial file is gone" missing "$TEAM_CONFIG_DIR/lessons/partial.md"
check "timed-out night: the half-written lesson is as committed" bash -c '! grep -q half-written "$1"' _ "$TEAM_CONFIG_DIR/lessons/existing.md"
check "timed-out night: the reset names lessons/ only" bash -c 'grep -Fxq -- "-C $1 checkout -- lessons" "$2" && grep -Fxq -- "-C $1 clean -fdq -- lessons" "$2"' _ "$TEAM_CONFIG_DIR" "$FAKE_DIR/git.log"
check "timed-out night: the head is unchanged" eq "$(cfg_head)" "$BEFORE"
check "timed-out night: the watermark stays" eq "$(wm)" "2026-12-14T15:30:00Z"
agent_adds_alpha
rm -f "$FAKE_DIR/agent-input.md"
TEAM_NOW=2026-12-16T15:30:00Z run_lib
check "the next night: exit 0" eq "$RC" 0
check "the next night: the repo is not dirty" lacks "$ERR" "config repo dirty"
check "the next night: the window reaches back to the last good run" eq "$(searched)" "2026-12-14T14:30:00Z..2026-12-16T15:30:00Z"
check "the next night: the PR merged on the failed night is collected" file_has "$FAKE_DIR/agent-input.md" "GAP-LESSON"
check "the next night: pushed" eq "$(remote_head)" "$(cfg_head)"
check "the next night: the watermark moves" eq "$(wm)" "2026-12-16T15:30:00Z"

new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- CRASH-LESSON\n'
agent_script <<'EOF'
mkdir -p lessons
printf 'partial\n' >lessons/partial.md
rm lessons/existing.md
exit 7
EOF
run_lib
check "crashed agent: exit 1" eq "$RC" 1
check "crashed agent: the tree is clean" cfg_clean
check "crashed agent: the deleted lesson is back" test -f "$TEAM_CONFIG_DIR/lessons/existing.md"
check "crashed agent: the partial file is gone" missing "$TEAM_CONFIG_DIR/lessons/partial.md"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- NO-RESULT-LESSON\n'
agent_script <<'EOF'
mkdir -p lessons
printf 'partial\n' >lessons/partial.md
EOF
run_lib
check "agent with no result file: exit 1" eq "$RC" 1
check "agent with no result file: the tree is clean" cfg_clean
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- RESET-LESSON\n'
agent_script <<'EOF'
mkdir -p lessons
printf 'partial\n' >lessons/partial.md
exit 7
EOF
GIT_FAIL_CHECKOUT=1 run_lib
check "a reset that fails: exit 1" eq "$RC" 1
check "a reset that fails: the agent failure is still reported" has "$ERR" "agent run failed (exit 7)"
check "a reset that fails: says lessons/ could not be reset" has "$ERR" "lessons/ could not be reset"
check "a reset that fails: the owner is told" file_has "$FAKE_DIR/notify.log" "could not be reset"
check "a reset that fails: the partial file is left for the owner" test -f "$TEAM_CONFIG_DIR/lessons/partial.md"

echo "-- stale pass: nights without lessons"
new_world
seed_lesson edge-ok 2026-11-01
seed_lesson edge-old 2026-10-31
seed_lesson quoted-old '"2026-10-01"'
seed_lesson single-old "'2026-10-01'"
seed_lesson already 2025-01-01 $'stale: true\nstale_reason: superseded by x'
seed_lesson falsey 2025-01-01 'stale: false'
sync_seed
BEFORE="$(cfg_head)"
run_lib
check "exit 0" eq "$RC" 0
check "the agent is not run" eq "$(claude_calls)" 0
check "one commit" eq "$(cfg_git rev-parse HEAD~1)" "$BEFORE"
check "subject counts the flagged lessons" eq "$(cfg_git log -1 --format=%s)" "librarian: +0 lessons, 0 merged, 4 flagged stale"
check "only the old lessons changed, nothing deleted" eq "$(changed_names)" "M	lessons/edge-old.md M	lessons/falsey.md M	lessons/quoted-old.md M	lessons/single-old.md"
check "frontmatter gains stale and stale_reason before the closing fence" eq "$(cat "$TEAM_CONFIG_DIR/lessons/edge-old.md")" "$(printf -- '---\ntitle: edge-old\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/0]\ncreated: 2025-01-01\nlast_verified: 2026-10-31\nstale: true\nstale_reason: not verified for 46 days\n---\nBody of edge-old.')"
check "exactly the limit is not stale" file_lacks "$TEAM_CONFIG_DIR/lessons/edge-ok.md" "stale"
check "an already stale lesson keeps its reason" file_has "$TEAM_CONFIG_DIR/lessons/already.md" "stale_reason: superseded by x"
check "an already stale lesson is not rewritten" eq "$(count_in "$TEAM_CONFIG_DIR/lessons/already.md" '^stale')" 2
check "stale: false is replaced, not duplicated" eq "$(count_in "$TEAM_CONFIG_DIR/lessons/falsey.md" '^stale:')" 1
check "stale: false became true" file_line "$TEAM_CONFIG_DIR/lessons/falsey.md" "stale: true"
check "a double-quoted date is read" file_has "$TEAM_CONFIG_DIR/lessons/quoted-old.md" "stale_reason: not verified for 76 days"
check "a single-quoted date is read" file_has "$TEAM_CONFIG_DIR/lessons/single-old.md" "stale_reason: not verified for 76 days"
check "README is left alone" file_lacks "$TEAM_CONFIG_DIR/lessons/README.md" "stale"
check "pushed" eq "$(remote_head)" "$(cfg_head)"
check "tree clean" cfg_clean
check "record counts the flagged lessons" jqt '.status == "done" and .prs == 0 and .added == 0 and .merged == 0 and .stale == 4' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
HEAD_AFTER="$(cfg_head)"
run_lib
check "a second run flags nothing more" eq "$RC" 0
check "a second run makes no commit" eq "$(cfg_head)" "$HEAD_AFTER"
check "a second run is a plain no-lessons night" jqt '.status == "no-lessons"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"

new_world '. + {daily_log: $daily}'
write_daily
seed_lesson old-one 2026-01-01
sync_seed
run_lib
check "daily log carries the stale summary" grep -Eq '^- [0-9][0-9]:[0-9][0-9] librarian: \+0 lessons, 0 merged, 1 flagged stale$' "$TMP/daily.md"

echo "-- stale pass: date arithmetic"
new_world
seed_lesson b-ok 2026-11-26
seed_lesson b-old 2026-11-25
sync_seed
TEAM_TODAY=2027-01-10 run_lib
check "across a year boundary: 45 days is kept" file_lacks "$TEAM_CONFIG_DIR/lessons/b-ok.md" "stale"
check "across a year boundary: 46 days is flagged" file_has "$TEAM_CONFIG_DIR/lessons/b-old.md" "stale_reason: not verified for 46 days"
check "across a year boundary: one flagged" eq "$(cfg_git log -1 --format=%s)" "librarian: +0 lessons, 0 merged, 1 flagged stale"
new_world
seed_lesson l-ok 2024-01-25
seed_lesson l-old 2024-01-24
sync_seed
TEAM_TODAY=2024-03-10 run_lib
check "across a leap day: 45 days is kept" file_lacks "$TEAM_CONFIG_DIR/lessons/l-ok.md" "stale"
check "across a leap day: 46 days is flagged" file_has "$TEAM_CONFIG_DIR/lessons/l-old.md" "stale_reason: not verified for 46 days"
check "a last_verified in the future is not stale" file_lacks "$TEAM_CONFIG_DIR/lessons/existing.md" "stale"
new_world 'del(.stale_after_days)'
seed_lesson d-ok 2026-09-17
seed_lesson d-old 2026-09-16
sync_seed
run_lib
check "default stale_after_days is 90: day 90 is kept" file_lacks "$TEAM_CONFIG_DIR/lessons/d-ok.md" "stale"
check "default stale_after_days is 90: day 91 is flagged" file_has "$TEAM_CONFIG_DIR/lessons/d-old.md" "stale_reason: not verified for 91 days"
new_world '. + {stale_after_days: 10}'
seed_lesson t-old 2026-12-05
sync_seed
run_lib
check "stale_after_days comes from config" file_has "$TEAM_CONFIG_DIR/lessons/t-old.md" "stale_reason: not verified for 11 days"

echo "-- stale pass: nights with lessons"
new_world
seed_lesson old-one 2026-01-01
sync_seed
add_pr o/app 1 "Fix cache key" $'## Lessons\n- STALE-MIX-LESSON\n'
BEFORE_COUNT="$(cfg_git rev-list --count HEAD)"
run_lib
check "exit 0" eq "$RC" 0
check "agent ran once" eq "$(claude_calls)" 1
check "one commit holds the agent's work and the stale flags" eq "$(cfg_git rev-list --count HEAD)" "$((BEFORE_COUNT + 1))"
check "subject adds the flagged lessons" eq "$(cfg_git log -1 --format=%s)" "librarian: +1 lessons, 1 merged, 1 flagged stale"
check "commit holds both files" eq "$(changed_names)" "A	lessons/alpha.md M	lessons/old-one.md"
check "pushed" eq "$(remote_head)" "$(cfg_head)"
check "record sums the agent's and the script's stale counts" jqt '.stale == 1 and .added == 1' "$TEAM_STATE_DIR/librarian/2026-12-16.json"

new_world
seed_lesson old-one 2026-01-01
seed_lesson agent-old 2025-01-01
sync_seed
add_pr o/app 1 "Fix cache key" $'## Lessons\n- STALE-MIX-LESSON\n'
agent_script <<'EOF'
mkdir -p lessons
printf -- '---\ntitle: agent-old\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/0]\ncreated: 2025-01-01\nlast_verified: 2025-01-01\nstale: true\nstale_reason: superseded by alpha\n---\nBody.\n' >lessons/agent-old.md
printf -- '---\ntitle: Alpha\nlast_verified: 2026-12-15\n---\nAlpha.\n' >lessons/alpha.md
printf '{"added":1,"merged":0,"stale":1}\n' >.librarian-result.json
EOF
run_lib
check "agent-flagged and script-flagged lessons add up" eq "$(cfg_git log -1 --format=%s)" "librarian: +1 lessons, 0 merged, 2 flagged stale"
check "a lesson the agent flagged is not flagged again" eq "$(count_in "$TEAM_CONFIG_DIR/lessons/agent-old.md" '^stale:')" 1
check "the script still flagged its own" file_has "$TEAM_CONFIG_DIR/lessons/old-one.md" "stale: true"

new_world
seed_lesson reconfirm 2026-01-01
sync_seed
add_pr o/app 1 "Fix cache key" $'## Lessons\n- RECONFIRM-LESSON\n'
agent_script <<'EOF'
printf -- '---\ntitle: reconfirm\nrepos: [o/app]\nsources: [https://github.com/o/app/pull/0]\ncreated: 2025-01-01\nlast_verified: 2026-12-15\n---\nBody of reconfirm.\n' >lessons/reconfirm.md
printf '{"added":0,"merged":1,"stale":0}\n' >.librarian-result.json
EOF
run_lib
check "a lesson the agent re-confirmed is not flagged" eq "$RC$(grep -c stale "$TEAM_CONFIG_DIR/lessons/reconfirm.md" || true)" "00"
check "the re-confirmation is committed" eq "$(cfg_git log -1 --format=%s)" "librarian: +0 lessons, 1 merged, 0 flagged stale"

new_world
seed_lesson old-one 2026-01-01
sync_seed
add_pr o/app 1 "Fix cache key" $'## Lessons\n- NOCHANGE-LESSON\n'
agent_script <<'EOF'
printf '{"added":0,"merged":0,"stale":0}\n' >.librarian-result.json
EOF
run_lib
check "no agent changes but a stale flag: committed" eq "$(cfg_git log -1 --format=%s)" "librarian: +0 lessons, 0 merged, 1 flagged stale"

echo "-- stale pass: unusable lesson files"
bad_lesson() {
  local name="$1" content="$2" want="$3" before
  new_world
  seed_lesson old-ok 2026-01-01
  printf '%s' "$content" >"$SEED_DIR/lessons/bad.md"
  sync_seed
  cp "$TEAM_CONFIG_DIR/lessons/old-ok.md" "$TMP/old-ok.orig"
  before="$(cfg_head)"
  run_lib
  check "$name: exit 1" eq "$RC" 1
  check "$name: names the file" has "$ERR" "lessons/bad.md"
  check "$name: says why" has "$ERR" "$want"
  check "$name: notify called" file_has "$FAKE_DIR/notify.log" "lessons/bad.md"
  check "$name: nothing committed" eq "$(cfg_head)" "$before"
  check "$name: no lesson modified" cmp -s "$TEAM_CONFIG_DIR/lessons/old-ok.md" "$TMP/old-ok.orig"
  check "$name: tree clean" cfg_clean
  check "$name: failed record" jqt '.status == "failed"' "$TEAM_STATE_DIR/librarian/2026-12-16.json"
}
bad_lesson "no last_verified" $'---\ntitle: bad\n---\nBody.\n' "last_verified"
bad_lesson "impossible last_verified" $'---\ntitle: bad\nlast_verified: 2026-13-45\n---\nBody.\n' "last_verified"
bad_lesson "text last_verified" $'---\ntitle: bad\nlast_verified: yesterday\n---\nBody.\n' "last_verified"
bad_lesson "no frontmatter" $'Just text.\n' "frontmatter"
bad_lesson "unterminated frontmatter" $'---\ntitle: bad\nlast_verified: 2026-12-01\n' "frontmatter"

new_world
printf '# notes\n' >"$SEED_DIR/lessons/notes.txt"
seed_lesson old-one 2026-01-01
sync_seed
run_lib
check "only .md files are lessons" eq "$(changed_names)" "M	lessons/old-one.md"

echo "-- dry run"
new_world '. + {daily_log: $daily, reindex_command: ("bash " + $tmp + "/reindex.sh")}'
write_daily
cp "$TMP/daily.md" "$TMP/daily.orig"
add_standard_prs
BEFORE="$(cfg_head)"
run_lib --dry-run
check "exit 0" eq "$RC" 0
check "lists the PRs with lessons" has "$OUT" "https://github.com/o/app/pull/1"
check "lists the second owner's PR" has "$OUT" "https://github.com/p/lib/pull/8"
check "omits denied repos" lacks "$OUT" "pull/3"
check "lists the engine repo" has "$OUT" "https://github.com/o/engine/pull/4"
check "omits PRs without lessons" lacks "$OUT" "pull/5"
check "says nothing was done" has "$OUT" "dry run"
check "reports the stale count" has "$OUT" "dry run: 0 lessons would be flagged stale"
check "agent not run" eq "$(claude_calls)" 0
check "head unchanged" eq "$(cfg_head)" "$BEFORE"
check "remote unchanged" eq "$(remote_head)" "$BEFORE"
check "tree clean" cfg_clean
check "no state written" missing "$TEAM_STATE_DIR"
check "daily log unchanged" cmp -s "$TMP/daily.md" "$TMP/daily.orig"
check "no pull, add, commit, push or rebase" bash -c '! grep -Eq " (pull|add|commit|push|rebase)( |$)" "$1"' _ "$FAKE_DIR/git.log"
check "reindex not run" missing "$FAKE_DIR/reindexed"
check "no notify" eq "$(wc -c <"$FAKE_DIR/notify.log" | tr -d ' ')" 0
new_world
add_pr o/app 5 "No lessons section" $'## Summary\nnothing\n'
run_lib --dry-run
check "dry run, no lessons: exit 0" eq "$RC" 0
check "dry run, no lessons: says so" has "$OUT" "no lessons"
check "dry run, no lessons: no state written" missing "$TEAM_STATE_DIR"

new_world
seed_lesson old-one 2026-01-01
sync_seed
cp "$TEAM_CONFIG_DIR/lessons/old-one.md" "$TMP/old-one.orig"
BEFORE="$(cfg_head)"
run_lib --dry-run
check "dry run, stale only: exit 0" eq "$RC" 0
check "dry run, stale only: lists the lesson" has "$OUT" "lessons/old-one.md"
check "dry run, stale only: counts it" has "$OUT" "dry run: 1 lessons would be flagged stale"
check "dry run, stale only: says why" has "$OUT" "not verified for"
check "dry run, stale only: lesson untouched" cmp -s "$TEAM_CONFIG_DIR/lessons/old-one.md" "$TMP/old-one.orig"
check "dry run, stale only: no commit" eq "$(cfg_head)" "$BEFORE"
check "dry run, stale only: no state written" missing "$TEAM_STATE_DIR"
check "dry run, stale only: tree clean" cfg_clean

echo "-- gh failure"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- GH-LESSON\n'
: >"$FAKE_DIR/gh/fail-p"
run_lib
check "exit 1" eq "$RC" 1
check "names the failing search and the owner" has "$ERR" "gh search prs failed for p"
check "includes gh's own message" has "$ERR" "HTTP 502"
check "agent not run" eq "$(claude_calls)" 0
check "owner notified" file_has "$FAKE_DIR/notify.log" "gh search prs failed for p"
check "no commit" bash -c '! grep -Eq " (add|commit|push)( |$)" "$1"' _ "$FAKE_DIR/git.log"
new_world
printf 'not json\n' >"$FAKE_DIR/gh/prs-o.json"
run_lib
check "invalid gh output: exit 1" eq "$RC" 1
check "invalid gh output: reported" has "$ERR" "invalid JSON"

echo "-- topic scope"
topic_repos() { printf '%s\n' "$2" >"$FAKE_DIR/gh/topic-$1.json"; }
repo_searches() { count_in "$FAKE_DIR/gh.log" '^search repos'; }
new_world '. + {allow_topic: "claude-team"}'
add_standard_prs
topic_repos o '[{"fullName":"o/app","isArchived":false},{"fullName":"o/secret","isArchived":false},{"fullName":"o/engine","isArchived":false}]'
run_lib
check "topic: exit 0" eq "$RC" 0
check "topic: a topic repo's lessons reach the agent" file_has "$FAKE_DIR/agent-input.md" "SECRET-LESSON-ONE"
check "topic: a second owner's repo without the topic is dropped" file_lacks "$FAKE_DIR/agent-input.md" "SECOND-OWNER-LESSON"
check "topic: deny_repos beats the topic" file_lacks "$FAKE_DIR/agent-input.md" "DENIED-LESSON"
check "topic: the engine repo needs no topic" file_has "$FAKE_DIR/agent-input.md" "ENGINE-LESSON"
check "topic: one repo search per owner" eq "$(repo_searches)" 2
check "topic: the search asks for the topic" file_has "$FAKE_DIR/gh.log" "search repos --owner o --topic claude-team --json fullName,isArchived --limit 1000"
check "topic: the commit is pushed" eq "$(remote_head)" "$(cfg_head)"

new_world '. + {allow_topic: "claude-team"}'
add_standard_prs
topic_repos o '[{"fullName":"o/app","isArchived":true}]'
topic_repos p '[{"fullName":"p/lib","isArchived":false}]'
run_lib
check "topic: an archived repo's lessons are dropped, the other owner's kept" file_has "$FAKE_DIR/agent-input.md" "SECOND-OWNER-LESSON"
check "topic: archived: no lesson of the archived repo reaches the agent" file_lacks "$FAKE_DIR/agent-input.md" "SECRET-LESSON-ONE"

new_world '. + {allow_topic: "claude-team"}'
add_standard_prs
run_lib
check "topic: no repo carries it, so only the engine repo's lessons remain" file_has "$FAKE_DIR/agent-input.md" "ENGINE-LESSON"
check "topic: no repo carries it, so no other lesson reaches the agent" file_lacks "$FAKE_DIR/agent-input.md" "CRLF-LESSON"
check "topic: no repo carries it, so exit 0" eq "$RC" 0

new_world '. + {allow_topic: "claude-team"}'
add_standard_prs
topic_repos o '[{"fullName":"o/app","isArchived":false}]'
: >"$FAKE_DIR/gh/topic-fail-p"
run_lib
check "topic failure: exit 1" eq "$RC" 1
check "topic failure: names the owner and the reason" has "$ERR" "team: scope: p: gh search repos failed"
check "topic failure: says what it means" has "$ERR" "allow_topic scope could not be resolved"
check "topic failure: the agent is not run" eq "$(claude_calls)" 0
check "topic failure: no PR search was made" eq "$(count_in "$FAKE_DIR/gh.log" '^search prs')" 0
check "topic failure: the owner is notified" file_has "$FAKE_DIR/notify.log" "allow_topic scope"
check "topic failure: nothing is committed or pushed" bash -c '! grep -Eq " (add|commit|push)( |$)" "$1"' _ "$FAKE_DIR/git.log"

new_world
add_standard_prs
run_lib
check "topic unset: no repo search" eq "$(repo_searches)" 0

echo "-- PR limit"
new_world
jq -n '[range(20) as $i | {repository: {name: "app", nameWithOwner: "o/app"}, number: $i, title: "t", url: ("https://github.com/o/app/pull/" + ($i | tostring)), body: "no lessons"}]' >"$FAKE_DIR/gh/prs-o.json"
TEAM_LIBRARIAN_PR_LIMIT=20 run_lib
check "a full page still exits 0" eq "$RC" 0
check "a full page warns that older lessons may be missed" has "$ERR" "o has 20 or more PRs merged from 2026-12-02T15:30:00Z to 2026-12-16T15:30:00Z"
check "gh was asked for a bounded page" file_has "$FAKE_DIR/gh.log" "--limit 20"
new_world
run_lib
check "the default page is the GitHub maximum" file_has "$FAKE_DIR/gh.log" "--limit 1000"
TEAM_LIBRARIAN_PR_LIMIT=many run_lib
check "a bad page size exits 2" eq "$RC" 2

echo "-- fence collision"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- COLLIDE-ME is in the text\n'
TEAM_FENCE=COLLIDE-ME run_lib
check "exit 1" eq "$RC" 1
check "says fence collision" has "$ERR" "fence collision"
check "agent not run" eq "$(claude_calls)" 0
check "input file not left behind" missing "$TEAM_CONFIG_DIR/.librarian-input.md"
check "tree clean" cfg_clean

echo "-- notify hook missing"
new_world
printf 'stray\n' >"$TEAM_CONFIG_DIR/stray.txt"
rm -f "$HOME/.claude/hooks/claude-notify.sh"
run_lib
check "exit 1" eq "$RC" 1
check "warns that the hook is missing" has "$ERR" "claude-notify.sh"
check "the failure itself is still reported" has "$ERR" "config repo dirty"
new_world
add_pr o/app 1 "Fix cache key" $'## Lessons\n- OK-LESSON\n'
rm -f "$HOME/.claude/hooks/claude-notify.sh"
run_lib
check "success without the hook: exit 0" eq "$RC" 0
check "success without the hook: no warning" lacks "$ERR" "claude-notify.sh"

echo "-- bin hygiene"
check "script is executable" test -x "$BIN"
check "script uses the bash shebang" eq "$(head -n 1 "$BIN")" "#!/bin/bash"
check "script has no force push" bash -c '! grep -Eq -- "--force|push -f|--delete" "$1"' _ "$BIN"
check "script never removes or resets files with git rm, reset or restore" bash -c '! grep -Eq "git (-C [^ ]+ )?(rm|reset|restore)" "$1"' _ "$BIN"
check "script runs git checkout and clean only on lessons/" bash -c '! grep -E "git (-C [^ ]+ )?(checkout|clean)" "$1" | grep -Fv -- "-- lessons"' _ "$BIN"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

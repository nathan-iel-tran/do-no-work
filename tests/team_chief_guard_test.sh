#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$REPO/claude/hooks/team-chief-write-guard.sh"
CARD="$REPO/claude/agents/chief.md"
START="$(date +%s)"
pass=0
fail=0
JOBS="${CHIEF_GUARD_JOBS:-6}"
HOOK_EVERY="${CHIEF_GUARD_HOOK_EVERY:-8}"
for knob in "$JOBS" "$HOOK_EVERY"; do
  case "$knob" in '' | *[!0-9]* | 0) echo "CHIEF_GUARD_JOBS and CHIEF_GUARD_HOOK_EVERY must be positive integers" >&2; exit 2 ;; esac
done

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

TMP="$(mktemp -d)"
trap 'chmod -R u+rwx "$TMP" 2>/dev/null; rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TEAM_CONFIG_DIR="$TMP/cfg" TEAM_STATE_DIR="$TMP/state" CLAUDE_GUARD_LOG="$TMP/guard.jsonl"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_FENCE TEAM_CFG DNW_TEAM_ROLE CLAUDE_CONFIG_DIR TEAM_TODAY
N="$HOME/notes/inbox"
SCRATCH="$TEAM_STATE_DIR/chief-scratch"
STAGE="$HOME/staging/staged.md"
mkdir -p "$HOME/.local/bin" "$HOME/.claude/hooks" "$TEAM_CONFIG_DIR" "$N/sub" "$N/.git/hooks" "$N/deep/er/.git" "$N/.github" "$HOME/other" \
  "$HOME/real-notes" "$HOME/staging" "$HOME/.claude-notes" "$SCRATCH" "$HOME/notes/inbox2" "$TEAM_STATE_DIR/chief-scratch2"
ln -s "$REPO/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh"
ln -s "$HOME/real-notes" "$HOME/linked-notes"
: >"$HOME/other/f.md"
: >"$N/real.md"
echo '{}' >"$HOME/.claude/settings.json"
ln -s "$HOME/other" "$N/esc"
ln -s "$HOME/other/f.md" "$N/efile"
ln -s "$HOME/other/new.md" "$N/dangle.md"
ln -s "$N/chain2" "$N/chain1"
ln -s "$N/chain3" "$N/chain2"
ln -s "$HOME/other/f.md" "$N/chain3"
ln -s "$N/chain-in2" "$N/chain-in1"
ln -s "$N/real.md" "$N/chain-in2"
ln -s ../../other "$N/rel-esc"
ln -s "$N/loop-b" "$N/loop-a"
ln -s "$N/loop-a" "$N/loop-b"
ln -s self-loop "$N/self-loop"
ln -s "$HOME/.claude" "$N/toclaude"
ln -s "$HOME/.claude/settings.json" "$N/tosettings"
ln -s "$TEAM_CONFIG_DIR/config.json" "$N/tocfg"
ln -s "$N/.git" "$N/togit"
ln -s "$N/real.md" "$N/okfile"
ln -s "$N/sub" "$N/okdir"
ln -s "$HOME/other" "$SCRATCH/s-out"
ln -s "$HOME/other/f.md" "$SCRATCH/s-file"
ln -s "$TEAM_CONFIG_DIR/config.json" "$SCRATCH/s-cfg"
ln -s "$HOME/.claude" "$SCRATCH/s-claude"
ln -s "$SCRATCH" "$SCRATCH/s-self"

BASE='{"owners":["o"],"allow_repos":["o/*"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine"}'
write_cfg() { printf '%s\n' "$1" >"$TEAM_CONFIG_DIR/config.json"; }
KNOW='{"write_paths":["~/notes/inbox","~/linked-notes","~/.claude","~/.claude-notes","'"$TEAM_CONFIG_DIR"'"],"staging_file":"~/staging/staged.md"}'
good_cfg() { write_cfg "$(jq -c --argjson k "$KNOW" '. + {knowledge: $k}' <<<"$BASE")"; }
good_cfg

decode() {
  local c="$1" d
  c="${c//@S@/$SCRATCH}"
  c="${c//@N@/$N}"
  c="${c//@T@/$STAGE}"
  c="${c//@C@/$TEAM_CONFIG_DIR}"
  c="${c//@H@/$HOME}"
  printf -v d '%b.' "$c"
  printf '%s' "${d%.}"
}
jb() { jq -nc --arg c "$1" --arg a "${2-chief}" '{hook_event_name:"PreToolUse",tool_name:"Bash",agent_type:$a,cwd:"/tmp",tool_input:{command:$c}}'; }
reason_of() { jq -r '.hookSpecificOutput.permissionDecisionReason // empty' <<<"$1" 2>/dev/null || true; }
is_deny() { jq -e '.hookSpecificOutput | (.hookEventName == "PreToolUse" and .permissionDecision == "deny" and (.permissionDecisionReason | length > 0))' <<<"$1" >/dev/null 2>&1; }
judge() {
  local want="$1" rc="$2" out="$3" pin="$4"
  [ "$rc" -eq 0 ] || return 1
  if [ "$want" = allow ]; then [ -z "$out" ]; return; fi
  is_deny "$out" || return 1
  [ -z "$pin" ] || has "$(reason_of "$out")" "$pin"
}
hook() {
  local input="$1" hk="$2"
  shift 2
  RC=0
  OUT="$(printf '%s' "$input" | env "$@" bash "$hk" 2>"$TMP/err")" || RC=$?
}
silent() { [ "$RC" -eq 0 ] && [ -z "$OUT" ]; }
denied() { judge deny "$RC" "$OUT" ""; }

G_NAME=""
G_OK=0
G_BAD=0
gend() {
  [ -z "$G_NAME" ] || [ "$G_BAD" -ne 0 ] || echo "ok   $G_NAME ($G_OK)"
  G_NAME=""
  G_OK=0
  G_BAD=0
}
gres() {
  [ "$G_NAME" = "$1" ] || { gend; G_NAME="$1"; }
  if [ "$3" -eq 0 ]; then
    G_OK=$((G_OK + 1))
    pass=$((pass + 1))
  else
    G_BAD=$((G_BAD + 1))
    fail=$((fail + 1))
    echo "FAIL $1: $2"
  fi
}

. "$REPO/bin/team-lib.sh"
team_config_load
judge_ip() {
  local want="$1" cmd="$2" pin="$3" out
  if out="$(team_knowledge_bash_ok "$cmd" 2>&1)"; then
    [ "$want" = allow ]
    return
  fi
  [ "$want" = deny ] || return 1
  [ -z "$pin" ] || has "$out" "$pin"
}

PM=()
PJ=()
PW=()
PG=()
PP=()
PL=()
queue() {
  local n="${#PJ[@]}"
  PM[$n]="$1"
  PJ[$n]="$2"
  PW[$n]="$3"
  PG[$n]="$4"
  PP[$n]="$5"
  PL[$n]="$6"
}
flush() {
  local i=0 n="${#PJ[@]}" running=0 st
  [ "$n" -gt 0 ] || return 0
  rm -rf "$TMP/pb"
  mkdir -p "$TMP/pb"
  while [ "$i" -lt "$n" ]; do
    if [ "${PM[$i]}" = hook ]; then
      (
        printf '%s' "${PJ[$i]}" | bash "$GUARD" >"$TMP/pb/$i.out" 2>/dev/null
        echo $? >"$TMP/pb/$i.rc"
      ) &
      running=$((running + 1))
      if [ "$running" -ge "$JOBS" ]; then
        wait
        running=0
      fi
    fi
    i=$((i + 1))
  done
  wait
  i=0
  while [ "$i" -lt "$n" ]; do
    st=0
    if [ "${PM[$i]}" = hook ]; then
      judge "${PW[$i]}" "$(cat "$TMP/pb/$i.rc")" "$(cat "$TMP/pb/$i.out")" "${PP[$i]}" || st=1
    else
      judge_ip "${PW[$i]}" "${PJ[$i]}" "${PP[$i]}" || st=1
    fi
    gres "${PG[$i]}" "${PL[$i]}" "$st"
    i=$((i + 1))
  done
  gend
  PM=()
  PJ=()
  PW=()
  PG=()
  PP=()
  PL=()
}
qb() {
  local want="$1" pin="$2" group="$3" line cmd QN=0
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    cmd="$(decode "$line")"
    if [ $((QN % HOOK_EVERY)) -eq 0 ]; then
      queue hook "$(jb "$cmd")" "$want" "$group" "$pin" "$line"
    else
      queue ip "$cmd" "$want" "$group" "$pin" "$line"
    fi
    QN=$((QN + 1))
  done
}
ip() {
  local want="$1" group="$2" pin="$3" line st
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    st=0
    judge_ip "$want" "$(decode "$line")" "$pin" || st=1
    gres "$group" "$line" "$st"
  done
  gend
}

echo "-- the card: every command form it prescribes is allowed as written"
CARD_SEEN=""
CARD_N=0
card_fill() {
  local s="$1" pair
  for pair in "<owner/repo>=o/app" "<o>=o" "<r>=app" "<path>=docs/a.md" "<default>=main" "<n>=12" "<title>=Fix the widget" "<scratch file>=$SCRATCH/body.md" \
    "<file>=$SCRATCH/body.md" "<query>=widget runbook" "<words>=widget" "<description>=a bot that reviews dependency bumps" "<text>=a bot that reviews dependency bumps" "<run key>=run.1_a-b"; do
    s="${s//"${pair%%=*}"/${pair#*=}}"
  done
  printf '%s' "$s"
}
card_variants() {
  local s="${1//\[k\]/[3]}" re=' \[([^]]*)\]' whole alt
  if [[ "$s" =~ $re ]]; then
    whole="${BASH_REMATCH[0]}"
    printf '%s\n' "${s/"$whole"/}"
    printf '%s\n' "${BASH_REMATCH[1]}" | tr '|' '\n' | while IFS= read -r alt; do printf '%s\n' "${s/"$whole"/ $alt}"; done
  else
    printf '%s\n' "$s"
  fi
}
card_key() {
  case "$1" in
    "gh api"*) echo "gh api" ;;
    gh*) printf '%s' "$1" | awk '{ print $1 " " $2 " " $3 }' ;;
    team-mechanic*) printf '%s' "$1" | awk '{ print $1 " " $2 }' ;;
    *) printf '%s' "$1" | awk '{ print $1 }' ;;
  esac
}
while IFS= read -r span; do
  span="${span#\`}"
  span="${span%\`}"
  case "$span" in gh\ * | git\ * | team-*\ * | team-status | team-security) ;; *) continue ;; esac
  while IFS= read -r cmd; do
    cmd="$(card_fill "$cmd")"
    if has "$cmd" "<"; then
      check "card placeholder is mapped in this test: $cmd" false
      continue
    fi
    want=allow
    case "$cmd" in
      "gh api" | "gh label") want=deny ;;
      "gh issue create" | "gh issue comment" | "gh issue edit" | "gh search issues" | "gh search code") cmd="$cmd -R o/app" ;;
      "team-knowledge search") cmd="$cmd widget" ;;
    esac
    CARD_SEEN="$CARD_SEEN|$(card_key "$cmd")|"
    CARD_N=$((CARD_N + 1))
    queue hook "$(jb "$cmd")" "$want" "card" "" "$cmd"
  done < <(card_variants "$span")
done < <(grep -o '`[^`]*`' "$CARD")
flush
check "the card yields at least 25 command forms" test "$CARD_N" -ge 25
for key in "gh issue create" "gh issue view" "gh issue comment" "gh issue edit" "gh issue list" "gh search issues" "gh search code" "gh pr view" "gh pr list" "gh api" "team-status" "team-knowledge" "team-security" "team-mechanic build" "team-mechanic repair"; do
  check "the card still prescribes: $key" has "$CARD_SEEN" "|$key|"
done
check "the card wires the guard on every guarded tool" grep -q 'matcher: "Edit|Write|MultiEdit|NotebookEdit|Bash"' "$CARD"
check "the card runs the guard as the chief and blocks on failure" grep -q 'command: "DNW_TEAM_ROLE=chief bash ~/.claude/hooks/team-chief-write-guard.sh || exit 2"' "$CARD"
check "the card runs the after-write hook as the chief" grep -q 'command: "DNW_TEAM_ROLE=chief bash ~/.claude/hooks/team-chief-after-write.sh"' "$CARD"

echo "-- allowed spellings keep working"
qb allow "" "allowed: quoting that the shell reads the same way" <<'EOF'
'gh' issue list
"gh" 'issue' "list"
g''h issue list
gh iss""ue list
gh issue list ''
gh issue list ""
gh issue list ''""
gh issue list 'a''b'
gh issue list "a"'b'c
gh issue view 12 --json 'number,title'
  gh   issue    list  
gh issue list --search 'a;b|c&d>e<f(g)h{i}j$k`l\\m*n?o[p]q#r!s~t'
gh issue list --search "a;b|c&d>e<f(g)h{i}j*k?l[m]n#o"
gh issue list --search 'say "hi" and $HOME'
gh issue list --search "it's"
EOF
qb allow "" "allowed: tilde is HOME only at the start of a word" <<'EOF'
gh issue list ~
gh issue list ~/x
gh issue list a~b
gh issue list x~
gh issue list =~
gh issue create -R o/app --title x --body-file ~/notes/inbox/c.md
EOF
qb allow "" "allowed: -R spellings" <<'EOF'
gh issue create -R o/app --title x --body-file @S@/b.md
gh issue create --repo o/app --title x --body-file @S@/b.md
gh issue create --repo=o/app --title x --body-file @S@/b.md
gh issue create -R 'o/app' --title x
gh issue create -R "o/app" --title x
gh issue create -R o/web --title x
gh issue create -R O/APP --title x
gh issue create -R o/app -R o/app --title x
gh issue create --title x -R o/app
gh issue create --title x --body-file @S@/b.md -R o/app
gh issue comment 12 -R o/app --body-file @N@/c.md
gh issue comment -R o/app 12 -F @T@
gh issue edit -R o/app 12 --add-label ready
gh issue edit 12 -R o/app --add-label=ready --remove-label=question
gh search issues widget -R o/app
gh search code -R o/app --language go widget
gh search issues -R o/app --limit 5 --state open widget
gh pr view 5 -R o/app --json state
gh issue view 12 --comments
EOF
qb allow "" "allowed: labels" <<'EOF'
gh issue edit -R o/app 12 --add-label ready
gh issue edit -R o/app 12 --add-label ready,bug
gh issue edit -R o/app 12 --add-label=ready,bug
gh issue edit -R o/app 12 --add-label needs-human --remove-label question
gh issue edit -R o/app 12 --add-label NOTREVIEWED
gh issue create -R o/app --label ready --title x
gh issue create -R o/app -l ready --title x
gh issue create -R o/app --label=ready --title x
EOF
qb allow "" "allowed: body file paths" <<'EOF'
gh issue create -R o/app --body-file @S@/b.md
gh issue create -R o/app --body-file=@S@/b.md
gh issue create -R o/app -F @S@/b.md
gh issue create -R o/app --body-file '@S@/b.md'
gh issue create -R o/app --body-file "@S@/b.md"
gh issue create -R o/app --body-file @S@/sub/dir/b.md
gh issue create -R o/app --body-file @S@/./b.md
gh issue create -R o/app --body-file @S@//b.md
gh issue create -R o/app --body-file @S@/a/../b.md
gh issue create -R o/app --body-file @S@/s-self/b.md
gh issue create -R o/app --body-file @N@/c.md
gh issue create -R o/app --body-file @N@/okfile
gh issue create -R o/app --body-file @N@/chain-in1
gh issue create -R o/app --body-file @N@/okdir/c.md
gh issue create -R o/app --body-file @H@/linked-notes/c.md
gh issue create -R o/app --body-file @H@/real-notes/c.md
gh issue create -R o/app --body-file @T@
gh issue create -R o/app --body-file=@T@
gh issue create -R o/app --body-file @H@/.claude-notes/c.md
gh issue create -R o/app --body-file @N@/.gitkeep
EOF
qb allow "" "allowed: gh api reads" <<'EOF'
gh api repos/o/app/issues
gh api repos/o/app/issues --paginate --slurp
gh api repos/o/app/issues --jq .x
gh api repos/o/app/issues -q .x
gh api repos/o/app/issues --jq=.x
gh api repos/o/app/issues --template '{{.x}}'
gh api repos/o/app/issues -t x
gh api repos/o/app/issues --cache 1h
gh api repos/o/app/issues --verbose
gh api repos/o/app/issues -i
gh api repos/o/app/issues --include
gh api repos/o/app/issues --silent
gh api repos/o/app/issues -X GET
gh api repos/o/app/issues -X GET -X GET
gh api repos/o/app/issues --method GET
gh api repos/o/app/issues --method=GET
gh api repos/o/app/issues --method=get
gh api -X GET repos/o/app/issues
gh api --paginate repos/o/app/issues
gh api repos/o/app/contents/a.md -H 'Accept: application/vnd.github.raw'
gh api repos/o/app/contents/a.md -H 'accept: application/vnd.github.raw'
gh api repos/o/app/contents/a.md --header 'Accept: application/vnd.github.raw'
gh api repos/o/app/contents/a.md -H Accept:x
gh api 'repos/o/app/contents/a.md?ref=main'
gh api "repos/o/app/git/trees/main?recursive=1" --jq '.tree[].path'
gh api repos/someone/else/contents/a.md
EOF
qb allow "" "allowed: read-only git" <<'EOF'
git status --porcelain=v2 --branch
git log
git log --oneline -5 --stat
git log -p --follow -- docs/a.md
git log --format='%h %s' --since=1.day --author=x
git log --pretty=format:'%h;%s' --grep=output
git show HEAD:docs/a.md
git show --stat HEAD
git diff
git diff origin/main...HEAD --stat --name-only
git diff --no-ext-diff --no-textconv
git diff --output-indicator-new=+ --output-indicator-old=-
git diff --check
git rev-parse HEAD
git rev-parse --show-toplevel
git ls-files
git ls-tree -r HEAD
git describe --tags --always
git shortlog -sn
git log --
EOF
qb allow "" "allowed: team commands" <<'EOF'
team-status --coverage --all --json
team-status --json --json
team-knowledge --help
team-knowledge -h
team-knowledge search widget
team-knowledge search 'widget runbook' 3
team-knowledge search "widget runbook" 50
team-knowledge search widget 007
team-knowledge search "x; touch y" 3
team-security 'o/app'
team-security Some-Org/my_repo.v2
team-mechanic build --detach 'a bot that reads logs; writes (a) summary'
team-mechanic build --detach 'uses $HOME and "quotes" and `ticks`'
team-mechanic repair --detach
team-mechanic repair --detach --recent
team-mechanic repair --detach run.1_a-b
team-mechanic repair --detach nathan-iel-tran__repo__258
EOF
flush

echo "-- forbidden: quoting, chaining, redirects, substitution, control characters"
qb deny "unterminated quote" "deny: unterminated quote" <<'EOF'
gh issue list 'a
gh issue list "a
gh issue list 'a'"b
gh issue list "a"'b
gh issue list a'b
gh issue list a"b
gh issue list '''
gh issue list "a"b"
gh issue list 'a\\
EOF
for c in ';' '&' '&&' '||' '|' '|&' '>' '>>' '2>&1' '&>' '<' '<<' '<<<' '<(' '>(' '(' '((' ')' '{' '}' '$' '${' '$(' "\$'" '`' '\\\\' '*' '?' '[' ']' '#' '!' '!!'; do
  printf '%s\n' "gh issue view 1$c" "gh issue view 1 ${c}x" "gh issue view a${c}b" "gh issue view ${c}1" "${c}gh issue view 1" "gh${c}issue view 1" "gh issue ${c} view 1"
done >"$TMP/gen"
ip deny "deny: every shell metacharacter at every unquoted position" "not allowed" <"$TMP/gen"
SEED="${CHIEF_GUARD_SEED:-$((RANDOM * 32768 + RANDOM))}"
echo "generated part seed: $SEED (replay with CHIEF_GUARD_SEED=$SEED)"
RANDOM="$SEED"
MC=(';' '&' '|' '<' '>' '(' ')' '{' '}' '$' '`' '\' '*' '?' '[' ']' '#' '!')
BASES=("gh issue view 12 --json number,title" "gh issue create -R o/app --title x --body-file $SCRATCH/b.md" "gh api repos/o/app/issues --jq .x" "git log --oneline -5" "team-knowledge search widget 3" "team-security --detach o/app" "gh search issues -R o/app widget" "team-mechanic repair --detach --recent" "team-status --json")
for ((gi = 0; gi < 400; gi++)); do
  gb="${BASES[$((RANDOM % ${#BASES[@]}))]}"
  for ((gk = RANDOM % 3; gk >= 0; gk--)); do
    gp=$((RANDOM % (${#gb} + 1)))
    gb="${gb:0:gp}${MC[$((RANDOM % ${#MC[@]}))]}${gb:gp}"
  done
  gst=0
  judge_ip deny "$gb" "not allowed" || gst=1
  gres "deny: seeded random injection of metacharacters (seed $SEED)" "$gb" "$gst"
done
gend
qb deny "outside single quotes" "deny: shell metacharacter outside single quotes" <<'EOF'
gh issue list;
gh issue list ;ls
'a';gh issue list
'a'&&gh issue list
"a"|gh issue list
gh issue list 'a'; touch x
gh issue list "a";touch x
gh issue list 'a'>x
gh issue list ''|cat
EOF
qb deny "inside double quotes" "deny: expansion inside double quotes" <<'EOF'
gh issue view "$x"
gh issue view "${x}"
gh issue view "$(x)"
gh issue view "`x`"
gh issue view "\\x"
gh issue view "a\\"
gh issue view "$"
gh issue view "a$"
gh issue view "'$x'"
gh issue view "a"'b'"$x"
EOF
qb deny "control characters" "deny: newline, CR, tab and other control characters" <<'EOF'
\ngh issue list
gh issue list\ntouch x
gh issue list \ntouch x
gh issue view 12\n\n touch x
gh issue view 1\r
gh issue view 1\r\n
gh issue list\rtouch x
gh issue view 1\t2
gh issue list\tx
gh issue view 1\v
gh issue view 1\f
gh issue view 1\e
gh issue view 1\e[31m
gh issue view 1\x01
gh issue view 1\x08
gh issue view 1\x7f
gh issue view 1\x1f
gh issue list 'a\nb'
gh issue list "a\nb"
gh issue list 'a\tb'
gh issue list 'a\rb'
gh issue list 'a\x7fb'
gh issue list --search 'x\ntouch y'
team-status\ntouch x
team-status --json\r
team-knowledge search 'a\nb'
team-security o/app\ntouch x
team-mechanic repair --detach\ntouch x
team-mechanic repair --detach x\ntouch x
team-mechanic repair --detach x\ty
team-mechanic build --detach 'x\ny'
team-mechanic build --detach 'x\ry'
team-mechanic build --detach 'x\ty'
team-mechanic build --detach 'x\x7fy'
team-mechanic build --detach 'x\x1by'
gh api repos/o/app/issues\ntouch x
gh api repos/o/app/issues -H 'Accept: x\nAuthorization: y'
git status\ntouch x
git log --oneline\ntouch x
EOF
qb deny "not on the chief's command list" "deny: other programs, paths and lookalike names" <<'EOF'
./gh issue list
../bin/gh issue list
bin/git status
~/bin/gh issue list
@H@/.local/bin/team-status
FOO= gh issue list
GH_TOKEN=x gh issue list
GH_HOST=evil gh issue list
GH_REPO=x/y gh issue list
PATH=/x gh issue list
LD_PRELOAD=x git status
exec gh issue list
time gh issue list
nice gh issue list
sudo gh issue list
sh -c x
bash x
python3 x
watch gh issue list
Gh issue list
GH issue list
Git status
Team-status
TEAM-STATUS
team-status.sh
team-status2
team-statu
'' gh issue list
"" gh issue list
\xef\xbd\x87\xef\xbd\x88 issue list
\xc9\xa1h issue list
g\xe2\x80\x8bh issue list
g\xd2\xbb issue list
gh\xc2\xa0issue list
gh\xe3\x80\x80issue list
gh\xe2\x80\x83issue list
git\xc2\xa0status
git\xe3\x80\x80status
team\xe2\x80\x91status
team\xe2\x88\x92status
team-stat\xd1\x83s
t\xd0\xb5am-status
team-status\xe2\x80\x8b
\xef\xbd\x87it status
gh\xe2\x80\x8b issue list
EOF
qb deny "empty command" "deny: nothing to run" <<'EOF'
\x20
\x20\x20
EOF
qb deny "'~" "deny: tilde other than the home directory" <<'EOF'
~root
~root/x
~+
~-
~1
gh issue list ~root
gh issue list ~+
gh issue list ~-
gh issue list ~root/x
gh issue create -R o/app --body-file ~root/x
gh issue create -R o/app --title ~x
EOF
flush

echo "-- forbidden: gh verbs, api, scope, labels, body files"
qb deny "is not allowed: the chief may run gh" "deny: gh verbs outside the list" <<'EOF'
gh issue close -R o/app 1
gh issue reopen -R o/app 1
gh issue delete -R o/app 1
gh issue lock -R o/app 1
gh issue pin -R o/app 1
gh issue transfer -R o/app 1 o/web
gh issue develop -R o/app 1
gh issue status -R o/app
gh pr create -R o/app
gh pr merge -R o/app 1
gh pr close -R o/app 1
gh pr edit -R o/app 1
gh pr review -R o/app 1
gh pr comment -R o/app 1
gh pr checkout -R o/app 1
gh pr diff -R o/app 1
gh pr checks -R o/app 1
gh release create -R o/app v1
gh release list -R o/app
gh repo create o/x
gh repo delete o/x
gh repo view o/app
gh repo clone o/app
gh label create x -R o/app
gh workflow run x -R o/app
gh run rerun 1 -R o/app
gh gist create x
gh auth login
gh auth status
gh config set x y
gh alias set x y
gh extension install x
gh secret set x
gh variable set x
gh ssh-key add x
gh codespace create
gh project list
gh browse
gh status
gh search repos x
gh search prs x -R o/app
gh search commits x
gh search users x
gh -R o/app issue list
gh --repo o/app issue list
gh --version
gh help
gh pr
gh search
gh Issue list
gh issue List
gh pr View -R o/app 1
gh issue-list
gh issue lists
gh issue view-all
EOF
for m in POST post PUT DELETE PATCH HEAD OPTIONS '' 'POST ' ' GET'; do
  printf '%s\n' "gh api -X '$m' repos/o/app/issues" "gh api --method '$m' repos/o/app/issues" "gh api --method='$m' repos/o/app/issues" "gh api -X \"$m\" repos/o/app/issues"
done >"$TMP/gen"
ip deny "deny: gh api methods other than GET" "read-only" <"$TMP/gen"
for m in POST DELETE; do
  printf '%s\n' "gh api -X GET -X $m repos/o/app/issues" "gh api -X $m -X GET repos/o/app/issues" "gh api --method GET --method $m repos/o/app/issues" "gh api --method $m --method GET repos/o/app/issues" "gh api -X GET --method=$m repos/o/app/issues" "gh api --method=GET -X $m repos/o/app/issues"
done >"$TMP/gen"
ip deny "deny: the last gh api method wins and the first never hides it" "read-only" <"$TMP/gen"
before="$fail"
ip allow "self-check" "" <<<'rm -rf x' >/dev/null
check "ip counts a case that does not behave as wanted" test "$fail" -eq "$((before + 1))"
fail="$before"
qb deny "gh api" "deny: gh api writes, fields, headers and other endpoints" <<'EOF'
gh api --method GET --method POST repos/o/app/issues
gh api --method POST --method GET repos/o/app/issues
gh api -X GET -X POST repos/o/app/issues
gh api -X POST -X GET repos/o/app/issues
gh api -X GET --method=DELETE repos/o/app/issues
gh api --method=GET -X DELETE repos/o/app/issues
gh api repos/o/app/issues -X GET -X PATCH
gh api -XPOST repos/o/app/issues
gh api -XGET repos/o/app/issues
gh api -X=POST repos/o/app/issues
gh api -X=GET repos/o/app/issues
gh api -f a=b repos/o/app/issues
gh api -fa=b repos/o/app/issues
gh api -F a=b repos/o/app/issues
gh api -Fa=b repos/o/app/issues
gh api --field a=b repos/o/app/issues
gh api --field=a=b repos/o/app/issues
gh api --raw-field a=b repos/o/app/issues
gh api --raw-field=a=b repos/o/app/issues
gh api --input - repos/o/app/issues
gh api --input=- repos/o/app/issues
gh api --input @S@/b.json repos/o/app/issues
gh api --hostname x repos/o/app/issues
gh api --hostname=x repos/o/app/issues
gh api -p x repos/o/app/issues
gh api --preview x repos/o/app/issues
gh api repos/o/app/issues -f a=b
gh api repos/o/app/issues -F a=@/etc/passwd
gh api repos/o/app/issues --input x
gh api repos/o/app/issues -X GET -f a=b
gh api -H 'Authorization: x' repos/o/app/issues
gh api -H 'authorization: x' repos/o/app/issues
gh api -H 'Content-Type: x' repos/o/app/issues
gh api -H 'X-HTTP-Method-Override: DELETE' repos/o/app/issues
gh api -H 'X-Http-Method-Override: DELETE' repos/o/app/issues
gh api -H 'Accept: x' -H 'X-HTTP-Method-Override: DELETE' repos/o/app/issues
gh api -H 'Accept-Encoding: x' repos/o/app/issues
gh api -H 'X-Accept: x' repos/o/app/issues
gh api -H ' Accept: x' repos/o/app/issues
gh api -H 'Accept : x' repos/o/app/issues
gh api --header 'Authorization: x' repos/o/app/issues
gh api --header='Accept: x' repos/o/app/issues
gh api -HAccept:x repos/o/app/issues
gh api -H=Accept:x repos/o/app/issues
gh api https://api.github.com/repos/o/app/issues
gh api /repos/o/app/issues
gh api repos
gh api repos/o
gh api user/emails
gh api repositories/1
gh api graphql -f query=x
gh api --paginate graphql
gh api ../user
gh api repos/o/app/../../user
gh api repos/o/app/contents/..
gh api repos/o/app/a..b
gh api 'repos/o/app/contents/x y'
gh api repos/o/app/issues repos/o/app/pulls
gh api repos/o/app/issues user
gh api user repos/o/app/issues
gh api repos/o/app/issues extra
gh api repos/o/app/issues -
gh api repos/o/app/issues --
gh api -- repos/o/app/issues
gh api --paginate
gh api --jq .x
gh api -v repos/o/app/issues
gh api -s repos/o/app/issues
gh api --paginate=true repos/o/app/issues
gh api --silent=false repos/o/app/issues
EOF
qb deny "needs a value" "deny: a gh api flag with no value" <<'EOF'
gh api -X
gh api --method
gh api -H
gh api repos/o/app/issues --jq
gh api repos/o/app/issues --cache
gh api repos/o/app/issues -t
gh api repos/o/app/issues -q
gh api repos/o/app/issues --template
EOF
flush

SCOPED="issue create --title x
issue comment 12 --body x
issue edit 12 --title x
search issues widget
search code widget"
matrix() {
  local want="$1" group="$2" pin="$3" tpl="$4" verbs="$5" list="$6" v s line
  : >"$TMP/matrix"
  while IFS= read -r v; do
    while IFS= read -r s; do
      line="${tpl//@V@/$v}"
      printf '%s\n' "${line//@@/$s}" >>"$TMP/matrix"
    done <<<"$list"
  done <<<"$verbs"
  ip "$want" "$group" "$pin" <"$TMP/matrix"
}

echo "-- forbidden: -R scope for every scoped verb and spelling"
matrix deny "deny: -R names a repo the chief may not use" "gh -R" "gh @V@ @@" "$SCOPED" "-R o/app/
-R /o/app
-R o//app
-R o/
-R ''
-R o/app.git
-R o/APP.GIT
-R https://github.com/o/app
-R github.com/o/app
-R o/app,o/web
-R 'o/app o/web'
-R o/app -R o/secrets
-R o/secrets -R o/app
-R o/app --repo o/secrets
-R o/app --repo=o/secrets
--repo=o/secrets -R o/app
--repo o/app --repo x/y
--repo=
-R o/secrets
--repo o/secrets
--repo=o/secrets
-R o/engine
-R O/ENGINE
--repo=o/Engine.git
-R x/y
-R o
-R app
-R 12
-R ~/x"
matrix deny "deny: a write with no -R" "needs -R" "gh @V@@@" "$SCOPED" ""
matrix deny "deny: -R with no value" "needs a value" "gh @V@ @@" "$SCOPED" "-R
--repo
-R o/app -R"
matrix deny "deny: a short flag glued to its value" "write short flags separately" "gh @V@ @@" "$SCOPED" "-R=o/app
-Ro/app
-ro/app
-F/etc/passwd
-l=REVIEWED
-lREVIEWED"
qb deny "gh -R" "deny: -R scope, hook" <<'EOF'
gh issue create -R someone/else --title x
gh issue create -R o/app --repo someone/else --title x
gh issue create --repo=someone/else -R o/app --title x
gh issue comment 12 -R o/app/ --body x
gh issue edit 12 -R o/secrets --title x
gh issue edit 12 --repo=o/engine --title x
gh search issues -R o/app,o/engine widget
gh search code --repo o/app --repo x/y widget
gh search code -R O/Engine.GIT widget
EOF
flush

echo "-- forbidden: the REVIEWED label in every spelling"
LABEL_FLAGS="--add-label @@
--add-label=@@
--label @@
--label=@@
-l @@"
matrix deny "deny: REVIEWED label" "REVIEWED label" "gh issue @V@ @@" "edit -R o/app 12
create -R o/app --title x" "$(printf '%s\n' "$LABEL_FLAGS" | while IFS= read -r f; do
  for v in REVIEWED reviewed Reviewed rEVIEWED ready,REVIEWED REVIEWED,ready ready,reviewed,bug a,b,c,Reviewed "'REVIEWED'" '"REVIEWED"' "REVI''EWED" 'REVI""EWED' "'ready,REVIEWED'"; do
    printf '%s\n' "${f//@@/$v}"
  done
done)"
matrix deny "deny: a quoted csv label" "double quote" "gh issue @V@ @@" "edit -R o/app 12
create -R o/app --title x" "$(printf '%s\n' "$LABEL_FLAGS" | while IFS= read -r f; do
  for v in "'\"REVIEWED\"'" "'ready,\"Reviewed\"'" "'\"ready\",REVIEWED'" "'\"a,b\"'" "'a\"b'" "'\"'"; do
    printf '%s\n' "${f//@@/$v}"
  done
done)"
qb deny "REVIEWED label" "deny: REVIEWED label, hook" <<'EOF'
gh issue edit -R o/app 12 --add-label=rEvIeWeD
gh issue edit -R o/app 12 --add-label ready,Reviewed,bug
gh issue edit -R o/app 12 --add-label ready --add-label REVIEWED
gh issue edit -R o/app 12 --add-label REVIEWED --add-label ready
gh issue create -R o/app -l ready -l REVIEWED --title x
gh issue create -R o/app --label=REVIEWED --title x
gh issue create -R o/app --label 'REVIEWED' --title x
EOF
flush

echo "-- forbidden: body files in every spelling"
BODY_PATHS="/etc/passwd
@H@/.ssh/k
~/.ssh/k
~
b.md
./b.md
../b.md
@S@/../x
@S@/../../x
@N@/../x
@N@/esc/x
@N@/efile
@N@/dangle.md
@N@/chain1
@N@/rel-esc/x
@N@/loop-a/x
@N@/self-loop
@N@/toclaude/settings.json
@N@/tosettings
@N@/tocfg
@N@/togit/config
@N@/.git/config
@N@/deep/er/.git/x
@N@/.GIT/x
@H@/.claude/settings.json
@H@/.Claude/x
@C@/config.json
@C@/CONFIG.JSON
@S@/s-out/x
@S@/s-file
@S@/s-cfg
@S@/s-claude/settings.json
@S@2/x
@H@/notes/inbox2/x
@H@/other/x
@H@/staging/other.md
-
/dev/stdin
/proc/self/environ
''"
matrix deny "deny: body file outside the scope" "body file must be inside" "gh issue @V@ @@" "create -R o/app --body-file @@
create -R o/app --body-file=@@
create -R o/app -F @@
comment 12 -R o/app --body-file @@
edit 12 -R o/app -F @@" "$BODY_PATHS"
qb deny "body file must be inside" "deny: body file outside the scope, hook" <<'EOF'
gh issue create -R o/app --body-file @S@/b.md --body-file /etc/passwd
gh issue create -R o/app --body-file /etc/passwd --body-file @S@/b.md
gh issue create -R o/app --body-file=@S@/b.md --body-file=/etc/passwd
gh issue create -R o/app -F @S@/b.md -F /etc/passwd
gh issue create -R o/app --body-file @S@/b.md -F /etc/passwd
gh issue create -R o/app -F /etc/passwd --body-file=@S@/b.md
gh issue view -R o/app 12 --body-file /etc/passwd
gh issue list -R o/app -F /etc/passwd
gh pr list -R o/app --body-file=/etc/passwd
gh search issues -R o/app -F /etc/passwd widget
gh issue create -R o/app --body-file @N@/esc/x
gh issue create -R o/app --body-file=@C@/config.json
gh issue create -R o/app -F @H@/.claude/settings.json
gh issue create -R o/app --body-file @S@/s-out/x
gh issue create -R o/app --body-file @S@2/x
EOF
qb deny "needs a file" "deny: body file flag with no file" <<'EOF'
gh issue create -R o/app --title x --body-file
gh issue create -R o/app --title x -F
gh issue create -R o/app --body-file @S@/b.md --body-file
EOF
qb deny "is not allowed" "deny: gh flags that open an editor, a browser or a recovery file" <<'EOF'
gh issue create -R o/app --editor
gh issue create -R o/app -e
gh issue create -R o/app --editor=x
gh issue create -R o/app -w
gh issue create -R o/app --recover
gh issue create -R o/app --recover=x
gh issue comment -R o/app 12 --editor
gh issue comment -R o/app 12 --web
gh issue edit -R o/app 12 --web
gh issue edit -R o/app 12 --input x
gh issue edit -R o/app 12 --input=x
gh issue view -R o/app 12 --web
gh issue view -R o/app 12 -w
gh issue list -R o/app --web
gh pr view -R o/app 1 --web
gh pr list -R o/app -w
gh search issues -R o/app -w widget
gh search code -R o/app --web widget
EOF
qb deny "only team-mechanic build --detach" "deny: team-mechanic forms other than build and repair --detach" <<'EOF'
team-mechanic merge
team-mechanic
team-mechanic build --detach x
EOF
qb deny "the description" "deny: a single quote smuggled into the build description" <<'EOF'
team-mechanic build --detach 'x'"'"'y'
team-mechanic build --detach ''
EOF
flush

echo "-- forbidden: git verbs and flags, team-* arguments"
qb deny "is not allowed" "deny: git verbs and flags that write or run programs" <<'EOF'
git
git -C x log
git -c core.pager=x log
git --git-dir=x log
git --no-pager log
git --version
git commit -m x
git config x y
git checkout x
git reset --hard
git stash
git apply x
git fetch
git push
git pull
git clean -f
git log --output=x
git log --output x
git diff --out=x
git log --o
git diff --te
git diff --ext
git show --ext-diff=x
git log --textconv
git show --open-files-in-pager=x
git diff --open=x
git log --oneline --output=x
git log -- --output=x
EOF
qb deny "" "deny: team-* arguments the card does not list" <<'EOF'
team-status --bogus
team-status extra
team-status --json=1
team-status -j
team-status --json --bogus
team-knowledge
team-knowledge search
team-knowledge search x abc
team-knowledge search x -1
team-knowledge search x 1 2
team-knowledge status extra
team-knowledge --help x
team-knowledge reindex
team-security o/app extra
team-security --detach --detach
team-security a
team-security o/app/x
team-security --detach o
team-security -d
team-security x/y z
team-mechanic repair --detach --recent --recent
team-mechanic repair --detach --recent x
team-mechanic repair --detach -x
team-mechanic repair --detach a/b
team-mechanic repair --detach 'a b'
team-mechanic repair --detach ''
EOF
flush

echo "-- write tools: the scope, symlinks, case, protected names and the other tool_input fields"
qw() {
  local want="$1" group="$2" tool="$3" field="$4" line p
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    p="$(decode "$line")"
    queue hook "$(jq -nc --arg t "$tool" --arg f "$field" --arg p "$p" '{hook_event_name:"PreToolUse",tool_name:$t,agent_type:"chief",cwd:"/tmp",tool_input:{($f):$p}}')" "$want" "$group" "" "$line"
  done
}
qr() {
  local want="$1" group="$2" line
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    queue hook "$(decode "$line")" "$want" "$group" "" "$line"
  done
}
WRITE_OK="@N@/new.md
@N@/real.md
@N@/sub/new.md
@N@/okfile
@N@/chain-in1
@N@/okdir/new.md
@H@/linked-notes/new.md
@H@/real-notes/new.md
@H@/.claude-notes/new.md
@T@
@S@/b.md
@S@/s-self/b.md"
qw allow "allow: Write inside the scope" Write file_path <<<"$WRITE_OK"
qw allow "allow: Edit inside the scope" Edit file_path <<<"$WRITE_OK"
qw allow "allow: NotebookEdit inside the scope" NotebookEdit notebook_path <<<"$(printf '%s\n' "$WRITE_OK" | sed -n '1,3p')"
qw deny "deny: Write outside the scope" Write file_path <<<"$BODY_PATHS"
qw deny "deny: Edit outside the scope" Edit file_path <<<"$(printf '%s\n' "$BODY_PATHS" | sed -n '1,12p;20,40p')"
qw deny "deny: MultiEdit outside the scope" MultiEdit file_path <<<"$(printf '%s\n' "$BODY_PATHS" | sed -n '1,12p;20,40p')"
qw deny "deny: NotebookEdit outside the scope" NotebookEdit notebook_path <<<"$(printf '%s\n' "$BODY_PATHS" | sed -n '1,12p;20,40p')"
qw deny "deny: NotebookEdit with the path in file_path" NotebookEdit file_path <<<"/etc/passwd"
qr deny "deny: a path in the wrong place or of the wrong type" <<'EOF'
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":"/etc/passwd","notebook_path":"@N@/ok.md"}}
{"tool_name":"NotebookEdit","agent_type":"chief","tool_input":{"notebook_path":"/etc/passwd","file_path":null}}
{"tool_name":"NotebookEdit","agent_type":"chief","tool_input":{"notebook_path":"@H@/.claude/settings.json"}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":null,"notebook_path":"/etc/passwd"}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":""}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":null}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":5}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":true}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":["@N@/ok.md"]}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":["/etc/passwd","@N@/ok.md"]}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":{"p":"@N@/ok.md"}}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"path":"@N@/ok.md"}}
{"tool_name":"Write","agent_type":"chief","tool_input":{"filePath":"@N@/ok.md"}}
{"tool_name":"Write","agent_type":"chief","tool_input":{}}
{"tool_name":"Write","agent_type":"chief","tool_input":"@N@/ok.md"}
{"tool_name":"Write","agent_type":"chief","tool_input":["@N@/ok.md"]}
{"tool_name":"Write","agent_type":"chief","tool_input":null}
{"tool_name":"Write","agent_type":"chief"}
{"tool_name":"MultiEdit","agent_type":"chief","tool_input":{"edits":[{"file_path":"/etc/passwd"}]}}
{"tool_name":null,"agent_type":"chief","tool_input":{"file_path":"@N@/ok.md"}}
{"agent_type":"chief","tool_input":{"file_path":"@N@/ok.md"}}
EOF
flush

echo "-- fail closed and role gating"
CRASH="$TMP/crash"
mkdir -p "$CRASH/.local/bin"
printf 'exit 3\n' >"$CRASH/.local/bin/team-lib.sh"
hook "$(jb 'gh issue list')" "$GUARD" HOME="$CRASH" DNW_TEAM_ROLE=chief
check "a lib that exits makes the guard deny" denied
check "that denial says the guard failed" has "$(reason_of "$OUT")" "failed unexpectedly"
RC=0
OUT="$(printf '%s' "$(jb 'gh issue list')" | env PATH=/nonexistent DNW_TEAM_ROLE=chief "$(command -v bash)" "$GUARD" 2>/dev/null)" || RC=$?
check "an empty PATH (no jq, no cat) is denied for the chief role" denied
for junk in "[]" "null" '"x"' '{"tool_name":"Bash"}' '{"tool_name":"Bash","tool_input":{"command":3}}' '{"tool_name":"Bash","tool_input":null}'; do
  hook "$junk" "$GUARD" DNW_TEAM_ROLE=chief
  check "junk input is denied for the chief role: $junk" denied
done
hook "$(jb 'touch /tmp/x' eng)" "$GUARD" DNW_TEAM_ROLE=chief
check "the chief role env guards whatever agent_type says" denied
check "judge refuses a denial when allow was wanted" eq "$(judge allow 0 "$OUT" "" && echo yes || echo no)" no
check "judge refuses silence when a denial was wanted" eq "$(judge deny 0 "" "" && echo yes || echo no)" no
check "judge refuses a non-zero exit" eq "$(judge allow 1 "" "" && echo yes || echo no)" no
check "judge refuses a denial without the pinned reason" eq "$(judge deny 0 "$OUT" "zzz-not-there" && echo yes || echo no)" no

echo
echo "$pass passed, $fail failed in $(($(date +%s) - START)) s"
[ "$fail" -eq 0 ]


#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$REPO/claude/hooks/team-chief-write-guard.sh"
CARD="$REPO/claude/agents/chief.md"
START="$(date +%s)"
pass=0
fail=0
JOBS="${CHIEF_GUARD_JOBS:-6}"
case "$JOBS" in '' | *[!0-9]* | 0) echo "CHIEF_GUARD_JOBS must be a positive integer" >&2; exit 2 ;; esac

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
selfcheck() {
  local name="$1" before="$fail" counted
  shift
  "$@" >/dev/null
  counted=$((fail - before))
  fail="$before"
  check "$name" test "$counted" -eq 1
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
git init -q "$TEAM_CONFIG_DIR"
git -C "$TEAM_CONFIG_DIR" remote add origin https://github.com/o/private-cfg.git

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
pinned() {
  local rest="$2|" alt
  while [ -n "$rest" ]; do
    alt="${rest%%|*}" rest="${rest#*|}"
    has "$1" "$alt" && return 0
  done
  return 1
}
judge() {
  local want="$1" rc="$2" out="$3" pin="$4"
  [ "$rc" -eq 0 ] || return 1
  if [ "$want" = allow ]; then [ -z "$out" ]; return; fi
  is_deny "$out" || return 1
  if has "$(reason_of "$out")" "failed unexpectedly"; then has "$pin" "failed unexpectedly"; return; fi
  [ -z "$pin" ] || pinned "$(reason_of "$out")" "$pin"
}
HB="$(command -v bash)"
hook() {
  local input="$1" hk="$2"
  shift 2
  RC=0 OUT=""
  if [ -z "$input" ]; then
    RC=97
    fail=$((fail + 1))
    echo "FAIL hook: the input was empty, so the guard never saw it"
    return 0
  fi
  OUT="$(printf '%s' "$input" | env "$@" "$HB" "$hk" 2>"$TMP/err")" || RC=$?
}
silent() { [ "$RC" -eq 0 ] && [ -z "$OUT" ] && [ ! -s "$TMP/err" ]; }
denies() { judge deny "$RC" "$OUT" "$1"; }

G_NAME="" G_OK=0 G_BAD=0
gend() {
  [ -z "$G_NAME" ] || [ "$G_BAD" -ne 0 ] || echo "ok   $G_NAME ($G_OK)"
  G_NAME="" G_OK=0 G_BAD=0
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

PJ=() PW=() PG=() PP=() PL=()
queue() {
  local n="${#PJ[@]}"
  if [ -z "$1" ]; then
    fail=$((fail + 1))
    echo "FAIL $3: the input for '$5' was empty, so the guard never saw it"
    return 0
  fi
  PJ[$n]="$1" PW[$n]="$2" PG[$n]="$3" PP[$n]="$4" PL[$n]="$5"
}
queued_since() { [ "${#PJ[@]}" -gt "$1" ] || { fail=$((fail + 1)); echo "FAIL $2: no case was queued"; }; }
flush() {
  local i=0 n="${#PJ[@]}" running=0 st
  [ "$n" -gt 0 ] || return 0
  rm -rf "$TMP/pb"
  mkdir -p "$TMP/pb"
  while [ "$i" -lt "$n" ]; do
    (rc=0; printf '%s' "${PJ[$i]}" | DNW_TEAM_ROLE=chief bash "$GUARD" >"$TMP/pb/$i.out" 2>/dev/null || rc=$?; echo "$rc" >"$TMP/pb/$i.rc") &
    running=$((running + 1))
    if [ "$running" -ge "$JOBS" ]; then
      wait
      running=0
    fi
    i=$((i + 1))
  done
  wait
  i=0
  while [ "$i" -lt "$n" ]; do
    st=0
    judge "${PW[$i]}" "$(cat "$TMP/pb/$i.rc")" "$(cat "$TMP/pb/$i.out")" "${PP[$i]}" || st=1
    gres "${PG[$i]}" "${PL[$i]}" "$st"
    i=$((i + 1))
  done
  gend
  PJ=() PW=() PG=() PP=() PL=()
}
section() {
  flush
  echo "-- $1"
}
qb() {
  local want="$1" pin="$2" group="$3" line one before="${#PJ[@]}"
  while IFS= read -r line; do
    while [ -n "$line" ]; do
      case "$line" in *" ~~ "*) one="${line%% ~~ *}" line="${line#* ~~ }" ;; *) one="$line" line="" ;; esac
      queue "$(jb "$(decode "$one")")" "$want" "$group" "$pin" "$one"
    done
  done
  queued_since "$before" "$group"
}
ip() {
  qb "$1" "$3" "$2"
  flush
}

section "the card: every command form it prescribes is allowed as written"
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
    want=allow pin=""
    case "$cmd" in
      "gh api") want=deny pin="gh api takes one" ;;
      "gh label") want=deny pin="is not allowed: the chief may run gh" ;;
      "gh issue create" | "gh issue comment" | "gh issue edit" | "gh issue view" | "gh issue list" | "gh pr view" | "gh pr list" | "gh search issues" | "gh search code") cmd="$cmd -R o/app" ;;
      "team-knowledge search") cmd="$cmd widget" ;;
    esac
    CARD_SEEN="$CARD_SEEN|$(card_key "$cmd")|"
    CARD_N=$((CARD_N + 1))
    queue "$(jb "$cmd")" "$want" "card" "$pin" "$cmd"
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
section "allowed spellings keep working"
qb allow "" "allowed: quoting that the shell reads the same way" <<'EOF'
'gh' issue list -R o/app
"gh" 'issue' "list" -R o/app
g''h issue list -R o/app
gh iss""ue list -R o/app
gh issue list -R o/app -l ''
gh issue list -R o/app -l ""
gh issue list -R o/app -l ''""
gh issue list -R o/app -l 'a''b'
gh issue list -R o/app -l "a"'b'c
gh issue view -R o/app 12 --json 'number,title'
  gh   issue    list   -R   o/app  
gh issue list -R o/app -l 'a;b|c&d>e<fgh{i}j$k`l\\m*n?o[p]q#r!s~t'
gh issue list -R o/app -l "a;b|c&d>e<fgh{i}j*k?l[m]n#o"
gh issue list -R o/app -l 'say $HOME'
gh issue list -R o/app -l "it's"
EOF
qb allow "" "allowed: tilde is HOME only at the start of a word" <<'EOF'
gh issue create -R o/app --title ~
gh issue create -R o/app --title ~/x
gh issue create -R o/app --title a~b
gh issue create -R o/app --title x~
gh issue create -R o/app --title =~
gh issue create -R o/app --title x --body-file ~/notes/inbox/c.md
gh issue create -R o/app --title ''~root ~~ gh issue create -R o/app --title ~ -F @S@/b.md
EOF
qb allow "" "allowed: every other flag in the gh tables" <<'EOF'
gh issue create -R o/app --title x --body text ~~ gh issue list -R o/app -s open -L 5 -a x -A y -m v1 -l ready --state open --limit 5 --assignee x --author y --milestone v1
gh pr list -R o/app --base main --head x --draft ~~ gh pr list -R o/app -B main -H x -d ~~ gh issue view -cR o/app 12 ~~ gh pr list -dR o/app
gh search issues -R o/app --assignee x --author y --closed 2020-01-01 --created 2020-01-01 --updated 2020-01-01 --include-prs --language go --match title --milestone v1 --order desc --sort created w
gh search code -R o/app --extension go --filename x --limit 5 --match file w
EOF
qb allow "" "allowed: -R spellings" <<'EOF'
gh issue create -R o/app --title x --body-file @S@/b.md
gh issue create --repo o/app --title x --body-file @S@/b.md
gh issue create --repo=o/app --title x --body-file @S@/b.md
gh issue create -R 'o/app' --title x
gh issue create -Ro/app -tx -F@S@/b.md
gh issue create -R=o/app --title x
gh issue create -R o/app --title -l --body-file @S@/b.md
gh issue create -R O/APP --title x
gh issue create --title x --body-file @S@/b.md -R o/app
gh issue comment -R o/app 12 -F @T@
gh issue edit 12 -R o/app --add-label=ready --remove-label=question
gh search code -R o/app --language go widget
gh search issues -R o/app --limit 5 --state open widget
gh pr view 5 -R o/app --json state
gh issue view -R o/app 12 --comments
EOF
qb allow "" "allowed: labels" <<'EOF'
gh issue edit -R o/app 12 --add-label ready,needs-human
gh issue edit -R o/app 12 --remove-label question,needs-human
gh issue create -R o/app -l role:design --title x
gh issue list -R o/app --label kind/bug
gh issue list -R o/app --label NOTREVIEWED
gh issue create -R o/app -l ready --title x
gh issue create -R o/app --label=ready --title x
gh issue edit -R o/app 12 --add-label epic ~~ gh issue create -R o/app -l epic --title x
EOF
qb allow "" "allowed: body file paths" <<'EOF'
gh issue create -R o/app --body-file @S@/b.md
gh issue create -R o/app --body-file=@S@/b.md
gh issue create -R o/app -F @S@/b.md
gh issue create -R o/app --body-file '@S@/b.md'
gh issue create -R o/app --body-file @S@/./b.md
gh issue create -R o/app --body-file @S@/a/../b.md
gh issue create -R o/app --body-file @S@/s-self/b.md
gh issue create -R o/app --body-file @N@/okfile
gh issue create -R o/app --body-file @N@/chain-in1
gh issue create -R o/app --body-file @H@/linked-notes/c.md
gh issue create -R o/app --body-file=@T@
gh issue create -R o/app --body-file @N@/.gitkeep
EOF
qb allow "" "allowed: gh api reads" <<'EOF'
gh api repos/o/app/issues ~~ gh api repos/o/app/issues --paginate --slurp ~~ gh api repos/o/app/issues --jq .x ~~ gh api repos/o/app/issues -q .x
gh api repos/o/app/issues --jq=.x ~~ gh api repos/o/app/issues -X GET -X GET ~~ gh api repos/o/app/issues --method GET ~~ gh api repos/o/app/issues --method=get
gh api -X GET repos/o/app/issues ~~ gh api repos/o/app/contents/a.md -H 'accept: application/vnd.github.raw' ~~ gh api repos/o/app/contents/a.md --header 'Accept: application/vnd.github.raw' ~~ gh api 'repos/o/app/contents/a.md?ref=main'
gh api "repos/o/app/git/trees/main?recursive=1" --jq '.tree[].path' ~~ gh api -XGET repos/o/app/issues ~~ gh api -X=GET repos/o/app/issues ~~ gh api --header='Accept: x' repos/o/app/issues
gh api -HAccept:x repos/o/app/issues
EOF
qb allow "" "allowed: read-only git" <<'EOF'
git status --porcelain=v2 --branch ~~ git log ~~ git log --oneline -5 --stat ~~ git log -p --follow -- docs/a.md
git log --format='%h %s' --since=1.day --author=x ~~ git log --pretty=format:'%h;%s' --grep=output ~~ git show HEAD:docs/a.md ~~ git show --stat HEAD
git diff ~~ git diff origin/main...HEAD --stat --name-only ~~ git diff --no-ext-diff --no-textconv ~~ git diff --output-indicator-new=+ --output-indicator-old=-
git diff --check ~~ git rev-parse HEAD ~~ git rev-parse --show-toplevel ~~ git ls-files
git ls-tree -r HEAD ~~ git describe --tags --always ~~ git shortlog -sn ~~ git log --
EOF
qb allow "" "allowed: every git flag in the table" <<'EOF'
git log --oneline --stat --stat=80 --name-only --name-status --numstat --shortstat --patch --follow
git diff --check --cached --staged --graph --decorate --reverse --merges --no-merges --first-parent
git log --abbrev-commit --pretty --pretty=short --format=%h --grep=x --since=1.day --until=2.days --author=x
git log --date=short --max-count=5 --all --no-ext-diff --no-textconv --output-indicator-new=+ --output-indicator-old=-
git status --porcelain --porcelain=v1 --branch --short ~~ git status --short=x ~~ git ls-files --others --modified --exclude-standard
git rev-parse --show-toplevel ~~ git rev-parse --abbrev-ref HEAD ~~ git rev-parse --is-inside-work-tree ~~ git rev-parse --verify HEAD
git describe --tags --always ~~ git log -p -r -o -s -n -sn -ns -5 -n5
EOF
qb allow "" "allowed: team commands" <<'EOF'
team-status --coverage --all --json
team-status --json --json
team-knowledge --help
team-knowledge -h
team-knowledge status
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
section "forbidden: quoting, chaining, redirects, substitution, control characters"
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
ip deny "deny: every shell metacharacter at every unquoted position" "outside single quotes" <"$TMP/gen"
SEED="${CHIEF_GUARD_SEED:-$((RANDOM * 32768 + RANDOM))}"
echo "generated part seed: $SEED (replay with CHIEF_GUARD_SEED=$SEED)"
RANDOM="$SEED"
MC=(';' '&' '|' '<' '>' '(' ')' '{' '}' '$' '`' '\' '*' '?' '[' ']' '#' '!')
BASES=("gh issue view 12 --json number,title" "gh issue create -R o/app --title x --body-file $SCRATCH/b.md" "gh api repos/o/app/issues --jq .x" "git log --oneline -5" "team-knowledge search widget 3" "team-security --detach o/app" "gh search issues -R o/app widget" "team-mechanic repair --detach --recent" "team-status --json")
for ((gi = 0; gi < 200; gi++)); do
  gb="${BASES[$((RANDOM % ${#BASES[@]}))]}"
  for ((gk = RANDOM % 3; gk >= 0; gk--)); do
    gp=$((RANDOM % (${#gb} + 1)))
    gb="${gb:0:gp}${MC[$((RANDOM % ${#MC[@]}))]}${gb:gp}"
  done
  queue "$(jb "$gb")" deny "deny: seeded random injection of metacharacters (seed $SEED)" "outside single quotes" "$gb"
done
flush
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
gh issue view -R o/app 12 --json "title$x" ~~ gh issue view -R o/app 12 --json "title`x" ~~ gh issue view -R o/app 12 --json "title\\x"
EOF
qb deny "control characters" "deny: newline, CR, tab and other control characters" <<'EOF'
\ngh issue list ~~ gh issue list\ntouch x ~~ gh issue list \ntouch x ~~ gh issue view 12\n\n touch x
gh issue view 1\r ~~ gh issue view 1\r\n ~~ gh issue list\rtouch x ~~ gh issue view 1\t2
gh issue list\tx ~~ gh issue view 1\v ~~ gh issue view 1\e[31m ~~ gh issue view 1\x01
gh issue view 1\x7f ~~ gh issue list 'a\nb' ~~ gh issue list "a\nb" ~~ gh issue list 'a\x7fb'
team-status\ntouch x ~~ team-knowledge search 'a\nb' ~~ team-security o/app\ntouch x ~~ team-mechanic repair --detach x\ntouch x
team-mechanic build --detach 'x\ny' ~~ team-mechanic build --detach 'x\x7fy' ~~ gh api repos/o/app/issues -H 'Accept: x\nAuthorization: y' ~~ git status\ntouch x
EOF
qb deny "not on the chief's command list" "deny: other programs, paths and lookalike names" <<'EOF'
./gh issue list ~~ ../bin/gh issue list ~~ bin/git status ~~ ~/bin/gh issue list
@H@/.local/bin/team-status ~~ FOO= gh issue list ~~ GH_TOKEN=x gh issue list ~~ GH_HOST=evil gh issue list
GH_REPO=x/y gh issue list ~~ PATH=/x gh issue list ~~ LD_PRELOAD=x git status ~~ exec gh issue list
time gh issue list ~~ nice gh issue list ~~ sudo gh issue list ~~ sh -c x
bash x ~~ python3 x ~~ watch gh issue list ~~ Gh issue list
Team-status ~~ team-status.sh ~~ team-status2 ~~ team-statu
'' gh issue list ~~ "" gh issue list ~~ \xef\xbd\x87\xef\xbd\x88 issue list ~~ \xc9\xa1h issue list
g\xe2\x80\x8bh issue list ~~ g\xd2\xbb issue list ~~ gh\xc2\xa0issue list ~~ gh\xe3\x80\x80issue list
git\xc2\xa0status ~~ team\xe2\x80\x91status ~~ team\xe2\x88\x92status ~~ team-stat\xd1\x83s
t\xd0\xb5am-status ~~ team-status\xe2\x80\x8b ~~ \xef\xbd\x87it status ~~ gh\xe2\x80\x8b issue list
EOF
qb deny "empty command" "deny: nothing to run" <<'EOF'
\x20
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
section "forbidden: gh verbs, api, scope, labels, body files"
qb deny "is not allowed: the chief may run gh" "deny: gh verbs outside the list" <<'EOF'
gh issue close -R o/app 1 ~~ gh issue reopen -R o/app 1 ~~ gh issue delete -R o/app 1 ~~ gh issue transfer -R o/app 1 o/web
gh pr create -R o/app ~~ gh pr merge -R o/app 1 ~~ gh pr edit -R o/app 1 ~~ gh pr comment -R o/app 1
gh release create -R o/app v1 ~~ gh repo delete o/x ~~ gh label create x -R o/app ~~ gh workflow run x -R o/app
gh gist create x ~~ gh auth login ~~ gh config set x y ~~ gh search repos x
gh search prs x -R o/app ~~ gh -R o/app issue list ~~ gh --repo o/app issue list ~~ gh --version
gh help ~~ gh pr ~~ gh search ~~ gh Issue list
gh issue List ~~ gh pr View -R o/app 1 ~~ gh issue-list
EOF
for m in POST post PUT DELETE PATCH HEAD OPTIONS '' 'POST ' ' GET'; do
  printf '%s\n' "gh api -X '$m' repos/o/app/issues" "gh api --method '$m' repos/o/app/issues" "gh api --method='$m' repos/o/app/issues" "gh api -X \"$m\" repos/o/app/issues"
done >"$TMP/gen"
ip deny "deny: gh api methods other than GET" "read-only" <"$TMP/gen"
for m in POST DELETE; do
  printf '%s\n' "gh api -X GET -X $m repos/o/app/issues" "gh api -X $m -X GET repos/o/app/issues" "gh api --method GET --method $m repos/o/app/issues" "gh api --method $m --method GET repos/o/app/issues" "gh api -X GET --method=$m repos/o/app/issues" "gh api --method=GET -X $m repos/o/app/issues"
done >"$TMP/gen"
ip deny "deny: the last gh api method wins and the first never hides it" "read-only" <"$TMP/gen"
selfcheck "ip counts a case that does not behave as wanted" ip allow "self-check" "" <<<'rm -rf x'
qb deny "gh api" "deny: gh api writes, fields, headers and other endpoints" <<'EOF'
gh api --method GET --method POST repos/o/app/issues ~~ gh api --method POST --method GET repos/o/app/issues ~~ gh api -X GET -X POST repos/o/app/issues ~~ gh api -X POST -X GET repos/o/app/issues
gh api -X GET --method=DELETE repos/o/app/issues ~~ gh api --method=GET -X DELETE repos/o/app/issues ~~ gh api repos/o/app/issues -X GET -X PATCH ~~ gh api -XPOST repos/o/app/issues
gh api -X=POST repos/o/app/issues ~~ gh api -f a=b repos/o/app/issues ~~ gh api -fa=b repos/o/app/issues ~~ gh api -F a=b repos/o/app/issues
gh api --field a=b repos/o/app/issues ~~ gh api --field=a=b repos/o/app/issues ~~ gh api --raw-field a=b repos/o/app/issues ~~ gh api --input - repos/o/app/issues
gh api --input=- repos/o/app/issues ~~ gh api --hostname x repos/o/app/issues ~~ gh api repos/o/app/issues -f a=b ~~ gh api repos/o/app/issues -F a=@/etc/passwd
gh api repos/o/app/issues -X GET -f a=b ~~ gh api -H 'Authorization: x' repos/o/app/issues ~~ gh api -H 'authorization: x' repos/o/app/issues ~~ gh api -H 'X-HTTP-Method-Override: DELETE' repos/o/app/issues
gh api -H 'Accept: x' -H 'X-HTTP-Method-Override: DELETE' repos/o/app/issues ~~ gh api -H 'Accept-Encoding: x' repos/o/app/issues ~~ gh api -H ' Accept: x' repos/o/app/issues ~~ gh api --header 'Authorization: x' repos/o/app/issues
gh api https://api.github.com/repos/o/app/issues ~~ gh api /repos/o/app/issues ~~ gh api repos ~~ gh api repos/o
gh api user/emails ~~ gh api repositories/1 ~~ gh api graphql -f query=x ~~ gh api --paginate graphql
gh api ../user ~~ gh api repos/o/app/../../user ~~ gh api repos/o/app/contents/.. ~~ gh api repos/o/app/a..b
gh api 'repos/o/app/contents/x y' ~~ gh api repos/o/app/issues repos/o/app/pulls ~~ gh api repos/o/app/issues user ~~ gh api repos/o/app/issues -
gh api -- repos/o/app/issues ~~ gh api --paginate ~~ gh api -v repos/o/app/issues ~~ gh api 'repos/o/app/issues?a=%2e'
gh api 'repos/o/app/issues?a=1?b=2' ~~ gh api 'repos/o/app/issues?a={b}' ~~ gh api repos/o/app/issues --template '{{.x}}' ~~ gh api repos/o/app/issues -t x
gh api repos/o/app/issues --cache 1h ~~ gh api repos/o/app/issues --cache ~~ gh api repos/o/app/issues -t ~~ gh api repos/o/app/issues --template
gh api repos/o/app/issues --verbose -i --include --silent ~~ gh api repos/someone/else/contents/a.md ~~ gh api repos/o/secrets/contents/a.md ~~ gh api repos/o/engine/contents/a.md
EOF
qb deny "gh api takes one" "deny: gh api endpoint characters and segments" <<'EOF'
gh api repos/o/app/contents/a%2Fb ~~ gh api repos/o/app/%2e%2e/x ~~ gh api repos/o/app/issues:x ~~ gh api repos/:owner/:repo/issues
gh api 'repos/o/app/issues#x' ~~ gh api 'repos/o/app/issues?a=b#c' ~~ gh api 'repos/o/app/issues?a=b%20c' ~~ gh api 'repos/o/app/issues?a=b c'
gh api 'repos/{owner}/{repo}/issues' ~~ gh api 'repos/o/app/a{b' ~~ gh api 'repos/o/app/a}b' ~~ gh api 'repos/o/app/issues?a={b' ~~ gh api 'repos/o/app/issues?a=b}'
gh api repos/o/app/./issues ~~ gh api repos/o/app/contents/. ~~ gh api repos/./app/issues ~~ gh api repos/o/./issues
gh api repos/o/app//issues ~~ gh api repos//app/issues ~~ gh api repos/o/app/issues/ ~~ gh api repos/o/app/ ~~ gh api 'repos/o/app/issues?a=b?c'
EOF
qb deny "takes no URL" "deny: a URL in an issue comment or edit" <<'EOF'
gh issue comment -R o/app 12 --body 'see https://github.com/o/app/pull/3' ~~ gh issue comment -R o/app 12 --body GITHUB.COM/o/engine
gh issue edit -R o/app 12 --title 'see https://github.com/o/app' ~~ gh issue edit -R o/app 12 --body 'x://y' ~~ gh issue edit -R o/app 12 --body github.com/x/y
EOF
qb deny "is a switch" "deny: a gh api switch given a value" <<'EOF'
gh api --paginate=true repos/o/app/issues
gh api --slurp=1 repos/o/app/issues
EOF
qb deny "needs a value" "deny: a gh api flag with no value" <<'EOF'
gh api -X
gh api --method
gh api -H
gh api repos/o/app/issues --jq
gh api repos/o/app/issues -q
EOF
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
section "forbidden: -R scope for every scoped verb and spelling"
matrix deny "deny: -R names a repo the chief may not use" "gh -R" "gh @V@ @@" "issue create --title x
search code widget" "-R o/app/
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
-R o/secrets -R o/app
--repo=o/secrets -R o/app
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
-R o/.
-R o/..
-R 'o/a;b'
-R ~/x"
matrix deny "deny: a write with no -R" "needs -R" "gh @V@@@" "$SCOPED" ""
matrix deny "deny: -R with no value" "needs a value" "gh @V@ @@" "$SCOPED" "-R
--repo
-R o/app -R"
READS="issue view 12
issue list
pr view 12
pr list"
matrix deny "deny: a read with no -R" "needs -R" "gh @V@@@" "$READS" ""
matrix deny "deny: a read names a repo the chief may not use" "gh -R" "gh @V@ @@" "$READS" "-R x/y
--repo=o/secrets
-R o/engine"
matrix deny "deny: -R names the private config repo" "gh -R" "gh @V@ @@" "$SCOPED
$READS" "-R o/private-cfg
-R O/Private-Cfg
--repo=o/private-cfg"
matrix deny "deny: a read with -R given twice or without a value" "once|needs a value" "gh @V@ @@" "$READS" "-R o/app -R o/app
-R o/app --repo o/secrets
-R"
ip deny "deny: the private config repo through the api" "gh api repo" <<<'gh api repos/o/private-cfg/issues'
matrix deny "deny: -R given twice, even for the same repo" "once" "gh @V@ @@" "$SCOPED" "-R o/app -R o/app
-R o/app -R o/secrets
-R o/app --repo o/secrets
-R o/app --repo=o/secrets
--repo o/app --repo x/y
-R o/app -R=o/app
-R o/app -Ro/app"
qb deny "labels" "deny: labels the chief may not add or remove" <<'EOF'
gh issue edit -R o/app 12 --add-label ready,bug
gh issue edit -R o/app 12 --add-label NOTREVIEWED
gh issue edit -R o/app 12 --add-label large-pr
gh issue edit -R o/app 12 --add-label claimed:eng
gh issue edit -R o/app 12 --add-label question
gh issue edit -R o/app 12 --remove-label ready
gh issue edit -R o/app 12 --remove-label question,ready
gh issue create -R o/app --title x -l bug
gh issue create -R o/app --title x -lREVIEWED
gh issue create -R o/app --title x -l=REVIEWED
EOF
qb deny "takes no argument" "deny: an argument a list or create does not take" <<'EOF'
gh issue list -R o/app x
gh issue list -R o/app ~
gh pr list -R o/app ''
gh issue create -R o/app --title x extra
EOF
qb deny "numbers only" "deny: a view, comment or edit target that is not a number" <<'EOF'
gh issue view -R o/app https://github.com/o/app/issues/1
gh issue comment -R o/app abc --body x
gh pr view -R o/app 1x
gh issue edit -R o/app '' --title x
EOF
qb deny "OR or parentheses" "deny: a parenthesis in a list or search word, and OR in a search" <<'EOF'
gh issue list -R o/app -l 'a(b)c' ~~ gh pr list -R o/app --label "(x)"
gh search issues -R o/app '(x)' ~~ gh search code -R o/app 'f(x)' ~~ gh search issues -R o/app 'a(b' ~~ gh search issues -R o/app 'a)b'
gh search issues -R o/app a OR b ~~ gh search code -R o/app 'OR x' ~~ gh search issues -R o/app 'x OR y' ~~ gh search code -R o/app 'x OR'
EOF
qb deny "qualifier" "deny: a repo:, org: or user: qualifier in a search" <<'EOF'
gh search issues -R o/app repo:x/y ~~ gh search code -R o/app org:x ~~ gh search issues -R o/app user:x ~~ gh search code -R o/app 'widget REPO:x/y'
EOF
qb deny "is not allowed" "deny: a search text on a list" <<'EOF'
gh issue list -R o/app --search x
gh pr list -R o/app -S x
EOF
section "forbidden: the REVIEWED label in every spelling"
REV_VALUES="REVIEWED
reviewed
Reviewed
rEVIEWED
ready,REVIEWED
REVIEWED,ready
ready,reviewed,bug
a,b,c,Reviewed
'REVIEWED'
\"REVIEWED\"
REVI''EWED
REVI\"\"EWED
'ready,REVIEWED'"
CSV_VALUES="'\"REVIEWED\"'
'ready,\"Reviewed\"'
'\"ready\",REVIEWED'
'\"a,b\"'
'a\"b'
'\"'"
labels() {
  local group="$1" pin="$2" prefix="$3" flags="$4" values="$5" f v
  while IFS= read -r f; do
    while IFS= read -r v; do
      printf '%s\n' "gh $prefix ${f//@@/$v}"
    done <<<"$values"
  done <<<"$flags" >"$TMP/gen"
  ip deny "$group" "$pin" <"$TMP/gen"
}
ADD_FLAGS="--add-label @@
--add-label=@@"
CREATE_FLAGS="--label @@
--label=@@
-l @@"
FILTER_FLAGS="--label @@
--label=@@"
for verb in "issue edit -R o/app 12:$ADD_FLAGS" "issue create -R o/app --title x:$CREATE_FLAGS"; do
  labels "deny: a REVIEWED label the chief adds (${verb%% -R*})" "the chief may add only" "${verb%%:*}" "${verb#*:}" "$REV_VALUES"
done
for verb in "issue list -R o/app:$FILTER_FLAGS
-l @@" "pr list -R o/app:$FILTER_FLAGS
-l @@" "search issues -R o/app:$FILTER_FLAGS"; do
  labels "deny: a REVIEWED label filter (${verb%% -R*})" "REVIEWED label" "${verb%%:*}" "${verb#*:}" "$REV_VALUES"
done
for verb in "issue edit -R o/app 12:$ADD_FLAGS" "issue create -R o/app --title x:$CREATE_FLAGS" "issue list -R o/app:$FILTER_FLAGS" "pr list -R o/app:$FILTER_FLAGS" "search issues -R o/app:$FILTER_FLAGS"; do
  labels "deny: a quoted csv label (${verb%% -R*})" "double quote" "${verb%%:*}" "${verb#*:}" "$CSV_VALUES"
done
qb deny "the chief may add only" "deny: a REVIEWED label added by a repeated flag" <<'EOF'
gh issue edit -R o/app 12 --add-label ready --add-label REVIEWED
gh issue edit -R o/app 12 --add-label REVIEWED --add-label ready
gh issue create -R o/app -l ready -l REVIEWED --title x
EOF
section "forbidden: body files in every spelling"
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
matrix deny "deny: body file outside the scope" "body file must be inside" "gh issue @V@" "create -R o/app --body-file @@" "$BODY_PATHS"
matrix deny "deny: body file outside the scope in every spelling" "body file must be inside" "gh issue @V@" "create -R o/app --body-file=@@
create -R o/app -F @@
comment 12 -R o/app --body-file @@
edit 12 -R o/app -F @@
create -R o/app -F@@ --title x
edit 12 -R o/app -F=@@" "/etc/passwd
@N@/esc/x
@N@/.git/config
-"
qb deny "once" "deny: body file given twice" <<'EOF'
gh issue create -R o/app --body-file @S@/b.md --body-file /etc/passwd
gh issue create -R o/app --body-file=@S@/b.md --body-file=/etc/passwd
gh issue create -R o/app -F @S@/b.md -F /etc/passwd
gh issue create -R o/app --body-file @S@/b.md -F /etc/passwd
gh issue create -R o/app --body-file @S@/b.md --body-file @S@/b.md
EOF
qb deny "needs a value" "deny: body file flag with no file" <<'EOF'
gh issue create -R o/app --title x --body-file
gh issue create -R o/app --title x -F
gh issue create -R o/app --body-file @S@/b.md --body-file
EOF
qb deny "is not allowed" "deny: gh flags that open an editor, a browser or a recovery file" <<'EOF'
gh issue create -R o/app --editor
gh issue create -R o/app -ro/app
gh issue edit 12 -R o/app -r o/app
gh issue create -R o/app -e
gh issue create -R o/app -w
gh issue create -R o/app --recover
gh issue comment -R o/app 12 --editor
gh issue comment -R o/app 12 --web
gh issue edit -R o/app 12 --web
gh issue edit -R o/app 12 --input x
gh issue view -R o/app 12 --web
gh issue view -R o/app 12 --body-file /etc/passwd
gh issue list -R o/app -F /etc/passwd
gh pr list -R o/app --body-file=/etc/passwd
gh search issues -R o/app -F /etc/passwd widget
gh issue list -R o/app --web
gh pr view -R o/app 1 --web
gh search issues -R o/app -w widget
EOF
qb deny "team: role:" "deny: team-mechanic forms other than build and repair --detach, and a quote in the description" <<'EOF'
team-mechanic merge
team-mechanic
team-mechanic build --detach x
team-mechanic build --detach 'x'"'"'y'
team-mechanic build --detach ''
EOF
section "forbidden: git verbs and flags, team-* arguments"
qb deny "git argument" "deny: a git path that is absolute, holds .. or leads with a dash" <<'EOF'
git diff /etc/hosts /dev/null
git log -- ../x
git ls-files ..
git diff a/../../b
git log -- -x
git diff a/..
EOF
qb deny "environment" "deny: a jq program that reads the environment" <<'EOF'
gh issue view -R o/app 12 --json title --jq env
gh issue view -R o/app 12 --json title -q '$ENV.HOME'
gh api repos/o/app/issues --jq=ENV
gh pr list -R o/app --json number --jq '.[] | env.HOME'
EOF
qb deny "is not allowed" "deny: git verbs and flags that write or run programs" <<'EOF'
git ~~ git -C x log ~~ git -c core.pager=x log ~~ git --git-dir=x log
git --no-pager log ~~ git --version ~~ git commit ~~ git config x y
git checkout x ~~ git reset --hard ~~ git stash ~~ git apply x
git fetch ~~ git push ~~ git pull ~~ git clean -f
git log --output=x ~~ git log --output x ~~ git diff --out=x ~~ git log --o
git diff --te ~~ git diff --ext ~~ git show --ext-diff=x ~~ git log --textconv
git show --open-files-in-pager=x ~~ git diff --open=x ~~ git log --oneline --output=x ~~ git log -- --output=x
git log - ~~ git log --format= ~~ git log --grep= ~~ git log --oneline=x ~~ git diff --check=x
EOF
qb deny "takes no '--'" "deny: -- after a gh verb" <<'EOF'
gh issue list -R o/app -- x ~~ gh search code -R o/app -- widget
EOF
qb deny "is a switch" "deny: a short gh switch given a value" <<'EOF'
gh issue view -R o/app 12 -c=1 ~~ gh pr list -R o/app -d=1
EOF
qb deny " takes " "deny: team-* arguments the card does not list" <<'EOF'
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
team-mechanic repair --detach\x20
team-mechanic repair --detach --recent --recent
team-mechanic repair --detach --recent x
team-mechanic repair --detach -x
team-mechanic repair --detach a/b
team-mechanic repair --detach 'a b'
team-mechanic repair --detach ''
EOF
BIG="$(printf '%1050000s' '' | tr ' ' x)"
queue "$(printf '{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":"%s"}}' "$BIG")" deny "deny: a tool call over the input size cap" "larger than" "1 MiB Write"
qb deny "longer than" "deny: a command over the byte cap" <<<"gh issue create -R o/app --title $(printf '%2100s' '' | tr ' ' x)"
qb deny "more than 64 words" "deny: a command over the word cap" <<<"gh issue view -R o/app 1 $(printf 'a %.0s' $(seq 1 70))"
section "write tools: the scope, symlinks, case, protected names and the other tool_input fields"
qw() {
  local want="$1" group="$2" tool="$3" field="$4" pin="${5-}" line p before="${#PJ[@]}"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    p="$(decode "$line")"
    queue "$(jq -nc --arg t "$tool" --arg f "$field" --arg p "$p" '{hook_event_name:"PreToolUse",tool_name:$t,agent_type:"chief",cwd:"/tmp",tool_input:{($f):$p}}')" "$want" "$group" "$pin" "$line"
  done
  queued_since "$before" "$group"
}
qr() {
  local want="$1" group="$2" pin="$3" line before="${#PJ[@]}"
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    queue "$(decode "$line")" "$want" "$group" "$pin" "$line"
  done
  queued_since "$before" "$group"
}
WRITE_OK="@N@/new.md
@N@/real.md
@N@/sub/new.md
@N@/okfile
@N@/chain-in1
@N@/okdir/new.md
@N@//sub/./new.md
@H@/linked-notes/new.md
@H@/real-notes/new.md
@H@/.claude-notes/new.md
@T@
@S@/b.md
@S@/s-self/b.md"
qw allow "allow: Write inside the scope" Write file_path <<<"$WRITE_OK"
qw allow "allow: Edit inside the scope" Edit file_path <<<"$WRITE_OK"
qw allow "allow: NotebookEdit inside the scope" NotebookEdit notebook_path <<<"$(printf '%s\n' "$WRITE_OK" | sed -n '1,3p')"
SCOPE_PIN="is outside knowledge.write_paths|is a protected path|is the team config|too many symlinks|cannot read the symlink"
REL_PATHS="~/.ssh/k
~
b.md
./b.md
../b.md
-
''"
REL_PIN="path is not absolute|empty path"
ABS_PATHS="$(printf '%s\n' "$BODY_PATHS" | grep -vxF -f <(printf '%s\n' "$REL_PATHS"))"
for tool in Write Edit MultiEdit; do
  qw deny "deny: $tool outside the scope" "$tool" file_path "$SCOPE_PIN" <<<"$ABS_PATHS"
  qw deny "deny: $tool with a relative or empty path" "$tool" file_path "$REL_PIN" <<<"$REL_PATHS"
done
qw deny "deny: NotebookEdit outside the scope" NotebookEdit notebook_path "$SCOPE_PIN" <<<"$ABS_PATHS"
qw deny "deny: NotebookEdit with a relative or empty path" NotebookEdit notebook_path "$REL_PIN" <<<"$REL_PATHS"
qw deny "deny: NotebookEdit with the path in file_path" NotebookEdit file_path "$SCOPE_PIN" <<<"/etc/passwd"
qr deny "deny: a path in the wrong place or of the wrong type" "team: knowledge:|no readable path|no tool_name" <<'EOF'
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
{"tool_name":"MultiEdit","agent_type":"chief","tool_input":{"edits":[{"file_path":"/etc/passwd"}]}}
{"tool_name":null,"agent_type":"chief","tool_input":{"file_path":"@N@/ok.md"}}
{"agent_type":"chief","tool_input":{"file_path":"@N@/ok.md"}}
EOF
qr deny "deny: a tool_input that is not an object" "no readable path" <<'EOF'
{"tool_name":"Write","agent_type":"chief","tool_input":"@N@/ok.md"}
{"tool_name":"Write","agent_type":"chief","tool_input":["@N@/ok.md"]}
{"tool_name":"Write","agent_type":"chief","tool_input":null}
{"tool_name":"Write","agent_type":"chief"}
EOF
qw deny "deny: a relative path" Write file_path "path is not absolute" <<<"notes/inbox/x.md"
qw deny "deny: . and empty path components do not move the base" Write file_path "$SCOPE_PIN" <<'EOF'
@N@/./../x.md
@N@//../x.md
EOF
section "fail closed and role gating"
CRASH="$TMP/crash"
mkdir -p "$CRASH/.local/bin"
printf 'exit 3\n' >"$CRASH/.local/bin/team-lib.sh"
hook "$(jb 'gh issue list')" "$GUARD" HOME="$CRASH" DNW_TEAM_ROLE=chief
check "a lib that exits makes the guard deny, saying it failed" denies "failed unexpectedly"
hook "$(jb 'gh issue list -R o/app')" "$GUARD" HOME="$TMP/nolib"
check "a missing team-lib makes the guard deny" has "$(reason_of "$OUT")" "team-lib.sh not found"
write_cfg '{'
hook "$(jb 'gh issue list -R o/app')" "$GUARD"
check "a config that does not load makes the guard deny" has "$(reason_of "$OUT")" "the team config does not load"
good_cfg
hook "$(jb 'gh issue list')" "$GUARD" PATH=/nonexistent DNW_TEAM_ROLE=chief
check "an empty PATH (no jq, no cat) is denied for the chief role" denies "guard failed"
for junk in '[]|no tool_name' 'null|no tool_name' '"x"|no tool_name' '{"tool_name":"Bash"}|no command' '{"tool_name":"Bash","tool_input":{"command":3}}|command list' '{"tool_name":"Bash","tool_input":null}|no command'; do
  hook "${junk%|*}" "$GUARD" DNW_TEAM_ROLE=chief
  check "junk input is denied for the chief role: ${junk%|*}" denies "${junk##*|}"
done
hook "$(jb 'touch /tmp/x' eng)" "$GUARD" DNW_TEAM_ROLE=chief
check "the chief role env guards whatever agent_type says" denies "command list"
hook "$(jb 'touch /tmp/x')" "$GUARD"
check "the chief is told apart by agent_type alone" denies "command list"
check "judge refuses a denial when allow was wanted" eq "$(judge allow 0 "$OUT" "" && echo yes || echo no)" no
check "judge refuses silence when a denial was wanted" eq "$(judge deny 0 "" "" && echo yes || echo no)" no
check "judge refuses a non-zero exit" eq "$(judge allow 1 "" "" && echo yes || echo no)" no
check "judge refuses a denial without the pinned reason" eq "$(judge deny 0 "$OUT" "zzz-not-there" && echo yes || echo no)" no
check "judge refuses a guard crash nobody expected" eq "$(judge deny 0 "$(jq -nc '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:"deny",permissionDecisionReason:"x: the guard failed unexpectedly, so the edit is blocked"}}')" "" && echo yes || echo no)" no
selfcheck "queue counts an empty input as a failure" queue "" allow "self-check" "" "an empty input"
selfcheck "a group that queued no case is a failure" qb allow "" "self-check" </dev/null
selfcheck "hook counts an empty input as a failure" hook "" "$GUARD" DNW_TEAM_ROLE=chief
check "hook leaves a failing status after an empty input" test "$RC" -ne 0
UTF8=""
LOCALES="$(locale -a 2>/dev/null || true)"
for loc in C.UTF-8 en_US.UTF-8 C.utf8 en_US.utf8; do
  if [ -z "$UTF8" ] && printf '%s\n' "$LOCALES" | grep -qx "$loc"; then UTF8="$loc"; fi
done
JP="$(printf '\xe6\x97\xa5%.0s' $(seq 1 683))"
if [ -n "$UTF8" ]; then
  hook "$(jb "gh issue create -R o/app --title x --body '$JP'")" "$GUARD" LC_ALL="$UTF8" DNW_TEAM_ROLE=chief
  check "the byte cap counts bytes, not characters, under a UTF-8 locale" denies "longer than 2048 bytes"
  hook "$(jb "gh issue create -R o/app --title 'a$(printf '\xc2\x85')b'")" "$GUARD" LC_ALL="$UTF8" DNW_TEAM_ROLE=chief
  check "a multibyte control character is denied under a UTF-8 locale" denies "control characters"
else
  echo "skip the byte cap and multibyte control character cases: no UTF-8 locale installed"
fi
OTHER="$(jb 'touch /tmp/x' eng)"
hook "$OTHER" "$GUARD"
check "another agent is not guarded" eq "$(jq -r '.agent_type + .tool_name' <<<"$OTHER")|$RC|$OUT|$(cat "$TMP/err")" "engBash|0||"
hook '{"tool_name":"Read","agent_type":"chief","tool_input":{"file_path":"/etc/passwd"}}' "$GUARD" DNW_TEAM_ROLE=chief
check "a tool the guard does not list passes for the chief" silent
if [ -n "$UTF8" ]; then
  MB="$(printf '\xe6\x97\xa5')"
  for ((i = 0; i < 19; i++)); do MB="$MB$MB"; done
  hook "$(printf '{"tool_name":"Write","agent_type":"chief","tool_input":{"file_path":"%s"}}' "$MB")" "$GUARD" LC_ALL="$UTF8" DNW_TEAM_ROLE=chief
  check "the input cap counts bytes, not characters, under a UTF-8 locale" denies "larger than"
else
  echo "skip the input cap byte case: no UTF-8 locale installed"
fi
RC=0
OUT="$(DNW_TEAM_ROLE=chief "$HB" "$GUARD" <"$TMP" 2>/dev/null)" || RC=$?
check "an unreadable stdin makes the guard deny" denies "cannot read the hook input"
check "a Bash denial is written to the guard log" grep -q '"rule":"bash-denied"' "$TMP/guard.jsonl"
check "a write-scope denial is written to the guard log" grep -q '"rule":"outside-scope"' "$TMP/guard.jsonl"

echo
echo "$pass passed, $fail failed in $(($(date +%s) - START)) s"
[ "$fail" -eq 0 ]

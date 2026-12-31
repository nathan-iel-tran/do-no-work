#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
GUARD="$REPO/claude/hooks/team-chief-write-guard.sh"
JOBS="${CHIEF_FLAGS_JOBS:-8}"
pass=0
fail=0

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" TEAM_CONFIG_DIR="$TMP/cfg" TEAM_STATE_DIR="$TMP/state" CLAUDE_GUARD_LOG="$TMP/guard.jsonl"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_FENCE TEAM_CFG DNW_TEAM_ROLE CLAUDE_CONFIG_DIR TEAM_TODAY
S="$TEAM_STATE_DIR/chief-scratch"
N="$HOME/notes/inbox"
T="$HOME/staging/staged.md"
mkdir -p "$HOME/.local/bin" "$TEAM_CONFIG_DIR" "$S" "$N" "$HOME/staging" "$HOME/other" "$TMP/out"
ln -s "$REPO/bin/team-lib.sh" "$HOME/.local/bin/team-lib.sh"
: >"$HOME/other/f.md"
ln -s "$HOME/other/f.md" "$S/link.md"
printf '%s\n' '{"owners":["o"],"allow_repos":["o/*"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine","knowledge":{"write_paths":["~/notes/inbox"],"staging_file":"~/staging/staged.md"}}' >"$TEAM_CONFIG_DIR/config.json"

UTF8=""
for loc in C.UTF-8 en_US.UTF-8 C.utf8 en_US.utf8; do
  if locale -a 2>/dev/null | grep -qx "$loc"; then
    UTF8="$loc"
    break
  fi
done

decode() {
  local c="$1" d
  c="${c//@S@/$S}"
  c="${c//@N@/$N}"
  c="${c//@T@/$T}"
  c="${c//@H@/$HOME}"
  printf -v d '%b.' "$c"
  printf '%s' "${d%.}"
}

report() {
  if [ "$3" -eq 0 ]; then
    pass=$((pass + 1))
    echo "ok   $1: $2"
  else
    fail=$((fail + 1))
    echo "FAIL $1: $2"
  fi
}

judge() {
  local want="$1" pin="$2" rc="$3" out="$4" reason
  [ "$rc" -eq 0 ] || return 1
  if [ "$want" = allow ]; then
    [ -z "$out" ]
    return
  fi
  reason="$(jq -r 'select(.hookSpecificOutput.hookEventName == "PreToolUse" and .hookSpecificOutput.permissionDecision == "deny") | .hookSpecificOutput.permissionDecisionReason' <<<"$out" 2>/dev/null)" || return 1
  [ -n "$reason" ] || return 1
  case "$reason" in *"$pin"*) return 0 ;; esac
  return 1
}

cases() {
  local want="$1" group="$2" pin="$3" lc="${4:-${LC_ALL:-}}" line i=0 n running=0 st
  local lines=()
  while IFS= read -r line; do
    [ -n "$line" ] || continue
    lines[${#lines[@]}]="$line"
  done
  n="${#lines[@]}"
  while [ "$i" -lt "$n" ]; do
    (
      rc=0
      jq -nc --arg c "$(decode "${lines[$i]}")" '{hook_event_name:"PreToolUse",tool_name:"Bash",agent_type:"chief",cwd:"/tmp",tool_input:{command:$c}}' |
        env LC_ALL="$lc" bash "$GUARD" >"$TMP/out/$i.out" 2>/dev/null || rc=$?
      echo "$rc" >"$TMP/out/$i.rc"
    ) &
    running=$((running + 1))
    i=$((i + 1))
    if [ "$running" -ge "$JOBS" ]; then
      wait
      running=0
    fi
  done
  wait
  i=0
  while [ "$i" -lt "$n" ]; do
    st=0
    judge "$want" "$pin" "$(cat "$TMP/out/$i.rc")" "$(cat "$TMP/out/$i.out")" || st=1
    report "$group" "${lines[$i]}" "$st"
    i=$((i + 1))
  done
}

echo "-- the commands the chief card prescribes"
cases allow "card command" "" <<'EOF'
gh api repos/o/app/contents/docs/a.md -H 'Accept: application/vnd.github.raw'
gh api 'repos/o/app/git/trees/main?recursive=1' --jq '.tree[].path'
gh api 'repos/o/app/contents/docs/a.md?ref=main' -H 'Accept: application/vnd.github.raw'
gh api repos/o/app/pulls --paginate --slurp
gh api repos/o/app/commits/HEAD -X GET -q .sha
gh api --method get repos/someone/else/contents/README.md
gh search code -R o/app widget
gh search code -R o/app widget handler --language go --json path,repository --limit 20
gh search issues -R o/app --state open --label question --json number,title --limit 100
gh search issues --repo o/app widget
gh pr list
gh pr list -R o/app --state open --json number,title
gh pr view 5
gh pr view -R o/app 5 --json state,mergedAt --jq .state
gh issue list
gh issue list -R o/app --label ready --state open --json number,title -L 50
gh issue view 12
gh issue view -R o/app 12 --comments
gh issue view -R o/secrets 12 --json body
gh issue create -R o/app --title 'Fix the widget' --body-file @S@/body.md
gh issue create -R o/app --title "Fix (parens) and 'quotes'" --body-file @N@/c.md --label ready
gh issue create -R o/app -t x -F @T@ -l ready,role:design
gh issue create -R o/app --title x --body 'Part of o/app#3'
gh issue comment -R o/app 12 --body-file @S@/body.md
gh issue comment -R o/app 12 --body 'needs the owner'
gh issue edit -R o/app 12 --add-label ready
gh issue edit -R o/app 12 --add-label ready --remove-label question
gh issue edit -R o/app 12 --add-label needs-human --remove-label question
gh issue edit -R o/app 12 --remove-label needs-human --add-label ready
gh issue edit -R o/app 12 --add-label ready,role:design
gh issue edit -R o/app 12 13 --add-label 'good first issue'
gh issue edit -R o/app 12 --title 'New title' --body-file @S@/body.md
git status
git status --porcelain=v2 --branch --short
git log --oneline -5
git log -n 5 --stat --pretty=format:%h --grep=output -- docs
git log -p --follow --since=1.day --author=x --format='%h %s' -- docs/a.md
git show --stat HEAD
git show HEAD:docs/a.md
git diff origin/main...HEAD --stat --name-only
git diff --no-ext-diff --no-textconv --check --cached
git diff --name-only --output-indicator-new=+
git rev-parse --show-toplevel
git rev-parse --abbrev-ref HEAD
git ls-files -o --exclude-standard
git ls-tree -r --name-only HEAD
git describe --tags --always
git shortlog -sn
team-status --json
team-knowledge search 'widget runbook' 3
team-security --detach o/app
team-mechanic build --detach 'a bot that reviews dependency bumps'
team-mechanic repair --detach --recent
EOF

echo "-- every flag in each table"
cases allow "table flag" "" <<'EOF'
gh issue list -R o/app -l ready -s open -L 5 -S widget -a x -A y -m v1 --json number -q .x
gh issue list --label ready --state open --limit 5 --search widget --assignee x --author y --milestone v1 --jq .x
gh pr list -R o/app -l ready -s open -L 5 -S widget -a x -A y -B main -H topic -d --json number -q .x
gh pr list --label ready --state open --limit 5 --search widget --assignee x --author y --base main --head topic --draft
gh pr view 5 -c --json state -q .state
gh search issues -R o/app --label ready --state open -L 5 --sort created --order asc --assignee x --author y --created 2026-01-01 --updated 2026-01-01 --closed 2026-01-01 --match title --language go --milestone v1 --include-prs --json number -q .x widget
gh search code -R o/app --language go --filename a.md --extension md --match path -L 5 --json path -q .x widget
gh issue create --repo o/app --title x --body y --label ready
gh issue comment --repo o/app 12 -b y
gh issue edit --repo o/app 12 -t x -b y -F @S@/b.md
gh api repos/o/app/issues --jq .x --paginate --slurp --header 'Accept: x' --method GET
EOF

echo "-- gh reads these spellings as the same allowed commands"
cases allow "flag spelling" "" <<'EOF'
gh issue create -Ro/app -tx -F@S@/b.md
gh issue create -R=o/app --title=x --body-file=@S@/b.md
gh issue create --repo=o/app -t=x -b=y -l=ready
gh issue create -R o/app --title -l --body x
gh issue create -R o/app --title --web --body-file @S@/b.md
gh issue create -R o/app -t -F -F @S@/b.md
gh issue create -R o/app --title= --body x
gh issue create -R o/app --title x -bF
gh issue comment -R o/app 12 --body --edit-last
gh issue view 12 -cq .title
gh issue view 12 -cq.title
gh issue view 12 -c
gh pr list -d -R o/app
gh issue view -cRo/app 12
gh pr list -dRo/app -L5
gh api repos/o/app/issues -XGET -HAccept:application/json
gh api -X=GET --header='Accept: x' repos/o/app/issues
gh issue list -
EOF

echo "-- a value that looks like a flag does not hide the next word"
cases deny "value then file" "body file must be inside" <<'EOF'
gh issue create -R o/app --title -l --body-file /etc/hosts
gh issue create -R o/app -t -l -F /etc/hosts
gh issue create -R o/app --title --label --body-file @H@/other/f.md
gh issue create -R o/app --body --title --body-file /etc/hosts
gh issue comment -R o/app 1 --body -l --body-file /etc/hosts
gh issue comment -R o/app 1 -b -F -F /etc/hosts
gh issue edit -R o/app 1 --title --add-label --body-file /etc/hosts
EOF
cases deny "value then repo" "may be given once" <<'EOF'
gh issue create -R o/app --title -l -R o/secrets --body x
gh issue create -R o/app --title --label --repo o/secrets
gh issue edit -R o/app 1 --body -l -Ro/engine
EOF
cases deny "value then label" "REVIEWED label" <<'EOF'
gh issue edit -R o/app 1 --title -l --add-label REVIEWED
gh issue edit -R o/app 1 --body --remove-label --add-label reviewed
gh issue create -R o/app --title --add-label -l REVIEWED
EOF

echo "-- every occurrence is checked"
cases deny "second body file" "body file must be inside" <<'EOF'
gh issue create -R o/app --body-file @S@/b.md --body-file /etc/hosts
gh issue create -R o/app --body-file /etc/hosts --body-file @S@/b.md
gh issue create -R o/app -F@S@/b.md -F/etc/hosts
gh issue create -R o/app -F=/etc/hosts
gh issue create -R o/app --body-file=@S@/link.md
gh issue create -R o/app --body-file -
gh issue create -R o/app --body-file b.md
gh issue create -R o/app --body-file=
gh issue comment -R o/app 1 -F=@H@/other/f.md
EOF
cases deny "repo given twice" "may be given once" <<'EOF'
gh issue create -R o/app -R o/app --title x
gh issue create --repo o/app -R o/app --title x
gh issue create --repo=o/app --repo=o/app --title x
gh issue create -Ro/app -R=o/app --title x
gh issue view -R o/app -R o/app 12
gh pr list -R o/app --repo o/app
gh search issues -R o/app -R o/app widget
gh pr list -R o/app -dR o/app
gh issue view -cRo/app -R o/app 12
EOF
cases deny "repo value" "gh -R" <<'EOF'
gh issue create -Ro/secrets --title x
gh issue create -R=o/secrets --title x
gh issue create -R= --title x
gh issue create -R O/Secrets --title x
gh issue create -R o/engine --title x
gh issue create -R someone/else --title x
gh issue create -R 'o/app ' --title x
gh issue create -R o/app/ --title x
gh issue create -R /app --title x
gh issue create -R o/app.GIT --title x
gh issue create -R o/app.git --title x
gh issue create -R github.com/o/app --title x
gh issue create -R o/app,o/web --title x
gh issue create -R o/\xc3\xa4pp --title x
gh issue create -R o/app\xc2\xa0 --title x
gh issue view -R github.com/o/app 12
gh issue list -R https://github.com/o/app
gh pr view -R app 5
gh search code -R=o/secrets widget
EOF
cases deny "repo missing" "needs -R" <<'EOF'
gh issue create --title -R --body o/app
gh issue comment 12 --body -Ro/app
gh issue edit 12 --title --repo=o/app
gh search issues --label -R widget
gh search code --language -Ro/app widget
EOF

echo "-- a flag that is not in the table"
cases deny "flag not in the table" "is not one of the flags" <<'EOF'
gh issue comment -R o/app 12 --edit-last --body x
gh issue comment -R o/app 12 --delete-last --yes
gh issue comment -R o/app 12 --create-if-none --body x
gh issue comment -R o/app 12 --attach @S@/a.png
gh issue comment -R o/app 12 --editor
gh issue comment -R o/app 12 -e
gh issue comment -R o/app 12 -w
gh issue comment -R o/app 12 --title x
gh issue edit -R o/app 12 --add-assignee @copilot
gh issue edit -R o/app 12 --remove-assignee x
gh issue edit -R o/app 12 --milestone x
gh issue edit -R o/app 12 -m x
gh issue edit -R o/app 12 --add-project x
gh issue edit -R o/app 12 --remove-milestone
gh issue edit -R o/app 12 --type x
gh issue edit -R o/app 12 --parent 3
gh issue edit -R o/app 12 --add-sub-issue 4
gh issue edit -R o/app 12 --add-blocked-by 4
gh issue edit -R o/app 12 --label ready
gh issue edit -R o/app 12 -l ready
gh issue create -R o/app --title x --template bug
gh issue create -R o/app --title x -T bug
gh issue create -R o/app --title x --assignee @me
gh issue create -R o/app --title x -a @me
gh issue create -R o/app --title x --project x
gh issue create -R o/app --title x --milestone x
gh issue create -R o/app --title x --recover @S@/b.md
gh issue create -R o/app --title x --parent 1
gh issue create -R o/app --title x --blocking 1
gh issue create -R o/app --title x --web
gh issue create -R o/app --title x --add-label ready
gh issue create -R o/app --title x --help
gh issue create -R o/app --titl x
gh issue create -R o/app --Title x
gh issue create -R o/app --TITLE=x
gh issue create -r o/app --title x
gh issue create -R o/app --title x -bF @S@/b.md -z
gh issue create -R o/app --title x '--bodyfile' @S@/b.md
gh issue create -R o/app --title x --body-file\xc2\xa0@S@/b.md
gh issue create -R o/app --title x --=y
gh issue create -R o/app --title x ---body y
gh issue create -R o/app --title x -=y
gh issue edit -R o/app 12 --add-lab ready
gh issue edit -R o/app 12 --ADD-LABEL ready
gh issue view 12 --web
gh issue view 12 -w
gh issue view 12 -cw
gh issue view 12 --template x
gh issue view 12 -t x
gh issue list --web
gh issue list --template x
gh issue list --app x
gh issue list --mention x
gh pr view 5 --web
gh pr list --web
gh pr list -dw
gh search issues -R o/app --owner o widget
gh search issues -R o/app --owner=o widget
gh search issues -R o/app --web widget
gh search issues -R o/app --visibility private widget
gh search issues -R o/app --template x widget
gh search issues -R o/app -l ready widget
gh search code -R o/app --owner o widget
gh search code -R o/app -w widget
gh search code -R o/app --size 1 widget
gh api repos/o/app/issues --template x
gh api repos/o/app/issues -t x
gh api repos/o/app/issues --cache 1h
gh api repos/o/app/issues --verbose
gh api repos/o/app/issues --include
gh api repos/o/app/issues -i
gh api repos/o/app/issues --silent
gh api repos/o/app/issues --input @S@/b.json
gh api repos/o/app/issues -f a=b
gh api repos/o/app/issues -fa=b
gh api repos/o/app/issues -F a=@/etc/hosts
gh api repos/o/app/issues --field a=b
gh api repos/o/app/issues --raw-field=a=b
gh api repos/o/app/issues --hostname x
gh api repos/o/app/issues -p x
gh api repos/o/app/issues --preview x
gh api repos/o/app/issues --allow-escape-sequences
gh api repos/o/app/issues -R o/app
EOF
cases deny "switch with a value" "is a switch" <<'EOF'
gh issue view 12 --comments=true
gh issue view 12 --comments=
gh issue view 12 -c=true
gh issue view 12 -c=
gh pr list --draft=false
gh api repos/o/app/issues --paginate=true
gh api repos/o/app/issues --slurp=0
gh search issues -R o/app --include-prs=false widget
EOF
cases deny "value flag with no value" "needs a value" <<'EOF'
gh issue create -R o/app --title
gh issue create -R o/app -t
gh issue create --title x -R
gh issue create -R o/app --title x --body-file
gh issue create -R o/app --title x -b
gh issue create -R o/app --title x --label
gh issue edit -R o/app 12 --add-label ready --title
gh issue view 12 -cq
gh api repos/o/app/issues --jq
gh api repos/o/app/issues -X
gh api repos/o/app/issues -H
EOF
cases deny "double dash" "takes no '--'" <<'EOF'
gh issue view -- 12
gh issue list --
gh pr view 5 -- --web
gh issue create -R o/app --title x -- --web
gh api -- repos/o/app/issues
gh api repos/o/app/issues -- -f a=b
EOF

echo "-- labels"
cases deny "REVIEWED label" "REVIEWED label" <<'EOF'
gh issue edit -R o/app 12 --remove-label REVIEWED
gh issue edit -R o/app 12 --remove-label=reviewed
gh issue edit -R o/app 12 --remove-label ready,Reviewed
gh issue edit -R o/app 12 --add-label ready --remove-label rEVIEWED
gh issue edit -R o/app 12 --add-label ready --add-label REVIEWED
gh issue edit -R o/app 12 --add-label REVIEWED --add-label ready
gh issue edit -R o/app 12 --add-label bug,REVIEWED,ready
gh issue create -R o/app --title x -lREVIEWED
gh issue create -R o/app --title x -l=REVIEWED
gh issue create -R o/app --title x -l ready -l Reviewed
gh issue create -R o/app --title x --label=ready,REVIEWED
gh issue list --label REVIEWED
gh pr list -lreviewed
gh search issues -R o/app --label REVIEWED widget
EOF
cases deny "label with a double quote" "double quote" <<'EOF'
gh issue edit -R o/app 12 --add-label '"REVIEWED"'
gh issue edit -R o/app 12 --remove-label 'ready,"Reviewed"'
gh issue create -R o/app --title x -l '"a,b"'
gh issue list --label '"REVIEWED"'
gh pr list -l 'ready,"Reviewed"'
gh search issues -R o/app --label '"REVIEWED"' widget
EOF
cases allow "label names repos use" "" <<'EOF'
gh issue edit -R o/app 12 --add-label kind/bug --remove-label 'help wanted'
gh issue edit -R o/app 12 --add-label 'good  first,C++,P1: urgent'
gh issue create -R o/app --title x -l area/ui
gh issue list -R o/app --label kind/bug
gh pr list -l priority/high
gh search issues -R o/app --label area/ui widget
gh issue list --label '\xf0\x9f\x90\x9b bug'
gh issue list --label r\xc3\xa9ady
gh pr list -l ' ready'
EOF
cases deny "label that is not a plain name" "plain names" <<'EOF'
gh issue edit -R o/app 12 --add-label ' REVIEWED'
gh issue edit -R o/app 12 --add-label 'REVIEWED '
gh issue edit -R o/app 12 --add-label 'ready, REVIEWED'
gh issue edit -R o/app 12 --add-label 'ready ,bug'
gh issue edit -R o/app 12 --add-label ''
gh issue edit -R o/app 12 --add-label=
gh issue edit -R o/app 12 --add-label ready,
gh issue edit -R o/app 12 --add-label ,ready
gh issue edit -R o/app 12 --add-label ready,,bug
gh issue edit -R o/app 12 --add-label REVIEWED\xe2\x80\x8b
gh issue edit -R o/app 12 --add-label \xe2\x80\x8bREVIEWED
gh issue edit -R o/app 12 --add-label \xef\xbc\xb2EVIEWED
gh issue edit -R o/app 12 --add-label 'REVIEWED\xc2\xa0'
gh issue edit -R o/app 12 --add-label REV\xc4\xb0EWED
gh issue edit -R o/app 12 --add-label rev\xc4\xb1ewed
gh issue edit -R o/app 12 --add-label r\xc3\xa9ady
gh issue edit -R o/app 12 --remove-label ' REVIEWED'
gh issue create -R o/app --title x -l' REVIEWED'
EOF

echo "-- arguments"
cases deny "issue create argument" "takes no argument" <<'EOF'
gh issue create -R o/app --title x extra
gh issue create -R o/app --title x ''
gh issue create -R o/app --title x -
gh issue create -R o/app 12
EOF
cases deny "issue number" "takes issue numbers only" <<'EOF'
gh issue comment -R o/app x --body y
gh issue comment -R o/app 12x --body y
gh issue comment -R o/app '' --body y
gh issue comment -R o/app - --body y
gh issue comment -R o/app ' 12' --body y
gh issue comment -R o/app o/secrets/12 --body y
gh issue edit -R o/app 12 o/secrets/13 --title t
gh issue edit -R o/app 1.2 --title t
gh issue edit -R o/app +12 --title t
gh issue edit -R o/app 1 -tF /etc/hosts
gh issue edit -R o/app \xd9\xa1\xd9\xa2 --title t
gh issue edit -R o/app \xef\xbc\x91\xef\xbc\x92 --title t
EOF
cases deny "issue URL" "" <<'EOF'
gh issue comment -R o/app https://github.com/o/engine/issues/1 --body y
gh issue edit -R o/app https://github.com/someone/else/issues/3 --title x
gh issue comment -R o/app 12 --body 'see https://github.com/o/app/pull/3'
EOF
cases deny "search query" "" <<'EOF'
gh search code -R o/app 'repo:o/engine token'
gh search issues -R o/app secret OR is:issue
gh search issues -R o/app 'org:someone widget'
gh search code -R o/app --filename 'user:x'
gh search issues -R o/app --author 'x OR y' widget
EOF

echo "-- gh api"
cases allow "api path of a real file" "" <<'EOF'
gh api 'repos/o/app/contents/src/routes/[slug]/+page.svelte' -H 'Accept: application/vnd.github.raw'
gh api 'repos/o/app/contents/app/(auth)/page.tsx'
gh api 'repos/o/app/contents/pages/[id].tsx?ref=main'
gh api 'repos/o/app/contents/a,b=c;d!e&f$g*h@i~j'
gh api repos/o/app/contents/docs/caf\xc3\xa9.md
gh api repos/o/app/contents/\xef\xbc\x8e\xef\xbc\x8e/a.md
gh api 'repos/o/app/issues?since=2026-01-01T00:00:00Z&labels=a,b&per_page=5'
gh api repos/o/app/issues -H 'accept: application/json'
EOF
cases deny "api endpoint" "gh api takes one" <<'EOF'
gh api 'repos/o/app/contents/a b'
gh api 'repos/o/app/issues?a={owner}'
gh api 'repos/o/app/issues?a=b#c'
gh api repos/o/app/%2e%2e/%2e%2e/user
gh api repos/o/app/contents/%2E%2E/x
gh api repos/o/app/contents/a%2Fb
gh api repos/o/app/contents/a%20b
gh api 'repos/o/app/issues?q=%2e%2e'
gh api 'repos/o/app/issues?q=a%20b'
gh api repos/o/app/../../user
gh api repos/o/app/a..b
gh api 'repos/o/app/issues?x=..'
gh api repos/o/app/./issues
gh api repos/o/app/contents/.
gh api repos/./app/issues
gh api repos/o/app//issues
gh api repos/o/app/issues/
gh api repos//app/issues
gh api repos/o
gh api repos/o/
gh api repos
gh api /repos/o/app/issues
gh api Repos/o/app/issues
gh api user
gh api graphql
gh api 'repos/{owner}/{repo}/issues'
gh api repos/:owner/:repo/issues
gh api 'repos/o/app/issues#x'
gh api 'repos/o/app/a?b?c'
gh api 'repos/o/app/contents/x y'
gh api 'repos/o/app/issues?a=b c'
gh api https://api.github.com/repos/o/app/issues
gh api repos/o/app/issues repos/o/app/pulls
gh api repos/o/app/issues -
gh api --paginate
gh api
EOF
cases deny "api header" "only an Accept header" <<'EOF'
gh api repos/o/app/issues -H 'Authorization: x'
gh api repos/o/app/issues -HAuthorization:x
gh api repos/o/app/issues -H=Authorization:x
gh api repos/o/app/issues --header=X-HTTP-Method-Override:DELETE
gh api repos/o/app/issues -H 'Accept: x' -H 'X-HTTP-Method-Override: DELETE'
gh api repos/o/app/issues -H 'X-HTTP-Method-Override: DELETE' -H 'Accept: x'
gh api repos/o/app/issues -H ' Accept: x'
gh api repos/o/app/issues -H Accept
gh api repos/o/app/issues -H=
EOF
cases deny "api method" "read-only" <<'EOF'
gh api repos/o/app/issues -XPOST
gh api repos/o/app/issues -X=POST
gh api repos/o/app/issues -X=
gh api repos/o/app/issues --method=DELETE
gh api repos/o/app/issues --method PATCH
gh api repos/o/app/issues -X GET -X POST
gh api repos/o/app/issues -X POST -X GET
gh api repos/o/app/issues -XGET --method=PUT
gh api repos/o/app/issues -X 'GET '
gh api repos/o/app/issues -X Get
EOF

echo "-- git"
cases deny "git flag not in the table" "is not one of the read flags" <<'EOF'
git diff --no-index a b
git diff --no-inde a b
git log -Oorder
git log -O order
git log -pOorder
git log -S x
git log -Gx
git log -L1,2:a.md
git log --output=x
git log --ext-diff
git log --textconv
git log --no-walk
git log --pretty x --stat-width=5
git log --format
git log --format=
git log --grep
git log --oneline=x
git log --Oneline
git status -uno
git status --ignored
git ls-files --exclude-from=x
git ls-files -X x
git ls-files --stage
git show --open-files-in-pager
git rev-parse --git-dir
git diff -
git diff -n5x
git diff -5x
git diff --stat\xc2\xa0x
git log --since 1.day --exec=x
EOF
cases deny "git path argument" "no absolute path" <<'EOF'
git diff /etc/hosts /dev/null
git diff a /dev/null
git diff ~/x a
git diff ../a ../b
git diff a/../../b c
git diff ./../x a
git diff ..
git diff a/..
git log -- /etc/hosts
git log -- ../x
git log -- -x
git log -- --output=x
git show HEAD -- docs --stat
EOF
cases allow "git forms that stay allowed" "" <<'EOF'
git log -n5
git log -5 --stat=100 --pretty --date=short
git log a..b
git log --
git log --all --graph --decorate --reverse --no-merges --first-parent --max-count=3
git show -s --format=%H HEAD
git status -s
git rev-parse --short HEAD
git rev-parse --short=7 --verify HEAD
git diff --staged --numstat --shortstat --name-status
git ls-files --others --modified
EOF
cases deny "git verb" "is not allowed" <<'EOF'
git
git -C x log
git --no-pager log
git format-patch HEAD
git grep x
EOF

echo "-- gh verbs and the shell reader are unchanged"
cases deny "gh verb" "is not allowed" <<'EOF'
gh
gh issue
gh issue close -R o/app 1
gh issue new -R o/app --title x
gh issue ls
gh pr edit -R o/app 1 --add-label ready
gh -R o/app issue list
gh issue -R o/app list
gh Issue list
gh label create x -R o/app
EOF
cases deny "shell reader" "" <<'EOF'
GH_REPO=o/secrets gh issue create --title x
gh issue create -R o/app --title x\n--body-file /etc/hosts
gh issue create -R o/app --title x; gh issue create -R o/secrets --title y
gh issue list ;x
gh pr list |cat
git status ;x
gh\xc2\xa0issue list
gh issue\xe3\x80\x80list
gh issue create -R o/app --title x --body-file=~/notes/inbox/c.md
gh issue create -R o/app --title "x
env gh issue list
command gh issue list
EOF
cases deny "quoted flag is still a flag" "body file must be inside" <<'EOF'
gh issue create -R o/app --title x '--body-file' /etc/hosts
gh issue create -R o/app --title x "--body-file=/etc/hosts"
gh issue create -R o/app --title x --body'-file' /etc/hosts
gh issue create -R o/app --title x -'F' /etc/hosts
EOF

if [ -n "$UTF8" ]; then
  echo "-- under the $UTF8 locale"
  cases deny "non-ASCII under a UTF-8 locale" "" "$UTF8" <<'EOF'
gh issue edit -R o/app 12 --add-label r\xc3\xa9ady
gh issue edit -R o/app 12 --add-label \xef\xbc\xb2EVIEWED
gh issue edit -R o/app \xd9\xa1\xd9\xa2 --title t
gh issue create -R o/\xc3\xa4pp --title x
git log --stat\xc2\xa0x
EOF
  cases allow "card command under a UTF-8 locale" "" "$UTF8" <<'EOF'
gh api repos/o/app/contents/docs/caf\xc3\xa9.md
gh issue list --label r\xc3\xa9ady
gh issue create -R o/app --title 'Caf\xc3\xa9 widget' --body-file @S@/body.md
gh issue edit -R o/app 12 --add-label ready --remove-label question
EOF
else
  echo "skip the UTF-8 locale cases: no UTF-8 locale installed"
fi

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

#!/bin/bash
# Feeds PreToolUse JSON to worktree-guard against throwaway repos under a fake $HOME/Github.
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
fail=0
tmp="$(mktemp -d)"
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
G="$HOME/Github"
HOOKDIR="$tmp/hooks"
mkdir -p "$G" "$HOOKDIR" "$tmp/outside"
cp "$REPO/claude/hooks/worktree-guard.sh" "$REPO/claude/hooks/push-guard.py" "$HOOKDIR/"
HOOK="$HOOKDIR/worktree-guard.sh"

git init -q --bare -b main "$tmp/origin.git"
git clone -q "$tmp/origin.git" "$G/app" 2>/dev/null
git -C "$G/app" checkout -q -b main 2>/dev/null || true
echo one > "$G/app/tracked.txt"
git -C "$G/app" add tracked.txt
git -C "$G/app" commit -q -m init
git -C "$G/app" push -q origin main
git -C "$G/app" remote set-head origin main >/dev/null
git -C "$G/app" worktree add -q "$G/app-wt" -b feat >/dev/null 2>&1
git clone -q "$tmp/origin.git" "$G/kb" 2>/dev/null
printf '# direct to main\n%s\n' "$G/kb" > "$HOOKDIR/push-main-allow.txt"
git init -q "$tmp/outside/repo"
echo x > "$tmp/outside/repo/t.txt"
git -C "$tmp/outside/repo" add t.txt

decide() {
  local json=$1
  printf '%s' "$json" | bash "$HOOK" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // empty' 2>/dev/null
}
reason() { printf '%s' "$1" | bash "$HOOK" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecisionReason // empty'; }
expect() {
  local got
  got="$(decide "$3" || true)"
  got="${got:-none}"
  if [ "$got" = "$2" ]; then echo "ok   $1 -> $2"; else echo "FAIL $1 -> $got (want $2)"; fail=1; fi
}
expect_reason() {
  local got
  got="$(reason "$3")"
  case $got in *"$2"*) echo "ok   $1 reason has: $2" ;; *) echo "FAIL $1 reason lacks '$2': $got"; fail=1 ;; esac
}
edit_json() { jq -nc --arg t "$1" --arg f "$2" --arg d "$3" '{tool_name:$t,cwd:$d,tool_input:{file_path:$f}}'; }
bash_json() { jq -nc --arg c "$1" --arg d "$2" '{tool_name:"Bash",cwd:$d,tool_input:{command:$c}}'; }
agent_json() { jq -nc --arg i "$2" --arg d "$1" '{tool_name:"Agent",cwd:$d,tool_input:({prompt:"x"} + (if $i == "" then {} else {isolation:$i} end))}'; }

echo "-- edit and write"
echo two > "$G/app/untracked.txt"
expect "edit tracked file in primary" ask "$(edit_json Edit "$G/app/tracked.txt" "$G/app")"
expect_reason "edit tracked file in primary" 'git -C '"$(cd "$G/app" && pwd -P)"' worktree add' "$(edit_json Edit "$G/app/tracked.txt" "$G/app")"
expect "write tracked file in primary" ask "$(edit_json Write "$G/app/tracked.txt" "$G/app")"
expect "multiedit tracked file in primary" ask "$(edit_json MultiEdit "$G/app/tracked.txt" "$G/app")"
expect "relative path resolves against cwd" ask "$(edit_json Edit tracked.txt "$G/app")"
expect "untracked file in primary" none "$(edit_json Write "$G/app/untracked.txt" "$G/app")"
expect "new file in primary" none "$(edit_json Write "$G/app/new.txt" "$G/app")"
expect "new file in missing dir" none "$(edit_json Write "$G/app/no/such/new.txt" "$G/app")"
expect "tracked file in linked worktree" none "$(edit_json Edit "$G/app-wt/tracked.txt" "$G/app-wt")"
expect "tracked file in allowlisted repo" none "$(edit_json Edit "$G/kb/README.md" "$G/kb")"
echo kb > "$G/kb/README.md"; git -C "$G/kb" add README.md
expect "tracked file in allowlisted repo (exists)" none "$(edit_json Edit "$G/kb/README.md" "$G/kb")"
expect "tracked file outside Github root" none "$(edit_json Edit "$tmp/outside/repo/t.txt" "$tmp/outside/repo")"
expect "file outside any repo" none "$(edit_json Write "$tmp/outside/plain.txt" "$tmp/outside")"
expect "other tool" none "$(jq -nc --arg d "$G/app" '{tool_name:"Read",cwd:$d,tool_input:{file_path:"x"}}')"
expect "garbage input" none "not json"

echo "-- bash"
b() { bash_json "$1" "${2:-$G/app}"; }
expect "clean tree: stash" none "$(b 'git stash')"
expect "clean tree: checkout" none "$(b 'git checkout -b x')"
echo dirty >> "$G/app/tracked.txt"
expect "dirty: stash" ask "$(b 'git stash')"
expect_reason "dirty: stash" 'worktree add' "$(b 'git stash')"
expect "dirty: stash push -u" ask "$(b 'git stash push -u')"
expect "dirty: stash pop" ask "$(b 'git stash pop')"
expect "dirty: checkout" ask "$(b 'git checkout main')"
expect "dirty: switch" ask "$(b 'git switch -c x')"
expect "dirty: reset" ask "$(b 'git reset --hard')"
expect "dirty: restore" ask "$(b 'git restore tracked.txt')"
expect "dirty: commit" ask "$(b 'git commit -am x')"
expect "dirty: after &&" ask "$(b 'git add -A && git commit -m x')"
expect "dirty: env prefix" ask "$(b 'FOO=1 git commit -m x')"
expect "dirty: git -c flag" ask "$(b 'git -c user.name=x commit -m x')"
expect "dirty: -C into primary from elsewhere" ask "$(b "git -C $G/app stash" "$tmp/outside")"
expect "dirty: -C into worktree from primary" none "$(b "git -C $G/app-wt stash")"
expect "dirty: status" none "$(b 'git status')"
expect "dirty: log" none "$(b 'git log --oneline')"
expect "dirty: diff" none "$(b 'git diff')"
expect "dirty: fetch" none "$(b 'git fetch')"
expect "dirty: show" none "$(b 'git show HEAD')"
expect "dirty: stash list" none "$(b 'git stash list')"
expect "dirty: stash show" none "$(b 'git stash show -p')"
expect "dirty: worktree add" none "$(b 'git worktree add ../x -b y')"
expect "dirty: worktree list" none "$(b 'git worktree list')"
expect "dirty: non-git command" none "$(b 'echo git commit')"
expect "dirty: heredoc text" none "$(b $'cat > n.md <<EOF\ngit commit later\nEOF')"
expect "dirty: in linked worktree" none "$(b 'git stash' "$G/app-wt")"
expect "dirty: outside root" none "$(b 'git stash' "$tmp/outside/repo")"
echo dirty >> "$G/kb/README.md"
git -C "$G/kb" commit -q -m kb; echo more >> "$G/kb/README.md"
expect "dirty: allowlisted repo" none "$(b 'git commit -am x' "$G/kb")"
git -C "$G/app" checkout -q -- tracked.txt
expect "clean again: commit" none "$(b 'git commit -am x')"
echo "?" > "$G/app/untracked-only.txt"
expect "only untracked files: reset" none "$(b 'git reset --hard')"

echo "-- agent"
expect "no isolation" none "$(agent_json "$G/app" '')"
expect "isolation other than worktree" none "$(agent_json "$G/app" remote)"
expect "current and up to date" none "$(agent_json "$G/app" worktree)"
expect "from a linked worktree" none "$(agent_json "$G/app-wt" worktree)"
expect "outside root" none "$(agent_json "$tmp/outside" worktree)"
expect "allowlisted repo" none "$(agent_json "$G/kb" worktree)"
git clone -q "$tmp/origin.git" "$tmp/pusher" 2>/dev/null
echo new > "$tmp/pusher/new.txt"; git -C "$tmp/pusher" add new.txt; git -C "$tmp/pusher" commit -q -m ahead; git -C "$tmp/pusher" push -q origin main
expect "behind origin" deny "$(agent_json "$G/app" worktree)"
expect_reason "behind origin" "git -C $(cd "$G/app" && pwd -P) pull --ff-only" "$(agent_json "$G/app" worktree)"
expect "behind origin, no isolation" none "$(agent_json "$G/app" '')"
git -C "$G/app" pull -q --ff-only
expect "caught up after pull" none "$(agent_json "$G/app" worktree)"
git -C "$G/app" switch -q -c topic
expect "off the default branch" deny "$(agent_json "$G/app" worktree)"
expect_reason "off the default branch" "switch main" "$(agent_json "$G/app" worktree)"
git -C "$G/app" switch -q main
git -C "$G/app" remote set-url origin "$tmp/missing.git"
git -C "$G/app" update-ref -d refs/remotes/origin/HEAD
expect "fetch fails, default from origin/main" none "$(agent_json "$G/app" worktree)"
git -C "$G/app" remote remove origin
expect "no origin at all" none "$(agent_json "$G/app" worktree)"

rm -rf "$tmp"
exit $fail

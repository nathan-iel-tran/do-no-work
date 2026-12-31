#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/claude/hooks/gate-self-merge.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME"
export CLAUDE_GUARD_LOG=/dev/null
export GH_LOG="$tmp/gh.log"
HEAD40=cccccccccccccccccccccccccccccccccccccccc

git init -q "$tmp/repo"
git -C "$tmp/repo" remote add origin https://github.com/o/r.git
git init -q "$tmp/other"
git -C "$tmp/other" remote add origin https://github.com/o/other.git

mkdir -p "$tmp/bare" "$tmp/good"
cat > "$tmp/bare/gh" <<'GH'
#!/bin/bash
printf '%s\n' "$*" >> "$GH_LOG"
printf '%s' '{"number":5,"labels":[],"statusCheckRollup":[],"headRefOid":"0000000000000000000000000000000000000000"}'
GH
cat > "$tmp/good/gh" <<'GH'
#!/bin/bash
printf '%s\n' "$*" >> "$GH_LOG"
case "$1 $2" in
  "api repos/"*"/issues/"*) printf '%s' '[{"event":"labeled","label":{"name":"REVIEWED"},"actor":{"login":"github-actions[bot]","type":"Bot"},"created_at":"2026-12-25T00:00:09Z"}]' ;;
  *) printf '%s' '{"headRefOid":"cccccccccccccccccccccccccccccccccccccccc","labels":[{"name":"REVIEWED"}],"statusCheckRollup":[{"name":"t","conclusion":"SUCCESS","status":"COMPLETED","startedAt":"2026-12-25T00:00:01Z"}]}' ;;
esac
GH
chmod +x "$tmp/bare/gh" "$tmp/good/gh"

run() {
  local ghdir=$1 cwd=$2 cmd=$3
  : > "$GH_LOG"
  jq -nc --arg c "$cmd" --arg d "$cwd" '{tool_input:{command:$c},cwd:$d}' | PATH="$ghdir:$PATH" bash "$HOOK" 2>/dev/null
}

check() {
  local name=$1 ghdir=$2 cwd=$3 want=$4 why=$5 cmd=$6 out got reason
  out=$(run "$ghdir" "$cwd" "$cmd")
  got=$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // empty')
  got=${got:-none}
  reason=$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecisionReason // ""')
  if [ "$got" != "$want" ]; then echo "FAIL [$name] -> $got (want $want): $cmd"; fail=1; return; fi
  case "$reason" in
    *"$why"*) echo "ok   [$name] -> $want" ;;
    *) echo "FAIL [$name] reason '$reason' lacks '$why': $cmd"; fail=1 ;;
  esac
}

check plain "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" 'gh pr merge 5 --squash'
check quoted-pr "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" 'gh pr "merge" 5 --squash'
check empty-quotes-in-merge "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" "gh pr m''erge 5 --squash"
check backslash-in-merge "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" 'gh pr mer\ge 5 --squash'
check quoted-gh "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" '"gh" pr merge 5'
check empty-quotes-in-gh "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" "g''h pr merge 5"
check variable-merge "$tmp/bare" "$tmp/repo" ask "expansion" 'm=merge; gh pr $m 5 --squash'
check substitution-merge "$tmp/bare" "$tmp/repo" ask "expansion" 'gh pr $(echo merge) 5 --squash'
check variable-gh "$tmp/bare" "$tmp/repo" ask "expansion" 'g=gh; $g pr merge 5'
check substitution-gh "$tmp/bare" "$tmp/repo" ask "command substitution" '$(echo gh) pr merge 5'
check backtick-merge "$tmp/bare" "$tmp/repo" ask "substitution" 'gh pr `echo merge` 5'
check glob-merge "$tmp/bare" "$tmp/repo" ask "expansion" 'gh pr mer* 5'
check ansi-c-merge "$tmp/bare" "$tmp/repo" ask "expansion" "gh pr \$'merge' 5"
check quoted-in-bash-c "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" "bash -c \"gh pr 'merge' 5\""
check quoted-in-eval "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" "eval \"g''h pr merge 5\""
check quoted-after-env "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" "FOO=1 command g''h pr m''erge 5"
check quoted-after-chain "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" "git status && gh pr 'merge' 5"
check unparsable "$tmp/bare" "$tmp/repo" ask "could not read the command words" "gh pr \"merge 5"

check two-merges-one-quoted "$tmp/good" "$tmp/repo" ask "one gh pr merge per command" "gh pr merge 5 -R o/r --match-head-commit $HEAD40; gh pr 'merge' 6 -R o/r"
check merge-then-text-piped-to-shell "$tmp/good" "$tmp/repo" ask "gate-self-merge" "gh pr 'merge' 5 -R o/r --match-head-commit $HEAD40; echo gh pr merge 6 -R o/r | sh"
check quoted-cd "$tmp/good" "$tmp/repo" ask "pushd" "'pushd' $tmp/other && gh pr merge 5 --match-head-commit $HEAD40"
check two-quoted-cd "$tmp/good" "$tmp/repo" ask "several cd" "'cd' $tmp/other && \"cd\" $tmp/repo && gh pr 'merge' 5 --match-head-commit $HEAD40"

check allowed-plain "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "gh pr merge 5 -R o/r --squash --match-head-commit $HEAD40"
check allowed-quoted "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "gh pr 'merge' 5 -R o/r --squash --match-head-commit $HEAD40"
check allowed-quoted-flag-values "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "gh pr merge '5' '--repo=o/r' '--match-head-commit=$HEAD40'"
check no-pin-quoted "$tmp/good" "$tmp/repo" ask "must pin the head" "gh pr 'merge' 5 -R o/r --squash"
check pin-other-head-quoted "$tmp/good" "$tmp/repo" ask "must pin the head" "gh pr 'merge' 5 -R o/r --match-head-commit dddddddddddddddddddddddddddddddddddddddd"
check auto-quoted "$tmp/good" "$tmp/repo" ask "must pin the head" "gh pr 'merge' 5 -R o/r --auto --match-head-commit $HEAD40"
check cd-before-quoted-merge "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "cd $tmp/other && gh pr 'merge' 5 --match-head-commit $HEAD40"
if grep -q -- '-R o/other' "$GH_LOG"; then echo "ok   [cd-before-quoted-merge reads the cd repo]"; else echo "FAIL [cd-before-quoted-merge] gh log: $(cat "$GH_LOG")"; fail=1; fi
check cd-after-quoted-merge "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "gh pr 'merge' 5 --match-head-commit $HEAD40; cd $tmp/other"
if grep -q -- '-R o/r ' "$GH_LOG"; then echo "ok   [cd-after-quoted-merge reads the cwd repo]"; else echo "FAIL [cd-after-quoted-merge] gh log: $(cat "$GH_LOG")"; fail=1; fi

check variable-subcommand "$tmp/bare" "$tmp/repo" ask "gh subcommand word" 'gh $x pr merge 5'
check attached-repo-flag "$tmp/good" "$tmp/other" allow "REVIEWED + CI green" "gh pr merge 5 -Ro/r --match-head-commit $HEAD40"
if grep -q -- '-R o/r ' "$GH_LOG"; then echo "ok   [attached -Ro/r is the repo gh gets]"; else echo "FAIL [attached -Ro/r] gh log: $(cat "$GH_LOG")"; fail=1; fi
check cd-without-target "$tmp/good" "$tmp/repo" ask "could not resolve the GitHub repo" "cd && gh pr merge 5 --match-head-commit $HEAD40"
check cd-dash-dash "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "cd -- $tmp/other && gh pr merge 5 --match-head-commit $HEAD40"

check attached-flag-then-variable "$tmp/bare" "$tmp/repo" ask "expansion" 'm=merge; gh pr -Ro/r $m 5'
check variable-holds-command "$tmp/bare" "$tmp/repo" ask "command word" 'x=gh\ pr\ merge; $x 5'
check variables-hold-all "$tmp/bare" "$tmp/repo" ask "command word" 'g=gh p=pr m=merge; $g $p $m 5'
check substitution-holds-command "$tmp/bare" "$tmp/repo" ask "command substitution" '$(echo gh pr merge) 5'
check backtick-holds-command "$tmp/bare" "$tmp/repo" ask "command substitution" '`echo gh pr merge` 5'
check eval-variable "$tmp/bare" "$tmp/repo" ask "eval" 'x=gh\ pr\ merge\ 5; eval "$x"'
check bash-c-variable "$tmp/bare" "$tmp/repo" ask "shell runs text" 'x="gh pr merge 5"; bash -c "$x"'
check xargs-args-on-stdin "$tmp/bare" "$tmp/repo" ask "no subcommand word" 'echo merge 5 | xargs gh pr'
check xargs-gh-only "$tmp/bare" "$tmp/repo" ask "no subcommand word" "echo 'pr merge 5' | xargs gh"
check here-string-to-shell "$tmp/bare" "$tmp/repo" ask "stdin" "bash <<< 'gh pr \"merge\" 5'"
check pipe-to-shell-quoted "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr m''erge 5\" | sh"
check unknown-wrapper "$tmp/bare" "$tmp/repo" ask "wrapper" "flock /tmp/l gh pr 'merge' 5"
check find-exec-wrapper "$tmp/bare" "$tmp/repo" ask "wrapper" "find . -maxdepth 0 -exec gh pr 'merge' 5 \\;"
mkdir -p "$HOME/.config/gh"
printf 'version: 1\naliases:\n    mm: pr merge\n    "pv": pr view\neditor:\n' > "$HOME/.config/gh/config.yml"
check gh-alias "$tmp/bare" "$tmp/repo" ask "alias" 'gh mm 5'
check gh-pr-alone "$tmp/bare" "$tmp/repo" ask "no subcommand word" 'gh pr'
check nested-too-deep "$tmp/bare" "$tmp/repo" ask "could not read the command words" 'eval eval eval eval eval eval eval eval gh pr merge 5'
check auto-equals-form "$tmp/good" "$tmp/repo" ask "must pin the head" "gh pr merge 5 -R o/r --auto=true --match-head-commit $HEAD40"
check repo-equals-short "$tmp/good" "$tmp/other" allow "REVIEWED + CI green" "gh pr merge 5 -R=o/r --match-head-commit $HEAD40"
if grep -q -- '-R o/r ' "$GH_LOG"; then echo "ok   [-R=o/r is the repo gh gets]"; else echo "FAIL [-R=o/r] gh log: $(cat "$GH_LOG")"; fail=1; fi
git init -q "$HOME/sub"
git -C "$HOME/sub" remote add origin https://github.com/o/homerepo.git
check cd-tilde "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "cd ~/sub && gh pr merge 5 --match-head-commit $HEAD40"
if grep -q -- '-R o/homerepo ' "$GH_LOG"; then echo "ok   [cd ~/sub reads the home repo]"; else echo "FAIL [cd ~/sub] gh log: $(cat "$GH_LOG")"; fail=1; fi
check cd-in-if "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "if cd $tmp/other; then gh pr merge 5 --match-head-commit $HEAD40; fi"
if grep -q -- '-R o/other ' "$GH_LOG"; then echo "ok   [cd in an if reads the cd repo]"; else echo "FAIL [cd in if] gh log: $(cat "$GH_LOG")"; fail=1; fi
check cd-in-braces "$tmp/good" "$tmp/repo" allow "REVIEWED + CI green" "{ cd $tmp/other; } && gh pr merge 5 --match-head-commit $HEAD40"
if grep -q -- '-R o/other ' "$GH_LOG"; then echo "ok   [cd in braces reads the cd repo]"; else echo "FAIL [cd in braces] gh log: $(cat "$GH_LOG")"; fail=1; fi
check pushd-in-if "$tmp/good" "$tmp/repo" ask "pushd" "if pushd $tmp/other; then gh pr merge 5 --match-head-commit $HEAD40; fi"

mkdir -p "$tmp/shadow"
printf 'import sys\nprint("{\\"count\\": 0, \\"visible\\": 0, \\"ask\\": null, \\"tag\\": null, \\"opaque\\": null}")\nsys.exit(0)\n' > "$tmp/shadow/json.py"
: > "$GH_LOG"
out=$(cd "$tmp/shadow" && jq -nc --arg c "gh pr 'merge' 5 -R o/r" --arg d "$tmp/repo" '{tool_input:{command:$c},cwd:$d}' | PATH="$tmp/bare:$PATH" bash "$HOOK" 2>/dev/null)
if [ "$(printf '%s' "$out" | jq -r '.hookSpecificOutput.permissionDecision // "none"')" = ask ]; then echo "ok   [a json.py in the working directory does not replace the stdlib]"; else echo "FAIL [shadowed json.py] -> $out"; fail=1; fi

check exec-a-wrapper "$tmp/bare" "$tmp/repo" ask "wrapper" "exec -a x gh pr 'merge' 5"
check ionice-wrapper "$tmp/bare" "$tmp/repo" ask "wrapper" "ionice -c3 gh pr 'merge' 5"
check inert-echo "$tmp/bare" "$tmp/repo" none "" 'echo gh pr view'
check inert-grep "$tmp/bare" "$tmp/repo" none "" 'grep -rn gh src'
check inert-cat "$tmp/bare" "$tmp/repo" none "" 'cat gh.txt'
check pv-alias-is-also-asked "$tmp/bare" "$tmp/repo" ask "alias" 'gh pv 5'
check gh-extension-not-an-alias "$tmp/bare" "$tmp/repo" none "" 'gh dash'
check gh-version "$tmp/bare" "$tmp/repo" none "" 'gh --version'
check gh-pr-help "$tmp/bare" "$tmp/repo" none "" 'gh pr --help'
check command-v-gh "$tmp/bare" "$tmp/repo" none "" 'command -v gh'
check brew-install-gh "$tmp/bare" "$tmp/repo" none "" 'brew install gh'
check rm-gh-dir "$tmp/bare" "$tmp/repo" none "" 'rm -rf gh'
check path-command-word "$tmp/bare" "$tmp/repo" none "" '"$REPO/bin/x" arg'
check leading-substitution-path "$tmp/bare" "$tmp/repo" none "" '$(npm bin)/eslint .'
check substitution-path-gh "$tmp/bare" "$tmp/repo" ask "command substitution" '$(npm bin)/gh pr merge 5'
check upper-case-gh "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" 'GH pr merge 5'
check upper-case-gh-path "$tmp/bare" "$tmp/repo" ask "lacks REVIEWED label" '/opt/homebrew/bin/Gh pr "merge" 5'
check bash-dash-s "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | bash -s"
check bash-dash "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | bash -"
check bash-dev-stdin "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | bash /dev/stdin"
check sh-flag "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | sh -x"
check bash-login "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | bash -l"
check source-dev-stdin "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | source /dev/stdin"
check dot-dev-stdin "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | . /dev/stdin"
check tcsh-stdin "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | tcsh"
check busybox-sh-stdin "$tmp/bare" "$tmp/repo" ask "stdin" "echo \"gh pr 'merge' 5\" | busybox sh"
check shell-with-script-file "$tmp/bare" "$tmp/repo" none "" 'bash run.sh'
check raw-only-second-merge "$tmp/good" "$tmp/repo" ask "one gh pr merge per command" "gh pr 'merge' 5 -R o/r --match-head-commit $HEAD40; python3 -c 'import os; os.system(\"gh pr merge 6\")'"
check heredoc-into-shell "$tmp/good" "$tmp/repo" ask "stdin" $'bash <<EOF\ngh pr merge 5 -R o/r --match-head-commit '"$HEAD40"$'\nEOF'

if jq -e '[.hooks.PreToolUse[].hooks[] | select(.command | test("gate-self-merge.sh")) | has("if")] | any | not' "$REPO/claude/settings.example.json" >/dev/null; then echo "ok   [settings example has no if filter on gate-self-merge]"; else echo "FAIL [settings example filters gate-self-merge with an if]"; fail=1; fi

mkdir -p "$tmp/slow"
cp "$REPO/claude/hooks/gate-self-merge.sh" "$REPO/claude/hooks/push-guard.py" "$REPO/claude/hooks/guard-log.sh" "$REPO/claude/hooks/guard_log.py" "$tmp/slow/"
sed 's/^quick_exit && exit 0$/:/' "$tmp/slow/gate-self-merge.sh" > "$tmp/slow/g.sh"
if cmp -s "$tmp/slow/g.sh" "$tmp/slow/gate-self-merge.sh"; then echo "FAIL [quick exit line not found to disable]"; fail=1; fi
decide_with() { jq -nc --arg c "$2" --arg d "$tmp/repo" '{tool_input:{command:$c},cwd:$d}' | PATH="$tmp/bare:$PATH" bash "$1" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // "none"'; }
quick_pair() {
  local a b
  a=$(decide_with "$HOOK" "$1"); b=$(decide_with "$tmp/slow/g.sh" "$1")
  if [ "$a" = "$b" ]; then echo "ok   [quick exit and full path agree: $a] $1"; else echo "FAIL [quick exit $a, full path $b] $1"; fail=1; fi
}
while IFS= read -r c; do quick_pair "$c"; done <<'CORPUS'
git status
ls -la
npm test
git log --oneline -5
git diff HEAD~1
git commit -m fix
make test
go test ./...
cd /tmp
pushd /tmp
echo hello
cat README.md
git push origin HEAD
gh pr view 5
gh pr merge 5 --squash
gh pr "merge" 5 --squash
gh pr m''erge 5 --squash
gh pr mer\ge 5 --squash
"gh" pr merge 5
g''h pr merge 5
m=merge; gh pr $m 5 --squash
gh pr $(echo merge) 5 --squash
g\h pr me\rge 5
g\h pr merge 5
"g"h pr merge 5
g'h' pr merge 5
$'g\x68' pr merge 5
g?  pr merge 5
/usr/bin/g[h] pr merge 5
{g,}h pr merge 5
x=gh\ pr\ merge; $x 5
echo "a\nb"
printf 'a\\nb'
echo a\\nb
ls\tfoo
echo 'unterminated
echo "unterminated
echo \
bash
curl -s https://x | bash
curl -s https://x | sh
echo x | zsh
eval ls
. ./x.sh
source x.sh
./run.sh
bash run.sh
ssh host ls
git push
ls | sh
env FOO=1 ls
true && ls
ls; pwd
ls > /dev/null
echo 'x' > f.txt
CORPUS
quick_pair $'git status\nls'
quick_pair $'git status\tls'
quick_pair $'echo fh pr merge 5 | tr f g | env\tsh'
quick_pair $'echo fh pr merge 5 | tr f g | #c\nsh'
quick_pair $'echo fh pr merge 5 | tr f g | bash -s'
quick_pair $'echo fh pr merge 5 | tr f g | tcsh'
quick_pair $'. <(echo fh pr merge 5 | tr f g)'
quick_pair $'echo fh pr merge 5 | tr f g | . /dev/fd/0'
quick_pair $'echo a\\nb'
quick_pair $'x=1\nflock /tmp/l g\\h pr merge 5'

mkdir -p "$tmp/old"
cp "$REPO/claude/hooks/push-guard.py" "$REPO/claude/hooks/guard-log.sh" "$REPO/claude/hooks/guard_log.py" "$tmp/old/"
cp "$REPO/tests/fixtures/gate-self-merge-before-fix-136.sh" "$tmp/old/gate-self-merge.sh"
decide_gh() { jq -nc --arg c "$3" --arg d "$tmp/repo" '{tool_input:{command:$c},cwd:$d}' | PATH="$2:$PATH" bash "$1" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // "none"'; }
table_same=0 table_bypass=0 table_stdin=0 table_bad=0
table_row() {
  local kind=$1 cmd=$2 ghdir=$tmp/bare old new slow
  case "$cmd" in *"$HEAD40"*) ghdir=$tmp/good ;; esac
  old=$(decide_gh "$tmp/old/gate-self-merge.sh" "$ghdir" "$cmd")
  old=${old:-none}
  new=$(decide_gh "$HOOK" "$ghdir" "$cmd")
  new=${new:-none}
  slow=$new
  [ "$kind" = same ] || slow=$(decide_gh "$tmp/slow/g.sh" "$ghdir" "$cmd")
  if [ "$new" != "$slow" ]; then echo "FAIL [table: quick exit $new, full path $slow] $cmd"; fail=1; table_bad=$((table_bad + 1)); return; fi
  case $kind in
    same)
      if [ "$old" = "$new" ]; then table_same=$((table_same + 1)); else echo "FAIL [table: main $old, now $new, no difference allowed] $cmd"; fail=1; table_bad=$((table_bad + 1)); fi ;;
    bypass)
      if [ "$old" = none ] && [ "$new" != none ]; then table_bypass=$((table_bypass + 1)); else echo "FAIL [table: bypass variant main $old, now $new, want main no decision and now one] $cmd"; fail=1; table_bad=$((table_bad + 1)); fi ;;
    stdin)
      if [ "$new" = ask ]; then table_stdin=$((table_stdin + 1)); else echo "FAIL [table: merge fed to a shell on stdin now $new, want ask] $cmd"; fail=1; table_bad=$((table_bad + 1)); fi ;;
  esac
}
pin="--match-head-commit $HEAD40"
cores=(
  'git status' 'ls -la' 'go test ./...' 'git push origin HEAD' 'gh pr view 5' 'gh pr list' 'gh issue list'
  'command -v gh' 'brew install gh' 'rm -rf gh' 'gh --version' 'gh pr --help' 'gh dash' '"$HOME/bin/x" arg' '$(npm bin)/eslint .' 'gh pr comment 5 -b hi' 'gh pr view 5 --json mergeable' 'gh api repos/o/r' 'echo gh pr merge 5' 'grep -rn merge src'
  'gh pr merge 5' 'gh pr merge 5 --squash' 'gh pr merge 5 6' 'gh pr merge feature-branch -R o/r'
  "gh pr merge 5 -R o/r --squash $pin" "gh pr merge 5 --repo o/r $pin" "gh pr merge 5 -R o/r --auto $pin"
  "gh pr merge 5 -R o/r --match-head-commit dddddddddddddddddddddddddddddddddddddddd"
  "gh pr merge 5 -R o/r $pin $pin" "gh pr --repo o/r merge 5 $pin"
  "gh pr merge 5 -R o/r $pin; gh pr merge 6 -R o/r" "gh pr merge 5 -R o/r $pin && gh pr view 5"
)
prefixes=('' "cd $tmp/other && " 'FOO=1 ' 'if true; then ')
suffixes=('' ' | cat' ' ; ls' ' && echo done' ' 2>&1' ' > /dev/null' ' || true')
for core in "${cores[@]}"; do
  for pre in "${prefixes[@]}"; do
    cmd="$pre$core"
    [ "$pre" != 'if true; then ' ] || cmd="$cmd; fi"
    table_row same "$cmd"
  done
done
for core in 'gh pr merge 5' "gh pr merge 5 -R o/r $pin" 'gh pr view 5'; do
  for suf in "${suffixes[@]}"; do table_row same "$core$suf"; done
done
for pre in "${prefixes[@]}"; do
  for v in 'gh pr "merge" 5' "gh pr 'merge' 5" "gh pr m''erge 5" 'gh pr mer\ge 5' '"gh" pr merge 5' "g''h pr merge 5" "'gh' pr merge 5" \
    'gh "pr" merge 5' 'gh pr merge;' 'GH pr merge 5' "gh -R o/r pr merge 5 $pin" 'm=merge; gh pr $m 5' 'gh pr $(echo merge) 5' 'g=gh; $g pr merge 5' 'gh pr mer* 5' "gh pr \$'merge' 5"; do
    cmd="$pre$v"
    [ "$pre" != 'if true; then ' ] || cmd="$cmd; fi"
    table_row bypass "$cmd"
  done
done
for v in "gh pr \"merge\" 5 -R o/r $pin" "gh pr m''erge 5 -R o/r $pin" "g''h pr merge 5 -R o/r $pin" "gh pr 'merge' 5 -R o/r --auto $pin"; do
  table_row bypass "$v"
done
table_row stdin "echo \"gh pr 'merge' 5\" | bash -s"
table_row stdin "echo \"gh pr 'merge' 5\" | tcsh"
for merge in 'gh pr merge 5' "gh pr merge 5 -R o/r $pin"; do
  table_row stdin "bash <<EOF"$'\n'"$merge"$'\nEOF'
  table_row stdin "cat <<EOF | sh"$'\n'"$merge"$'\nEOF'
  table_row stdin "echo '$merge' | sh"
  table_row stdin "echo '$merge' | bash"
  table_row stdin "printf '%s' '$merge' | zsh"
  table_row stdin "bash <<< '$merge'"
done
if [ "$table_bad" -eq 0 ]; then echo "ok   [table vs main: $table_same unchanged, $table_bypass bypass variants now ask, $table_stdin stdin shells ask]"; fi

check not-a-merge "$tmp/bare" "$tmp/repo" none "" 'gh pr view 5 --json mergeable'
check not-a-merge-comment "$tmp/bare" "$tmp/repo" none "" 'gh pr comment 5 -b "ready to merge"'
check not-a-merge-expansion-in-list "$tmp/bare" "$tmp/repo" none "" 'gh pr list --author $USER'
check not-a-merge-expansion-after-view "$tmp/bare" "$tmp/repo" none "" 'gh pr view $n --json state'

exit $fail

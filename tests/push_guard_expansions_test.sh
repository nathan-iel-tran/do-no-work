#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOKS="$REPO/claude/hooks"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export CLAUDE_GUARD_LOG=/dev/null
export GIT_CONFIG_GLOBAL="$tmp/gitconfig" GIT_CONFIG_NOSYSTEM=1
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@t GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@t
mkdir -p "$HOME/.claude"
printf '[init]\n\tdefaultBranch = main\n[alias]\n\tpm = push b HEAD:main\n' > "$GIT_CONFIG_GLOBAL"

git init -q --bare "$tmp/b.git"
git init -q "$tmp/feat"
git -C "$tmp/feat" commit -q --allow-empty -m one
git -C "$tmp/feat" remote add b "$tmp/b.git"
git -C "$tmp/feat" push -q b main
git -C "$tmp/feat" switch -q -c feature
git -C "$tmp/feat" branch -q --set-upstream-to=b/main
git init -q "$tmp/onmain"
git -C "$tmp/onmain" commit -q --allow-empty -m one
git -C "$tmp/onmain" remote add b "$tmp/b.git"
git -C "$tmp/onmain" fetch -q b
git -C "$tmp/onmain" branch -q --set-upstream-to=b/main

decision() {
  local out
  out=$(jq -nc --arg c "$1" --arg d "$2" '{tool_input:{command:$c},cwd:$d}' | bash "$HOOKS/autonomy-gate.sh" 2>/dev/null | jq -r '.hookSpecificOutput.permissionDecision // empty')
  echo "${out:-none}"
}
case_() {
  local want=$1 name=$2 cmd=$3 dir=${4:-$tmp/feat} got
  got=$(decision "$cmd" "$dir")
  if [ "$got" = "$want" ]; then echo "ok   [$name] $got"; else echo "FAIL [$name] got $got, want $want: $cmd"; fail=1; fi
}
deny() { case_ deny "$@"; }
ask() { case_ ask "$@"; }
none() { case_ none "$@"; }

echo full > "$HOME/.claude/autonomy-level"

echo "-- expansion in the git or gh subcommand word"
ask var-in-subcommand 'a=pu; git ${a}sh origin HEAD:main'
ask substitution-in-subcommand 'git $(printf pu)sh origin HEAD:main'
ask backtick-in-subcommand 'git `printf pu`sh origin HEAD:main'
ask backtick-after-prefix 'git pu`printf sh` origin HEAD:main'
ask var-as-global-option 'git $opts push origin HEAD:main'
ask brace-in-subcommand 'git pu{s,}h origin HEAD:main'
ask gh-var-verb 'gh pr $m 5'
ask gh-substitution-noun 'gh $(echo pr) merge 5'
ask gh-backtick-verb 'gh pr `echo merge` 5'
none git-var-in-argument 'git log --format=%H $(git rev-parse HEAD)'
none git-var-in-message 'git commit --allow-empty -m "$MSG"'
none gh-var-in-argument 'gh pr view $(git rev-parse --abbrev-ref HEAD)'
none gh-substitution-in-argument 'gh pr view $(gh pr list -q .[0].number)'
none gh-backtick-in-argument 'gh pr view `gh pr list -q .[0].number`'
none gh-repo-substitution-view 'gh pr view 5 -R `pwd`'
none git-backtick-in-argument 'git log `git merge-base HEAD main`..HEAD'
none git-substitution-in-argument 'git log $(git merge-base HEAD main)..HEAD'
none assign-substitution 'V=$(git rev-parse HEAD); echo $V'
ask git-C-substitution-then-push 'git -C $(pwd) push origin HEAD:main'
ask git-c-substitution-then-push 'git -c user.name=$(whoami) push origin HEAD:main'
ask gh-R-substitution-then-merge 'gh -R $(echo o/r) pr merge 5'

ask newline-before-git $'a=pu\ngit ${a}sh origin HEAD:main'
ask tab-after-git $'git\t${a}sh origin HEAD:main'
ask tab-after-gh $'gh\tpr $m 5'
ask gh-glued-backtick 'gh pr mer`echo ge` 5'

echo "-- cd to a target that cannot be resolved"
ask pushd-plus-then-push 'pushd +1 && git push'
ask cd-no-arg-then-push-main-repo 'cd && git push' "$tmp/feat"
none cd-unknown-then-absolute-git-C "cd \$D && git -C $tmp/feat push origin feature"
ask cd-var-then-push "D=$tmp/onmain; cd \$D && git push"
ask cd-home-relative-then-push 'cd $HOME/../repo2 && git push'
ask cd-substitution-then-push 'cd $(pwd) && git push'
ask cd-backtick-then-push 'cd `pwd` && git push'
ask cd-dash-then-push 'cd - && git push'
ask cd-var-then-head-push 'cd $D && git push origin HEAD'
ask git-C-var-then-push 'git -C $D push'
ask popd-then-push 'popd && git push'
ask pushd-no-arg-then-push 'pushd && git push'
none pushd-known-feature "pushd $tmp/feat && git push origin feature" "$tmp"
ask subtree-expansion 'git subtree $x --prefix=y b main'
deny alias-push-main 'git -c push.default=simple pm'
ask alias-after-unknown-cd 'cd $D && git -c push.default=simple pm'
none cd-var-no-push 'cd "$DIR" && git status'
none cd-var-explicit-feature 'cd $D && git push origin feature'
none cd-known-then-push "cd $tmp/feat && git push origin feature" "$tmp"
deny cd-known-main-push "cd $tmp/onmain && git push" "$tmp/feat"
none git-C-known "git -C $tmp/feat log"

echo "-- push configuration overrides"
deny c-push-default-upstream 'git -c push.default=upstream push b'
deny c-remote-push-refspec 'git -c remote.b.push=HEAD:main push b'
deny c-glued-push-default 'git -cpush.default=upstream push b'
ask config-env-push-default 'git --config-env=push.default=PD push b'
ask c-value-expansion 'git -c push.default=$PD push b'
deny env-count-push-default 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream git push b'
deny env-count-remote-push 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.b.push GIT_CONFIG_VALUE_0=HEAD:main git push b'
deny env-parameters 'GIT_CONFIG_PARAMETERS="'"'push.default'='upstream'"'" git push b'
deny exported-env-count 'export GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny c-remote-mirror 'git -c remote.b.mirror=true push b'
none c-remote-mirror-false 'git -c remote.b.mirror=false push b feature'
ask env-count-not-a-number 'GIT_CONFIG_COUNT=$N git push b'
ask env-parameters-unbalanced 'GIT_CONFIG_PARAMETERS="'"'push.default"'" git push b'
ask env-key-expansion 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=$K GIT_CONFIG_VALUE_0=upstream git push b'
deny c-bare-mirror-key 'git -c remote.b.mirror push b feature'
ask env-count-missing-key 'GIT_CONFIG_COUNT=1 git push b'
ask env-count-over-cap 'GIT_CONFIG_COUNT=100 git push b'
ask env-parameters-key-expansion 'GIT_CONFIG_PARAMETERS="'"'"'$K'"'"'='"'"'HEAD:main'"'"'" git push b'
ask env-parameters-value-expansion 'GIT_CONFIG_PARAMETERS="'"'"'push.default'"'"'='"'"'$V'"'"'" git push b'
deny export-bare-names 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.b.push GIT_CONFIG_VALUE_0=HEAD:main; export GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; git push b'
ask export-bare-name-unseen 'export GIT_CONFIG_COUNT; git push b'
deny declare-x 'declare -x GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny set-a 'set -a; GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny set-o-allexport 'set -o allexport; GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny set-o-allexport-then-flag 'set -o allexport -e; GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny set-cluster-o-allexport 'set -eo allexport; GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
none set-o-pipefail 'set -o pipefail; GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny export-then-reassign 'export GIT_CONFIG_COUNT=0 GIT_CONFIG_KEY_0=x.y GIT_CONFIG_VALUE_0=z; GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
none declare-without-x 'declare GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.b.push GIT_CONFIG_VALUE_0=HEAD:main; git push b'
none typeset-without-x 'typeset -r GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.b.push GIT_CONFIG_VALUE_0=HEAD:main; git push b'
deny typeset-rx 'typeset -rx GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
deny declare-then-export 'declare GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=remote.b.push GIT_CONFIG_VALUE_0=HEAD:main; export GIT_CONFIG_COUNT GIT_CONFIG_KEY_0 GIT_CONFIG_VALUE_0; git push b'
none unexported-assignment 'GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=push.default GIT_CONFIG_VALUE_0=upstream; git push b'
ask env-config-system 'GIT_CONFIG_SYSTEM=/tmp/x git push b'
ask env-config-bare 'GIT_CONFIG=/tmp/x git push b'
ask exported-config-global 'export GIT_CONFIG_GLOBAL=/tmp/x; git push b'
ask env-config-global 'GIT_CONFIG_GLOBAL=/tmp/x git push b'
none c-unrelated 'git -c color.ui=never push b'
none c-push-default-simple 'git -c push.default=simple push b'
none plain-push-feature 'git push b feature'

echo "-- push plumbing"
deny send-pack-main 'git send-pack b HEAD:main'
deny send-pack-url-main "git send-pack $tmp/b.git HEAD:refs/heads/main"
deny send-pack-all 'git send-pack --all b'
ask send-pack-no-refs 'git send-pack b'
ask send-pack-stdin 'git send-pack --stdin b'
none send-pack-feature 'git send-pack b HEAD:feature'
deny subtree-push-main 'git subtree push --prefix=x b main'
deny subtree-push-short-main 'git subtree push -P x b main'
deny subtree-push-colon-main 'git subtree push --prefix=x b HEAD:main'
none subtree-push-feature 'git subtree push --prefix=x b feature'
none subtree-pull 'git subtree pull --prefix=x b main'
none subtree-add-remote-named-push 'git subtree add --prefix=x push main'
deny http-push-main 'git http-push b HEAD:main'
deny send-pack-in-sh-c "sh -c 'git send-pack b HEAD:main'"

echo "-- a backslash before n, t or r inside a keyword"
deny backslash-r-update-ref 'git update-\ref refs/heads/main HEAD'
deny backslash-t-commit-no-verify 'git commi\t -n -m x'
deny backslash-n-send-pack 'git se\nd-pack b HEAD:main'
deny backslash-t-push 'git push b HEAD:main --no-ve\rify'
none backslash-n-in-argument 'printf "a\nb\tc\rd"'

echo "-- less mode reports the plumbing as a push"
echo less > "$HOME/.claude/autonomy-level"
deny less-backslash-r-merge 'gh pr me\rge 5'
deny less-send-pack 'git send-pack b HEAD:feature'
deny less-http-push 'git http-push b HEAD:feature'
deny less-subtree-push 'git subtree push --prefix=x b feature'
none less-subtree-pull 'git subtree pull --prefix=x b feature'
none less-git-status 'git status'
echo full > "$HOME/.claude/autonomy-level"

if [ "$fail" -eq 0 ]; then echo "push_guard_expansions: all ok"; else echo "push_guard_expansions: FAIL"; fi
exit "$fail"

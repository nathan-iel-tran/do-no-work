#!/bin/bash
# shellcheck disable=SC2016 # rule patterns hold literal dollar signs and stars
set -euo pipefail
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

# https://code.claude.com/docs/en/permissions#wildcard-patterns: * matches any text including spaces anywhere in a rule, no * is an exact match, :* at the end is a trailing " *", and a trailing " *" that is the only wildcard also matches the bare command
# https://code.claude.com/docs/en/permissions#compound-commands: a deny rule applies to every subcommand of a compound command
rule_matches() {
  local cmd="$1" pat="${2#Bash(}" base
  pat="${pat%)}"
  case "$pat" in *:\*) pat="${pat%:\*} *" ;; esac
  # shellcheck disable=SC2254 # the rule is a glob on purpose
  case "$cmd" in $pat) return 0 ;; esac
  case "$pat" in
    *" *")
      base="${pat% \*}"
      case "$base" in *\**) ;; *) [ "$cmd" = "$base" ] && return 0 ;; esac
      ;;
  esac
  return 1
}
DENY="$(sed -n "s/^DENY_RULES='\(.*\)'\$/\1/p" "$REPO/bin/team-authority.sh")"
denied_one() {
  local cmd="$1" r
  while IFS= read -r r; do
    rule_matches "$cmd" "$r" && return 0
  done < <(jq -r '.[]' <<<"$DENY")
  return 1
}
denied() {
  local part
  while IFS= read -r part; do
    part="${part#"${part%%[![:space:]]*}"}"
    denied_one "$part" && return 0
  done < <(printf '%s\n' "$1" | tr ';|&' '\n\n\n')
  return 1
}
allowed_by() { ! denied "$1"; }

echo "-- the model matches the examples in the docs"
not() { ! "$@"; }
check "model: git log * main matches git log --oneline main" rule_matches 'git log --oneline main' 'Bash(git log * main)'
check "model: git log * main does not match git log main" not rule_matches 'git log main' 'Bash(git log * main)'
check "model: ls * matches ls" rule_matches 'ls' 'Bash(ls *)'
check "model: ls * does not match lsof" not rule_matches 'lsof' 'Bash(ls *)'
check "model: ls* matches lsof" rule_matches 'lsof' 'Bash(ls*)'
check "model: git * main matches git push origin main" rule_matches 'git push origin main' 'Bash(git * main)'
check "model: git * main matches git -c x=y diff main" rule_matches 'git -c x=y diff main' 'Bash(git * main)'
check "model: git * main does not match git log" not rule_matches 'git log' 'Bash(git * main)'
check "model: npm run * matches npm run" rule_matches 'npm run' 'Bash(npm run *)'
check "model: ls:* is the same as ls *" rule_matches 'ls -la' 'Bash(ls:*)'
check "model: * --help * does not match the bare npm --help" not rule_matches 'npm --help' 'Bash(* --help *)'

echo "-- pushes to main or master are denied in every form"
for c in 'git push origin main' 'git push origin master' 'git push -u origin main' 'git push origin HEAD:main' 'git push origin HEAD:master' \
  'git push origin HEAD:refs/heads/main' 'git push origin feat:refs/heads/master' 'git push origin +main' 'git push origin +HEAD:main' 'git push origin feat:main' \
  'git push origin main feat' 'git push origin feat main' 'git push --delete origin main' 'git push origin :main' 'git push origin main:main' \
  'git push --force origin feat' 'git push origin feat --force' 'git push origin feat -f' 'git push -f origin feat' 'git push --mirror' 'git push --all' 'git push origin --all' \
  'git push --no-verify origin feat' 'git push origin feat --no-verify' \
  'git push origin HEAD:main -u' 'git push origin feat:master --quiet' 'git push origin +HEAD:main -v' 'git push origin :main -q' 'git push origin main:main -v' 'git push origin HEAD:main HEAD:feat' \
  'git -C . push origin main' 'git -C /tmp/x push origin feat' 'git -c push.default=current push' 'git --git-dir=.git push origin main' 'git --work-tree=. push' 'git --config-env=core.x=Y push'; do
  check "denied: $c" denied "$c"
done

echo "-- every git global option is denied as a class, so none can sit before push or commit"
for c in 'git -P push origin main' 'git --no-pager push origin main' 'git --no-optional-locks push origin HEAD:main' 'git --literal-pathspecs commit -n -m x' \
  'git -p log' 'git --paginate log' 'git --bare status' 'git --exec-path=/tmp/x status' 'git --namespace=x push origin feat' 'git --super-prefix=x status' \
  'git --glob-pathspecs add .' 'git --noglob-pathspecs add .' 'git --icase-pathspecs add .' 'git --no-replace-objects log' 'git --html-path' 'git -h' \
  'cd web && git -P push origin feat'; do
  check "denied: $c" denied "$c"
done

echo "-- refs, abbreviations and synonyms git accepts"
for c in 'git push origin refs/heads/main' 'git push origin +refs/heads/main' 'git push origin refs/heads/*' 'git push origin HEAD:refs/heads/dev' 'git push origin HEAD:heads/main' 'git push origin HEAD:heads/master' \
  'git push --mirr origin' 'git push --mirro origin' 'git push --mi origin' 'git push --m origin' 'git push origin --mirr' \
  'git push --branches origin' 'git push --br origin' 'git push --b origin' 'git push origin --branches' 'git push --al origin' 'git push --all' \
  'git commit --no-verif -m x' 'git commit --no-veri -m x' 'git commit -m x --no-verif' 'git push --no-verif origin feat' 'git push origin feat --no-verif' 'git merge --no-verif topic' 'git merge --no-verify topic' \
  'git rebase --no-verif main' 'git commit --amend --no-v' 'git cherry-pick --no-verif abc'; do
  check "denied: $c" denied "$c"
done

echo "-- commits that skip hooks are denied wherever the flag sits"
for c in 'git commit --no-verify -m x' 'git commit -m x --no-verify' 'git commit -am x --no-verify' 'git commit --amend --no-verify' 'git commit -n -m x' 'git commit -m x -n' 'git commit -nm x' \
  'git merge --no-verify topic' 'git rebase --no-verify main' 'git cherry-pick --no-verify abc' 'git config core.hooksPath /tmp' 'git -c core.hooksPath=/dev/null commit -m x'; do
  check "denied: $c" denied "$c"
done

echo "-- ordinary engineer commands are not denied"
for c in 'git status' 'git diff main...HEAD' 'git log --oneline main' 'git fetch origin' 'git checkout -b feat-48-x origin/main' 'git add -A' 'git commit -m "feat: x"' 'git commit -am "fix: y"' \
  'git commit --amend --no-edit' 'git commit -m "fix: z" --signoff' 'git push -u origin feat-48-eng-permissions' 'git push -u origin feat-48-admin-domain' 'git push origin HEAD' 'git push origin feat/remain' \
  'git push origin HEAD:feat/domain' 'git push origin feat:feat' 'git push --force-with-lease origin feat' 'git rebase origin/main' 'git merge origin/main' 'git stash list' 'git show main:README.md' \
  'gh pr create --title x --body y' 'gh pr view 3' 'npm test' 'go test ./...'; do
  check "not denied: $c" allowed_by "$c"
done

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

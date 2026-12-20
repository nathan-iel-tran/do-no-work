#!/bin/bash
# shellcheck disable=SC2016 # the test inputs hold literal dollar signs and backticks
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/bin/team-lib.sh"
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

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
mkdir -p "$HOME"
# shellcheck source=bin/team-lib.sh
. "$LIB"

DENY='["Bash(gh pr merge:*)","Bash(gh issue edit:*)","Bash(gh pr edit:*)","Bash(gh label:*)","Bash(gh api:*)","Bash(git push --force:*)"]'
OUT="" ERR="" RC=0

parse() {
  RC=0
  printf '%s' "$1" >"$TMP/team.json"
  OUT="$(team_checks_parse "$TMP/team.json" "$DENY" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

rejects() {
  parse "$1"
  [ "$RC" -eq 1 ] && has "$ERR" 'invalid .claude/team.json:' && { [ -z "${2:-}" ] || has "$ERR" "$2"; }
}

accepts() {
  parse "$1"
  [ "$RC" -eq 0 ]
}

rule_json() { jq -nc --arg r "$1" '{allow: [$r]}'; }

echo "-- schema"
parse '{"checks":[{"name":"test","run":"go test ./..."},{"name":"lint","run":"golangci-lint run","timeout":600}],"allow":["Bash(pnpm:*)"]}'
check "valid file exits 0" eq "$RC" 0
check "valid file: declared" eq "$(jq -r '.declared' <<<"$OUT")" true
check "valid file: checks kept in order" eq "$(jq -c '[.checks[].name]' <<<"$OUT")" '["test","lint"]'
check "valid file: timeout kept, absent is null" eq "$(jq -c '[.checks[].timeout]' <<<"$OUT")" '[null,600]'
check "valid file: allow kept" eq "$(jq -c '.allow' <<<"$OUT")" '["Bash(pnpm:*)"]'
check "valid file: derived rules" eq "$(jq -c '.derived' <<<"$OUT")" '["Bash(go test:*)","Bash(golangci-lint run:*)"]'
check "empty object is valid and declares nothing" accepts '{}'
check "empty object: no checks, no rules" eq "$(jq -c '[.checks, .allow, .derived]' <<<"$OUT")" '[[],[],[]]'
check "not JSON" rejects 'nope' 'not valid JSON'
check "array at top level" rejects '[]' 'JSON object'
check "unknown top-level key" rejects '{"hooks":[]}' 'unknown key "hooks"'
check "checks not an array" rejects '{"checks":"go test"}' 'checks must be an array'
check "allow not an array" rejects '{"allow":"Bash(go:*)"}' 'allow must be an array'
check "check not an object" rejects '{"checks":["go test"]}' 'check 1'
check "check without run" rejects '{"checks":[{"name":"test"}]}' 'run must be a string'
check "check without name" rejects '{"checks":[{"run":"go test ./..."}]}' 'name must match'
check "check name uppercase" rejects '{"checks":[{"name":"Test","run":"go test ./..."}]}' 'name must match'
check "check name with a space" rejects '{"checks":[{"name":"my test","run":"go test ./..."}]}' 'name must match'
check "check name of 33 characters" rejects "{\"checks\":[{\"name\":\"$(printf 'a%.0s' $(seq 1 33))\",\"run\":\"go test ./...\"}]}" 'name must match'
check "check name of 32 characters" accepts "{\"checks\":[{\"name\":\"$(printf 'a%.0s' $(seq 1 32))\",\"run\":\"go test ./...\"}]}"
check "reserved check name comments" rejects '{"checks":[{"name":"comments","run":"go test ./..."}]}' 'comments'
check "duplicate check names" rejects '{"checks":[{"name":"t","run":"go test ./..."},{"name":"t","run":"go vet ./..."}]}' 'duplicate'
check "unknown check key" rejects '{"checks":[{"name":"t","run":"go test ./...","cwd":"x"}]}' 'unknown key "cwd"'
check "empty run" rejects '{"checks":[{"name":"t","run":""}]}' 'run must be a string'
check "run is a number" rejects '{"checks":[{"name":"t","run":5}]}' 'run must be a string'
check "run with a newline" rejects '{"checks":[{"name":"t","run":"go test\nrm x"}]}' 'single line'
check "run with a tab" rejects '{"checks":[{"name":"t","run":"go\ttest"}]}' 'single line'
check "run of 401 characters" rejects "{\"checks\":[{\"name\":\"t\",\"run\":\"go test ./$(printf 'a%.0s' $(seq 1 391))\"}]}" 'run must be a string'
check "run of 400 characters" accepts "{\"checks\":[{\"name\":\"t\",\"run\":\"go test ./$(printf 'a%.0s' $(seq 1 390))\"}]}"
check "timeout 0" rejects '{"checks":[{"name":"t","run":"go test ./...","timeout":0}]}' 'timeout'
check "timeout 4000" rejects '{"checks":[{"name":"t","run":"go test ./...","timeout":4000}]}' 'timeout'
check "timeout 1.5" rejects '{"checks":[{"name":"t","run":"go test ./...","timeout":1.5}]}' 'timeout'
check "timeout a string" rejects '{"checks":[{"name":"t","run":"go test ./...","timeout":"60"}]}' 'timeout'
check "timeout 3600" accepts '{"checks":[{"name":"t","run":"go test ./...","timeout":3600}]}'
many_checks() { jq -nc --argjson n "$1" '{checks: [range(0; $n) | {name: "c\(.)", run: "go test ./..."}]}'; }
check "12 checks" accepts "$(many_checks 12)"
check "13 checks" rejects "$(many_checks 13)" 'at most 12 checks'
many_rules() { jq -nc --argjson n "$1" '{allow: [range(0; $n) | "Bash(tool\(.):*)"]}'; }
check "40 rules" accepts "$(many_rules 40)"
check "41 rules" rejects "$(many_rules 41)" 'at most 40'

echo "-- allow rules"
for ok in 'Bash(pnpm:*)' 'Bash(docker compose:*)' 'Bash(bash scripts/check.sh:*)' 'Bash(bash tests/run.sh:*)' 'Bash(./scripts/x.sh:*)' 'Bash(npm run *)' 'Bash(make test *)' 'Bash(cargo:*)' 'Bash(golangci-lint run:*)' 'Bash(git diff:*)' 'Bash(gh pr view:*)' 'Bash(node:*)'; do
  check "accepts $ok" accepts "$(rule_json "$ok")"
done
for bad in 'Bash' 'Bash()' 'Bash(*)' 'Bash(:*)' 'Bash( *)' 'Bash(*pnpm)' 'Read(./x)' 'bash(pnpm:*)' 'Edit(*)' 'Bash(pnpm:*) ' 'Bash(a;b:*)' 'Bash(a$HOME:*)' 'Bash(a`b`:*)' 'Bash(a|b:*)' 'Bash(a b)c)'; do
  check "rejects $bad" rejects "$(rule_json "$bad")" 'invalid .claude/team.json:'
done
for bad in 'Bash(c*:*)' 'Bash(b*:*)' 'Bash(bas*:*)' 'Bash(w*:*)' 'Bash(./*:*)' 'Bash(bash * *)' 'Bash(git*)' 'Bash(go te*:*)' 'Bash(bash tests/*)' 'Bash(git:**)' 'Bash(git * status)' 'Bash(git:* *)' 'Bash(a:*b)'; do
  check "rejects the mid-rule wildcard $bad" rejects "$(rule_json "$bad")" 'wildcard'
done
check "rejects a rule of 101 characters" rejects "$(rule_json "Bash($(printf 'a%.0s' $(seq 1 99)):*)")" 'at most 100'
check "accepts a rule of 100 characters" accepts "$(rule_json "Bash($(printf 'a%.0s' $(seq 1 98)):*)")"
check "a rule that is not a string" rejects '{"allow":[5]}' 'not a string'
for bad in 'Bash(rm:*)' 'Bash(rm -rf build:*)' 'Bash(sudo:*)' 'Bash(/bin/rm:*)' 'Bash(curl:*)' 'Bash(wget:*)' 'Bash(ssh:*)' 'Bash(nc:*)'; do
  check "rejects the barred command $bad" rejects "$(rule_json "$bad")" 'not allowed'
done
for bad in 'Bash(bash:*)' 'Bash(sh:*)' 'Bash(env:*)' 'Bash(xargs:*)' 'Bash(eval:*)' 'Bash(timeout:*)' 'Bash(bash *)'; do
  check "rejects the wrapper with a wildcard $bad" rejects "$(rule_json "$bad")" 'literal argument'
done
for bad in 'Bash(bash -c:*)' 'Bash(sh -c:*)' 'Bash(zsh -lc:*)' 'Bash(bash --norc:*)' 'Bash(bash +x:*)' 'Bash(bash +x *)' 'Bash(sh +e:*)' 'Bash(bash +O extglob *)'; do
  check "rejects the shell option rule $bad" rejects "$(rule_json "$bad")" 'runs a command string'
done
for bad in 'Bash(xargs git:*)' 'Bash(env FOO=1:*)' 'Bash(timeout 5 git:*)' 'Bash(nohup make:*)' 'Bash(eval make:*)' 'Bash(command git:*)' 'Bash(exec git:*)'; do
  check "rejects the command runner rule $bad" rejects "$(rule_json "$bad")" 'runs another command'
done
check "a check that runs through timeout is refused" rejects '{"checks":[{"name":"t","run":"timeout 60 make test"}]}' 'runs another command'
for bad in 'Bash(gh api:*)' 'Bash(gh api repos:*)' 'Bash(gh:*)' 'Bash(gh pr:*)' 'Bash(gh pr merge:*)' 'Bash(gh pr merge --admin:*)' 'Bash(gh issue edit:*)' 'Bash(gh label:*)' 'Bash(git:*)' 'Bash(git push:*)' 'Bash(git push --force:*)' 'Bash(git push --force-with-lease:*)' 'Bash(git push origin main:*)' 'Bash(git push origin master:*)'; do
  check "rejects the deny overlap $bad" rejects "$(rule_json "$bad")" 'overlaps the deny rule'
done
check "an unrelated gh subcommand is not an overlap" accepts "$(rule_json 'Bash(gh pr view:*)')"
first_problem_only() { rejects '{"allow":["Bash(rm:*)","Bash(gh api:*)"]}' 'Bash(rm:*)' && ! has "$ERR" 'Bash(gh api:*)'; }
check "only the first problem is reported" first_problem_only

echo "-- env names"
check "env names are kept in order and deduplicated" accepts '{"env":["GOFLAGS","CGO_ENABLED","GOFLAGS"]}'
check "env: normalised list" eq "$(jq -c '.env' <<<"$OUT")" '["GOFLAGS","CGO_ENABLED"]'
parse '{}'
check "no env key: an empty list" eq "$(jq -c '.env' <<<"$OUT")" '[]'
check "env not an array" rejects '{"env":"GOFLAGS"}' 'env must be an array'
check "env: 21 names" rejects "{\"env\":[$(printf '"V%s",' $(seq 1 20))\"V21\"]}" 'at most 20 env names'
check "env: 20 names" accepts "{\"env\":[$(printf '"V%s",' $(seq 1 19))\"V20\"]}"
check "env: a number" rejects '{"env":[1]}' 'env'
check "env: a name with a space" rejects '{"env":["A B"]}' 'env name'
check "env: a name with a leading digit" rejects '{"env":["1A"]}' 'env name'
check "env: a glob" rejects '{"env":["FAKE*"]}' 'env name'
check "env: a name of 65 characters" rejects "{\"env\":[\"A$(printf 'a%.0s' $(seq 1 64))\"]}" 'env name'
for ok in GOFLAGS CGO_ENABLED NODE_ENV HTTPS_PROXY NO_COLOR CI LANG_X PYTHONPATH go_env; do
  check "env: $ok is allowed" accepts "{\"env\":[\"$ok\"]}"
done
for bad in NPM_TOKEN GH_TOKEN GITHUB_TOKEN GITHUB_ACTOR GH_HOST AWS_REGION AWS_PROFILE SSH_AUTH_SOCK SSH_AGENT_PID MY_SECRET api_key MYAPIKEY DB_PASSWORD DB_PASSWD ANTHROPIC_API_KEY ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CONFIG_DIR GOOGLE_APPLICATION_CREDENTIALS HOME PATH IFS ENV BASH_ENV SHELLOPTS PROMPT_COMMAND LD_PRELOAD DYLD_INSERT_LIBRARIES GIT_SSH_COMMAND GIT_ASKPASS gh_token ssh_auth_sock Npm_Token; do
  check "env: $bad is refused" rejects "{\"env\":[\"$bad\"]}" "env $bad is not allowed"
done

echo "-- derivation"
derived() { parse "$(jq -nc --arg r "$1" '{checks: [{name: "t", run: $r}]}')"; jq -c '.derived' <<<"$OUT"; }
check "go test" eq "$(derived 'go test ./...')" '["Bash(go test:*)"]'
check "golangci-lint run" eq "$(derived 'golangci-lint run')" '["Bash(golangci-lint run:*)"]'
check "npm run lint takes three words" eq "$(derived 'npm run lint')" '["Bash(npm run lint:*)"]'
check "npm run lint:ci stops at the colon" eq "$(derived 'npm run lint:ci')" '["Bash(npm run:*)"]'
check "pnpm test" eq "$(derived 'pnpm test')" '["Bash(pnpm test:*)"]'
check "a flag stops the subcommand words" eq "$(derived 'pnpm -r test')" '["Bash(pnpm:*)"]'
check "uv run pytest -q" eq "$(derived 'uv run pytest -q')" '["Bash(uv run pytest:*)"]'
check "a script path takes no subcommand" eq "$(derived './scripts/check.sh --fast')" '["Bash(./scripts/check.sh:*)"]'
check "leading assignments are skipped" eq "$(derived 'CI=1 NODE_ENV=test go test ./...')" '["Bash(go test:*)"]'
check "compound command: one rule per segment" eq "$(derived 'cd web && npm test | tee out.txt')" '["Bash(cd web:*)","Bash(npm test:*)","Bash(tee:*)"]'
check "|| and ; split segments" eq "$(derived 'go vet ./... || go test ./... ; go build ./...')" '["Bash(go vet:*)","Bash(go test:*)","Bash(go build:*)"]'
check "repeated rules appear once" eq "$(derived 'go test ./a && go test ./b')" '["Bash(go test:*)"]'
check "a redirect does not change the rule" eq "$(derived 'go test ./... > out.txt 2>&1')" '["Bash(go test:*)"]'
check "rules from all checks are collected" eq "$(parse '{"checks":[{"name":"a","run":"go test ./..."},{"name":"b","run":"go vet ./..."}]}'; jq -c .derived <<<"$OUT")" '["Bash(go test:*)","Bash(go vet:*)"]'
for bad in 'go test $(go list ./...)' 'echo `date`' '(cd web && npm test)' '$CMD test' 'go test ./... ;' '&& go test' 'go test &&' '' '   ' 'diff <(a) <(b)'; do
  check "cannot derive from: $bad" rejects "$(jq -nc --arg r "$bad" '{checks: [{name: "t", run: $r}]}')" 'check 1'
done
check "bash -c is refused by the wrapper rule" rejects '{"checks":[{"name":"t","run":"bash -c \"make test\""}]}' 'literal argument'
check "bash script.sh is derived" eq "$(derived 'bash scripts/check.sh')" '["Bash(bash scripts/check.sh:*)"]'
check "a check on rm is refused" rejects '{"checks":[{"name":"t","run":"rm -rf dist && go test ./..."}]}' 'not allowed'
check "a check on gh api is refused" rejects '{"checks":[{"name":"t","run":"gh api repos/x"}]}' 'overlaps the deny rule'
check "the error names the check" rejects '{"checks":[{"name":"ok","run":"go test ./..."},{"name":"bad","run":"rm x"}]}' 'check 2 (bad)'

echo "-- suggestions"
sugg() { team_checks_suggest "$1" "$DENY" | paste -sd' ' -; }
check "suggest: pnpm test --filter api" eq "$(sugg 'pnpm test --filter api')" 'Bash(pnpm test:*)'
check "suggest: compound command gives one per segment" eq "$(sugg 'cd web && pnpm lint')" 'Bash(cd web:*) Bash(pnpm lint:*)'
check "suggest: rm gives nothing" eq "$(sugg 'rm -rf build')" ''
check "suggest: gh api gives nothing" eq "$(sugg 'gh api repos/x/y')" ''
check "suggest: a segment that cannot be derived is skipped" eq "$(sugg 'pnpm test $(date)')" 'Bash(pnpm test:*)'
check "suggest: an empty command gives nothing" eq "$(sugg '')" ''

echo "-- hard deny list"
SETTINGS_DENY="$(jq -c '[.permissions.deny[] | select(startswith("Bash("))]' "$REPO/claude/settings.example.json")"
check "hard-deny constant mirrors the Bash deny rules of settings.example.json" eq "$(jq -c 'sort' <<<"$_TEAM_HARD_DENY")" "$(jq -c 'sort' <<<"$SETTINGS_DENY")"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

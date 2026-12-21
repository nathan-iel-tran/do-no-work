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

rejects_with_deny() {
  RC=0
  printf '%s' "$1" >"$TMP/team.json"
  ERR="$(team_checks_parse "$TMP/team.json" "$2" 2>&1 >/dev/null)" || RC=$?
  [ "$RC" -eq 1 ] && has "$ERR" "$3"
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
parse '{"checks":[{"name":"test","run":"go test ./..."},{"name":"lint","run":"golangci-lint run","timeout":600}],"allow":["Bash(pnpm test:*)"]}'
check "valid file exits 0" eq "$RC" 0
check "valid file: declared" eq "$(jq -r '.declared' <<<"$OUT")" true
check "valid file: checks kept in order" eq "$(jq -c '[.checks[].name]' <<<"$OUT")" '["test","lint"]'
check "valid file: timeout kept, absent is null" eq "$(jq -c '[.checks[].timeout]' <<<"$OUT")" '[null,600]'
check "valid file: allow kept" eq "$(jq -c '.allow' <<<"$OUT")" '["Bash(pnpm test:*)"]'
check "valid file: derived rules" eq "$(jq -c '.derived' <<<"$OUT")" '["Bash(go test:*)","Bash(golangci-lint run:*)"]'
check "empty object is valid and declares nothing" accepts '{}'
check "empty object: no checks, no rules" eq "$(jq -c '[.checks, .allow, .derived, .scripts]' <<<"$OUT")" '[[],[],[],[]]'
check "not JSON" rejects 'nope' 'not valid JSON'
check "array at top level" rejects '[]' 'JSON object'
check "unknown top-level key" rejects '{"hooks":[]}' 'unknown key "hooks"'
check "checks not an array" rejects '{"checks":"go test"}' 'checks must be an array'
check "allow not an array" rejects '{"allow":"Bash(go test:*)"}' 'allow must be an array'
check "check not an object" rejects '{"checks":["go test"]}' 'check 1'
check "check without run" rejects '{"checks":[{"name":"test"}]}' 'run must be a string'
check "check without name" rejects '{"checks":[{"run":"go test ./..."}]}' 'name must match'
check "check name uppercase" rejects '{"checks":[{"name":"Test","run":"go test ./..."}]}' 'name must match'
check "check name with a space" rejects '{"checks":[{"name":"my test","run":"go test ./..."}]}' 'name must match'
check "check name of 33 characters" rejects "{\"checks\":[{\"name\":\"$(printf 'a%.0s' $(seq 1 33))\",\"run\":\"go test ./...\"}]}" 'name must match'
check "check name of 32 characters" accepts "{\"checks\":[{\"name\":\"$(printf 'a%.0s' $(seq 1 32))\",\"run\":\"go test ./...\"}]}"
check "reserved check name pre-commit" rejects '{"checks":[{"name":"pre-commit","run":"go test ./..."}]}' 'pre-commit'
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
many_rules() { jq -nc --argjson n "$1" '{allow: [range(0; $n) | "Bash(go test ./p\(.):*)"]}'; }
check "40 rules" accepts "$(many_rules 40)"
check "41 rules" rejects "$(many_rules 41)" 'at most 40'

echo "-- allow rules: what is accepted"
for ok in 'Bash(pytest:*)' 'Bash(ruff check:*)' 'Bash(go test:*)' 'Bash(go test ./...)' 'Bash(go test *)' 'Bash(go build:*)' 'Bash(cargo test:*)' 'Bash(make test:*)' 'Bash(make test -j4)' 'Bash(npm test:*)' 'Bash(npm run lint:*)' \
  'Bash(npm run lint:ci:*)' 'Bash(pnpm install:*)' 'Bash(pnpm run build:*)' 'Bash(yarn test:*)' 'Bash(uv run pytest:*)' 'Bash(golangci-lint run:*)' 'Bash(prettier --check:*)' 'Bash(shellcheck:*)' 'Bash(openspec validate:*)' \
  'Bash(bash scripts/check.sh:*)' 'Bash(./scripts/x.sh:*)' 'Bash(scripts/x.sh)' 'Bash(.github/scripts/x.sh:*)' 'Bash(python scripts/run.py:*)' 'Bash(python3 tests/run.py:*)' 'Bash(node scripts/build.js:*)' 'Bash(perl tools/x.pl:*)' 'Bash(sh ./x.sh:*)'; do
  check "accepts $ok" accepts "$(rule_json "$ok")"
done
for bad in 'Bash' 'Bash()' 'Bash(*)' 'Bash(:*)' 'Bash( *)' 'Bash(*pnpm)' 'Read(./x)' 'bash(pnpm:*)' 'Edit(*)' 'Bash(pnpm:*) ' 'Bash(a;b:*)' 'Bash(a$HOME:*)' 'Bash(a`b`:*)' 'Bash(a|b:*)' 'Bash(a&b:*)' 'Bash(a b)c)'; do
  check "rejects $bad" rejects "$(rule_json "$bad")" 'invalid .claude/team.json:'
done
for bad in 'Bash(c*:*)' 'Bash(b*:*)' 'Bash(bas*:*)' 'Bash(w*:*)' 'Bash(./*:*)' 'Bash(bash * *)' 'Bash(git*)' 'Bash(go te*:*)' 'Bash(bash tests/*)' 'Bash(git:**)' 'Bash(git * status)' 'Bash(git:* *)' 'Bash(a:*b)'; do
  check "rejects the mid-rule wildcard $bad" rejects "$(rule_json "$bad")" 'wildcard'
done
check "rejects a rule of 101 characters" rejects "$(rule_json "Bash(scripts/$(printf 'a%.0s' $(seq 1 91)):*)")" 'at most 100'
check "accepts a rule of 100 characters" accepts "$(rule_json "Bash(scripts/$(printf 'a%.0s' $(seq 1 90)):*)")"
check "a rule that is not a string" rejects '{"allow":[5]}' 'not a string'

echo "-- allow rules: a wildcard only at the very end"
for bad in 'Bash(go * test)' 'Bash(make * all)' 'Bash(bash tests/*)' 'Bash(npm * build)' 'Bash(pytest*)' 'Bash(go test*)' 'Bash(scripts/x*)' 'Bash(scripts/*)' 'Bash(go test:*:*)' 'Bash(go test ./... *x)'; do
  check "rejects the wildcard in $bad" rejects "$(rule_json "$bad")" 'wildcard'
done

echo "-- allow rules: only known test and lint runners and repo scripts"
for bad in 'Bash(rm:*)' 'Bash(rm -rf build:*)' 'Bash(sudo:*)' 'Bash(su:*)' 'Bash(doas:*)' 'Bash(curl:*)' 'Bash(wget:*)' 'Bash(ssh:*)' 'Bash(nc:*)' 'Bash(git:*)' 'Bash(git diff:*)' 'Bash(gh pr view:*)' 'Bash(gh api:*)' 'Bash(docker compose:*)' \
  'Bash(find build -type f)' 'Bash(find:*)' 'Bash(find . -exec sh:*)' 'Bash(env:*)' 'Bash(env FOO=1 make:*)' 'Bash(xargs:*)' 'Bash(xargs git:*)' 'Bash(timeout:*)' 'Bash(timeout 5 git:*)' 'Bash(nice:*)' 'Bash(nohup:*)' \
  'Bash(eval:*)' 'Bash(exec:*)' 'Bash(command:*)' 'Bash(builtin:*)' 'Bash(watch:*)' 'Bash(script:*)' 'Bash(time:*)' 'Bash(stdbuf:*)' 'Bash(setsid:*)' 'Bash(ionice:*)' 'Bash(flock:*)' 'Bash(npx:*)' 'Bash(tee:*)' 'Bash(echo:*)' 'Bash(true)' 'Bash(sleep:*)' \
  'Bash(fish:*)' 'Bash(ksh -c:*)' 'Bash(pypy3.10 x.py:*)' 'Bash(busybox sh:*)' 'Bash(deno eval:*)' 'Bash(bun -e:*)' 'Bash(R -e:*)' 'Bash(ipython:*)' 'Bash(expect:*)' 'Bash(ts-node:*)' 'Bash(tsx:*)' 'Bash(elixir:*)' 'Bash(mksh:*)' 'Bash(rbash:*)' 'Bash(nu:*)' 'Bash(xonsh:*)' \
  'Bash(php -r:*)' 'Bash(lua -e:*)' 'Bash(awk -f:*)' 'Bash(python3.11 scripts/a.py:*)' 'Bash(php scripts/a.php:*)'; do
  check "rejects the unknown command $bad" rejects "$(rule_json "$bad")" 'not a known test or lint runner'
done
for bad in 'Bash(/bin/rm:*)' 'Bash(/bin/bash -c:*)' 'Bash(/usr/bin/git:*)' 'Bash(/usr/bin/env:*)'; do
  check "rejects the absolute or tool path $bad" rejects "$(rule_json "$bad")" 'script path'
done
for bad in 'Bash(/tmp/x.sh:*)' 'Bash(../x.sh:*)' 'Bash(scripts/../x.sh:*)' 'Bash(scripts/../../x:*)' 'Bash(./:*)' 'Bash(a//b:*)' 'Bash(./.:*)' 'Bash(././x:*)' 'Bash(scripts/.:*)'; do
  check "rejects the path $bad" rejects "$(rule_json "$bad")" 'script path'
done
for bad in 'Bash(cd web:*)' 'Bash(cd:*)'; do
  check "rejects the builtin $bad" rejects "$(rule_json "$bad")" 'needs no rule'
done
for bad in 'Bash(FOO=1 make test:*)' 'Bash(CI=1 pytest:*)' 'Bash(A=b:*)'; do
  check "rejects the variable assignment $bad" rejects "$(rule_json "$bad")" 'variable assignment'
done

echo "-- allow rules: shells and interpreters only run a repo script path"
for bad in 'Bash(bash:*)' 'Bash(sh:*)' 'Bash(zsh:*)' 'Bash(dash:*)' 'Bash(python:*)' 'Bash(python3:*)' 'Bash(node:*)' 'Bash(perl:*)' 'Bash(ruby:*)' 'Bash(bash *)' 'Bash(python *)' \
  'Bash(bash -c:*)' 'Bash(sh -c:*)' 'Bash(zsh -c:*)' 'Bash(dash -c:*)' 'Bash(bash -c)' 'Bash(bash -x scripts/a.sh:*)' 'Bash(bash -lc:*)' 'Bash(bash --norc:*)' 'Bash(bash +x:*)' 'Bash(bash +x -c:*)' 'Bash(bash +O extglob:*)' \
  'Bash(python -c:*)' 'Bash(python3 -c:*)' 'Bash(python -m pytest:*)' 'Bash(python -m pytest)' 'Bash(python -u scripts/a.py:*)' 'Bash(python -*)' 'Bash(node -e:*)' 'Bash(node --eval:*)' 'Bash(node -p:*)' 'Bash(node --print:*)' 'Bash(node --test:*)' \
  'Bash(perl -e:*)' 'Bash(perl -E:*)' 'Bash(ruby -e:*)' 'Bash(bash x.sh:*)' 'Bash(bash /tmp/x.sh:*)' 'Bash(bash ../x.sh:*)' 'Bash(python scripts/a.py -m)' 'Bash(bash scripts/a.sh -x)' 'Bash(bash scripts/a.sh +x)' 'Bash(python scripts/a.py --version)' \
  'Bash(python scripts/a.py -c print)'; do
  check "rejects the interpreter shape $bad" rejects "$(rule_json "$bad")" 'is only allowed as'
done
check "an interpreter that takes a script argument that is not an option stays valid" accepts "$(rule_json 'Bash(python scripts/a.py data.json)')"

echo "-- allow rules: runners need the subcommand or target that cannot run inline code"
for bad in 'Bash(go:*)' 'Bash(cargo:*)' 'Bash(npm:*)' 'Bash(pnpm:*)' 'Bash(yarn:*)' 'Bash(npm run:*)' 'Bash(pnpm run:*)' 'Bash(npm run -s lint:*)'; do
  check "rejects the runner without its subcommand $bad" rejects "$(rule_json "$bad")" 'needs'
done
for bad in 'Bash(go run:*)' 'Bash(go generate:*)' 'Bash(go install:*)' 'Bash(cargo run:*)' 'Bash(cargo install:*)' 'Bash(npm exec:*)' 'Bash(pnpm -r test:*)' 'Bash(pnpm exec:*)' 'Bash(pnpm dlx:*)' 'Bash(pnpm lint:*)' 'Bash(yarn dlx:*)' 'Bash(yarn lint:*)'; do
  check "rejects the subcommand $bad" rejects "$(rule_json "$bad")" 'is not allowed, use'
done
for bad in 'Bash(make:*)' 'Bash(make -f x:*)' 'Bash(make -f /dev/stdin:*)' 'Bash(make --eval=x:*)' 'Bash(make -E x:*)' 'Bash(make test -f x)' 'Bash(make test --eval=x)' 'Bash(make test SHELL=x)' 'Bash(make test CC=x)' 'Bash(make -j4 test:*)'; do
  check "rejects make shape $bad" rejects "$(rule_json "$bad")" 'make needs the target'
done
for bad in 'Bash(prettier:*)' 'Bash(prettier --write:*)' 'Bash(prettier . --check:*)'; do
  check "rejects prettier without --check first $bad" rejects "$(rule_json "$bad")" 'must be written prettier --check'
done
for bad in 'Bash(uv:*)' 'Bash(uv run:*)' 'Bash(uv run python:*)' 'Bash(uv run bash:*)' 'Bash(uv run uv run pytest)' 'Bash(uv pip install x:*)' 'Bash(uv run -m pytest:*)' 'Bash(uv run scripts/x.py:*)'; do
  check "rejects uv shape $bad" rejects "$(rule_json "$bad")" 'uv is only allowed'
done

echo "-- allow rules: a rule cannot overlap a deny rule"
check "a known runner that overlaps a deny rule is refused" rejects_with_deny '{"allow":["Bash(make deploy:*)"]}' '["Bash(make deploy:*)"]' 'overlaps the deny rule'
check "a rule longer than a deny rule that it starts with is refused" rejects_with_deny '{"allow":["Bash(make deploy prod:*)"]}' '["Bash(make deploy:*)"]' 'overlaps the deny rule'
check "an unrelated rule is not an overlap" accepts '{"allow":["Bash(make test:*)"]}'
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
for bad in XDG_CONFIG_HOME XDG_DATA_HOME xdg_cache_home NPM_TOKEN GH_TOKEN GITHUB_TOKEN GITHUB_ACTOR GH_HOST AWS_REGION AWS_PROFILE SSH_AUTH_SOCK SSH_AGENT_PID MY_SECRET api_key MYAPIKEY DB_PASSWORD DB_PASSWD ANTHROPIC_API_KEY ANTHROPIC_BASE_URL CLAUDE_CODE_OAUTH_TOKEN CLAUDE_CONFIG_DIR GOOGLE_APPLICATION_CREDENTIALS HOME PATH IFS ENV BASH_ENV SHELLOPTS PROMPT_COMMAND LD_PRELOAD DYLD_INSERT_LIBRARIES GIT_SSH_COMMAND GIT_ASKPASS gh_token ssh_auth_sock Npm_Token; do
  check "env: $bad is refused" rejects "{\"env\":[\"$bad\"]}" "env $bad is not allowed"
done

echo "-- derivation"
derived() { parse "$(jq -nc --arg r "$1" '{checks: [{name: "t", run: $r}]}')"; jq -c '.derived' <<<"$OUT"; }
check_rejected() { check "$1: $2" rejects "$(jq -nc --arg r "$2" '{checks: [{name: "t", run: $r}]}')" "$3"; }
check "go test" eq "$(derived 'go test ./...')" '["Bash(go test:*)"]'
check "golangci-lint run" eq "$(derived 'golangci-lint run')" '["Bash(golangci-lint run:*)"]'
check "npm run lint takes three words" eq "$(derived 'npm run lint')" '["Bash(npm run lint:*)"]'
check "npm run lint:ci keeps the colon" eq "$(derived 'npm run lint:ci')" '["Bash(npm run lint:ci:*)"]'
check "pnpm test" eq "$(derived 'pnpm test')" '["Bash(pnpm test:*)"]'
check "uv run pytest -q" eq "$(derived 'uv run pytest -q')" '["Bash(uv run pytest:*)"]'
check "uv run ruff check ." eq "$(derived 'uv run ruff check .')" '["Bash(uv run ruff check:*)"]'
check "pytest with a path" eq "$(derived 'pytest tests -q')" '["Bash(pytest tests:*)"]'
check "make takes its target" eq "$(derived 'make test -j4')" '["Bash(make test:*)"]'
check "prettier --check" eq "$(derived 'prettier --check .')" '["Bash(prettier --check:*)"]'
check "a script path takes no subcommand" eq "$(derived './scripts/check.sh --fast')" '["Bash(./scripts/check.sh:*)"]'
check "a script path without ./" eq "$(derived 'scripts/check.sh')" '["Bash(scripts/check.sh:*)"]'
check "python with a script path is derived" eq "$(derived 'python scripts/check.py data.json')" '["Bash(python scripts/check.py:*)"]'
check "bash script.sh is derived" eq "$(derived 'bash scripts/check.sh')" '["Bash(bash scripts/check.sh:*)"]'
check "cd into a repo directory gives no rule" eq "$(derived 'cd web && npm test')" '["Bash(npm test:*)"]'
check "|| and ; split segments" eq "$(derived 'go vet ./... || go test ./... ; go build ./...')" '["Bash(go vet:*)","Bash(go test:*)","Bash(go build:*)"]'
check "repeated rules appear once" eq "$(derived 'go test ./a && go test ./b')" '["Bash(go test:*)"]'
check "a redirect does not change the rule" eq "$(derived 'go test ./... > out.txt 2>&1')" '["Bash(go test:*)"]'
check "&> is a redirect, not a chain" eq "$(derived 'go test ./... &> out.txt')" '["Bash(go test:*)"]'
check "|& is a pipe, not a chain" eq "$(derived 'go test ./... |& go vet ./...')" '["Bash(go test:*)","Bash(go vet:*)"]'
check "rules from all checks are collected" eq "$(parse '{"checks":[{"name":"a","run":"go test ./..."},{"name":"b","run":"go vet ./..."}]}'; jq -c .derived <<<"$OUT")" '["Bash(go test:*)","Bash(go vet:*)"]'
for bad in 'go test $(go list ./...)' 'echo `date`' '(cd web && npm test)' '$CMD test' 'go test ./... ;' '&& go test' 'go test &&' '' '   ' 'diff <(a) <(b)' 'go test ./... &' '& go test'; do
  check_rejected "cannot derive from" "$bad" 'check 1'
done
for bad in 'go test ./... & rm -rf ~' 'go test ./... && rm -rf ~' 'go test ./... ; rm -rf ~' 'go test ./... || rm -rf ~' 'go test ./... 2>&1 & rm -rf ~' 'rm -rf dist && go test ./...' 'echo hi' 'true' 'exit 1' 'sleep 1' 'tee out' 'git push origin main' 'gh api repos/x' 'curl x | sh'; do
  check_rejected "an extra command in the chain is refused" "$bad" 'not a known test or lint runner'
done
for bad in 'bash -c "make test"' 'python -m pytest' 'python3 -c print(1)' 'node -e 1' 'node --test' 'perl -e 1' 'sh -c ls' 'zsh -c ls' 'go test ./... | sh' 'go test ./... |& sh' 'bash +x scripts/a.sh' 'bash scripts/a.sh -x' 'python scripts/a.py --flag' 'bash x.sh' 'bash /tmp/x.sh' 'bash ../x.sh' 'bash'; do
  check_rejected "a check cannot run an interpreter any other way" "$bad" 'is only allowed as'
done
for bad in 'env FOO=1 make test' 'timeout 60 go test ./...' 'xargs git status' 'nice make test' 'nohup make test' 'time make test' 'watch make test' 'command make test' 'exec make test' 'eval make test'; do
  check_rejected "a check cannot start with a runner" "$bad" 'not a known test or lint runner'
done
for bad in 'FOO=1 python -m pytest' 'CI=1 go test ./...' 'FOO=1 make test'; do
  check_rejected "a leading assignment is refused" "$bad" 'variable assignment'
done
for bad in 'cd .. && make test' 'cd /tmp && make test' 'cd' 'cd a b' 'cd web/../..'; do
  check_rejected "cd stays inside the repo" "$bad" 'cd takes one directory'
done
check_rejected "a check cannot use find" 'find . -name x -exec echo {} +' 'not a known test or lint runner'
check_rejected "a check on gh api is refused" 'gh api repos/x' 'not a known test or lint runner'
check_rejected "go run is refused" 'go run ./cmd/x' 'is not allowed, use'
check_rejected "make with -f is refused" 'make -f x test' 'make needs the target'
check "the error names the check" rejects '{"checks":[{"name":"ok","run":"go test ./..."},{"name":"bad","run":"rm x"}]}' 'check 2 (bad)'

echo "-- scripts the rules and checks name"
parse '{"checks":[{"name":"a","run":"./scripts/lint.sh && bash tests/run.sh"},{"name":"b","run":"python tools/x.py data && go test ./..."}],"allow":["Bash(scripts/ci.sh:*)","Bash(node ./tools/b.js:*)","Bash(go test:*)"]}'
check "scripts: every repo-relative path, ./ removed, no duplicates" eq "$(jq -c '.scripts' <<<"$OUT")" '["scripts/ci.sh","tools/b.js","scripts/lint.sh","tests/run.sh","tools/x.py"]'
parse '{"checks":[{"name":"a","run":"go test ./..."}]}'
check "scripts: none when only runners are used" eq "$(jq -c '.scripts' <<<"$OUT")" '[]'

for bad in 'cd web && ./scripts/lint.sh' 'cd web && bash tests/run.sh' 'cd web && go test ./... && python tools/x.py'; do
  check_rejected "a script path after cd is refused" "$bad" 'resolved from the repo root'
done
check "a script before the cd is fine" eq "$(derived './scripts/lint.sh && cd web && npm test')" '["Bash(./scripts/lint.sh:*)","Bash(npm test:*)"]'

echo "-- suggestions"
sugg() { team_checks_suggest "$1" "$DENY" | paste -sd' ' -; }
check "suggest: pnpm test --filter api" eq "$(sugg 'pnpm test --filter api')" 'Bash(pnpm test:*)'
check "suggest: compound command gives one per segment" eq "$(sugg 'cd web && pnpm run lint && go vet ./...')" 'Bash(pnpm run lint:*) Bash(go vet:*)'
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

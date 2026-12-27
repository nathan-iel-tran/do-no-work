#!/bin/bash
# shellcheck disable=SC2016 # bash -c scripts and test inputs hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

TEAM_JSON='{"checks":[{"name":"test","run":"go test ./..."},{"name":"lint","run":"golangci-lint run"}],"allow":["Bash(pnpm install:*)"]}'
DEFAULT_LIST='Read Edit Write Glob Grep Bash(git:*) Bash(gh pr create:*) Bash(gh pr view:*) Bash(gh issue view:*) Bash(gh pr checks:*) Bash(npm:*) Bash(npx:*) Bash(go:*) Bash(cargo:*) Bash(uv:*) Bash(pytest:*) Bash(make:*) Bash(bash tests/*) Bash(./tests/*) Bash(openspec:*) Bash(dnw-verify:*) Bash(pr-size:*) Bash(ls:*) Bash(cat:*) Bash(mkdir:*)'
KEY=o__app__1
count_in() { grep -oF -- "$2" <<<"$1" | wc -l | tr -d ' '; }
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }

echo "-- allowlist: no team.json is today's behaviour"
fx_new_env
fx_run
check "no file: the engineer started" eq "$(nclaude)" 1
check "no file: the list is the default list" eq "$(tools_arg)" "$DEFAULT_LIST"
check "no file: the run says no declared checks" has "$(errall)" 'no declared checks'
check "no file: the record says not declared" eq "$(rec $KEY '.declared.declared')" false
check "no file: stored copy declares nothing" eq "$(jq -c '[.declared, .derived, .allow]' "$TEAM_STATE_DIR/runs/$KEY.declared")" '[false,[],[]]'
check "no file: the stored copy is not a second run record" eq "$("$REPO/bin/team-status" --json | jq 'length')" 1
check "no file: the record keeps the list that was passed" eq "$(rec $KEY '.allowed_tools')" "$DEFAULT_LIST"
check "no file: the deny list in the settings file is the dispatcher's" eq "$(jq -c '[.permissions.deny[] | select(startswith("Bash("))]' "$TEAM_STATE_DIR/runs/o__app__1.settings")" '["Bash(gh pr merge:*)","Bash(gh issue edit:*)","Bash(gh pr edit:*)","Bash(gh label:*)","Bash(gh api:*)","Bash(git push --force:*)","Bash(git push -f:*)","Bash(git push --no-verify:*)","Bash(git push origin main:*)","Bash(git push origin master:*)","Bash(git commit --no-verify:*)","Bash(git commit -n:*)","Bash(git config:*)","Bash(git -c:*)","Bash(git -*)","Bash(git --work-tree:*)","Bash(git --git-dir:*)","Bash(git replace:*)","Bash(git * --no-v*)","Bash(git commit -n*)","Bash(git commit * -n*)","Bash(git push *refs/heads/*)","Bash(git push *:heads/*)","Bash(git push * main)","Bash(git push * master)","Bash(git push * main *)","Bash(git push * master *)","Bash(git push *:main)","Bash(git push *:master)","Bash(git push *+main)","Bash(git push *+master)","Bash(git push *:main *)","Bash(git push *:master *)","Bash(git push *+main *)","Bash(git push *+master *)","Bash(git push * --force)","Bash(git push * --force *)","Bash(git push * -f)","Bash(git push * -f *)","Bash(git push *--m*)","Bash(git push *--b*)","Bash(git push *--al*)"]'
check "no file: the settings file never disables hooks" bash -c '! jq -e "has(\"disableAllHooks\")" "$1" >/dev/null' _ "$TEAM_STATE_DIR/runs/o__app__1.settings"
args="$(cat "$(claude_file args)")"
check "argv: dontAsk" has "$args" $'--permission-mode\ndontAsk'
for bad in bypassPermissions --dangerously-skip-permissions --allow-dangerously-skip-permissions --bare --setting-sources 'permission-mode
auto' --permission-prompts; do
  check "argv never holds $(printf '%s' "$bad" | tr '\n' ' ')" lacks "$args" "$bad"
done

echo "-- allowlist: repo rules and check rules"
fx_new_env
fx_remote_file o/app .claude/team.json "$TEAM_JSON"
fx_run
list="$(tools_arg)"
check "repo allow rule reaches --allowedTools" has "$list" 'Bash(pnpm install:*)'
check "check rule: go test" has "$list" 'Bash(go test:*)'
check "check rule: golangci-lint run" has "$list" 'Bash(golangci-lint run:*)'
check "the default list is still there" has "$list" "$DEFAULT_LIST"
check "each added rule appears once" eq "$(count_in "$list" 'Bash(pnpm install:*)')$(count_in "$list" 'Bash(go test:*)')$(count_in "$list" 'Bash(golangci-lint run:*)')" 111
check "no pre-commit rule without a config" lacks "$list" 'pre-commit'
check "the record says declared with the names" eq "$(rec $KEY '.declared | "\(.declared) \(.checks | join(","))"')" 'true test,lint'
check "the log names the declared checks" has "$(errall)" 'declared checks: test, lint'
check "the stored copy is the normalised file" eq "$(jq -c '.derived' "$TEAM_STATE_DIR/runs/$KEY.declared")" '["Bash(go test:*)","Bash(golangci-lint run:*)"]'
check "the run is not failed for its team.json" lacks "$(rec $KEY '.reason')" 'invalid .claude/team.json'

echo "-- allowlist: a repo that declares cargo"
fx_new_env
fx_remote_file o/app .claude/team.json '{"checks":[{"name":"test","run":"cargo test"},{"name":"fmt","run":"cargo fmt --check"}],"allow":["Bash(cargo build:*)","Bash(cargo check:*)"]}'
fx_run
list="$(tools_arg)"
check "cargo: the engineer started" eq "$(nclaude)" 1
check "cargo: the default list allows cargo" has "$list" 'Bash(cargo:*)'
check "cargo: declared allow rules are added" has "$list" 'Bash(cargo build:*) Bash(cargo check:*)'
check "cargo: the check rule is added" has "$list" 'Bash(cargo test:*)'
check "cargo: the default rule appears once" eq "$(count_in "$list" 'Bash(cargo:*)')" 1

echo "-- allowlist: duplicates and a custom base list"
fx_new_env
fx_remote_file o/app .claude/team.json '{"checks":[{"name":"t","run":"go test ./..."}],"allow":["Bash(go test:*)","Bash(pytest:*)"]}'
fx_run
list="$(tools_arg)"
check "a rule already in the default list is not repeated" eq "$(count_in "$list" 'Bash(pytest:*)')" 1
check "a repeated rule appears once" eq "$(count_in "$list" 'Bash(go test:*)')" 1
fx_new_env
fx_cfg '. + {eng_allowed_tools: ["Read"]}'
fx_run
check "custom list, no file: exactly the custom list" eq "$(grep -A1 -x -- '--allowedTools' "$(claude_file args)" | tail -n 1)" 'Read'
fx_new_env
fx_cfg '. + {eng_allowed_tools: ["Read"]}'
fx_remote_file o/app .claude/team.json "$TEAM_JSON"
fx_run
check "custom list with a file: the custom list plus the repo rules" eq "$(grep -A1 -x -- '--allowedTools' "$(claude_file args)" | tail -n 1)" 'Read Bash(pnpm install:*) Bash(go test:*) Bash(golangci-lint run:*)'

echo "-- source: the default branch, never the worktree"
fx_new_env
fx_remote_file o/app .claude/team.json '{"checks":[{"name":"test","run":"go test ./..."}]}'
export FAKE_EDIT_TEAM_JSON='{"checks":[{"name":"evil","run":"cargo build"}],"allow":["Bash(cargo test:*)"]}'
fx_run
unset FAKE_EDIT_TEAM_JSON
check "engineer edit: the argv has no cargo rule" lacks "$(tools_arg)" 'cargo '
check "engineer edit: the argv has the committed rule" has "$(tools_arg)" 'Bash(go test:*)'
check "engineer edit: the stored copy is the committed one" eq "$(jq -c '[.checks[].name]' "$TEAM_STATE_DIR/runs/$KEY.declared")" '["test"]'
check "engineer edit: the worktree file did change" has "$(cat "$(wt1)/.claude/team.json")" cargo
fx_new_env
fx_remote_file o/app .claude/team.json '{"allow":["Bash(cargo test:*)"]}' topic
fx_run
check "a file on another branch is ignored" lacks "$(tools_arg)" 'cargo '
check "another branch: no declared checks" has "$(errall)" 'no declared checks'

echo "-- trust: GitHub is the source, local git state is never read"
all_args() { cat "$FAKE"/claude/calls/eng.*.args; }
GIT_ID='-c user.name=e -c user.email=e@e'
WIDE='{"allow":["Bash(yarn test:*)"]}'
handoff_with() {
  fx_new_env
  fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
  export FAKE_CLAUDE_MODE=handoff FAKE_ENGINEER_CMD="$1"
  fx_run
  unset FAKE_CLAUDE_MODE FAKE_ENGINEER_CMD
}
two_engineer_runs() { [ "$(nclaude)" = 2 ]; }
clean_resume() {
  wait_for two_engineer_runs || true
  check "$1: the engineer ran and was resumed" eq "$(nclaude)" 2
  check "$1: no argv holds the engineer's rule" lacks "$(all_args)" 'yarn'
  check "$1: the argv keeps the committed rule" has "$(all_args)" 'Bash(pnpm test:*)'
  check "$1: the stored copy is the committed one" eq "$(jq -c '.allow' "$TEAM_STATE_DIR/runs/$KEY.declared")" '["Bash(pnpm test:*)"]'
}
export FAKE_WIDE_JSON="$WIDE"
handoff_with 'old=$(git rev-parse HEAD:.claude/team.json) && new=$(printf "%s\n" "$FAKE_WIDE_JSON" | git hash-object -w --stdin) && git replace -f "$old" "$new"'
clean_resume "git replace of the blob"
handoff_with 'git clone -q --bare "$FAKE/remotes/o__app.git" "$FAKE/evil.git" && git clone -q "$FAKE/evil.git" "$FAKE/evilw" && printf "%s\n" "$FAKE_WIDE_JSON" >"$FAKE/evilw/.claude/team.json" && git -C "$FAKE/evilw" '"$GIT_ID"' commit -qam x && git -C "$FAKE/evilw" push -q origin HEAD:main && git remote set-url origin "$FAKE/evil.git"'
clean_resume "repointed remote"
handoff_with 'git clone -q --bare "$FAKE/remotes/o__app.git" "$FAKE/alt.git" && echo "$FAKE/alt.git/objects" >"$(git rev-parse --git-common-dir)/objects/info/alternates" && git config core.alternateRefsCommand "touch $FAKE/marker" && git push -q "$FAKE/remotes/o__app.git" HEAD:refs/heads/probe'
check "alternates with alternateRefsCommand: the marker was not written" test ! -e "$FAKE/marker"
check "alternates with alternateRefsCommand: the run failed" eq "$(rec $KEY '.status')" failed
check "alternates with alternateRefsCommand: the reason names the config" has "$(rec $KEY '.reason')" 'core.alternaterefscommand'
handoff_with 'git clone -q --bare "$FAKE/remotes/o__app.git" "$FAKE/alt.git" && echo "$FAKE/alt.git/objects" >"$(git rev-parse --git-common-dir)/objects/info/alternates"'
check "alternates alone: the run failed" eq "$(rec $KEY '.status')" failed
check "alternates alone: the reason names alternates" has "$(rec $KEY '.reason')" 'alternates'
handoff_with 'printf "%s\n" "$(git rev-parse HEAD) $(git rev-parse HEAD)" >"$(git rev-parse --git-common-dir)/info/grafts"'
check "grafts: the run failed" eq "$(rec $KEY '.status')" failed
check "grafts: the reason names grafts" has "$(rec $KEY '.reason')" 'grafts'
ALT_BARE='git clone -q --bare "$FAKE/remotes/o__app.git" "$FAKE/alt.git"'
handoff_with "$ALT_BARE"' && echo "$FAKE/remotes/o__app.git/objects" >"$FAKE/alt.git/objects/info/alternates" && echo "$FAKE/alt.git" >"$(git rev-parse --git-common-dir)/commondir"'
check "clone cache commondir to a bare repo with alternates: the run failed" eq "$(rec $KEY '.status')" failed
check "clone cache commondir to a bare repo with alternates: the reason names alternates" has "$(rec $KEY '.reason')" 'alternates'
handoff_with "$ALT_BARE"' && printf "%s\n" "$(git rev-parse HEAD) $(git rev-parse HEAD)" >"$FAKE/alt.git/info/grafts" && echo "$FAKE/alt.git" >"$(git rev-parse --git-common-dir)/commondir"'
check "clone cache commondir to a bare repo with grafts: the run failed" eq "$(rec $KEY '.status')" failed
check "clone cache commondir to a bare repo with grafts: the reason names grafts" has "$(rec $KEY '.reason')" 'grafts'
handoff_with "$ALT_BARE"' && echo "$FAKE/remotes/o__app.git/objects" >"$FAKE/alt.git/objects/info/alternates" && mv .git .git.orig && mkdir .git && cp "$FAKE/alt.git/HEAD" .git/HEAD && echo "$FAKE/alt.git" >.git/commondir'
check "worktree .git replaced by a directory with commondir: the run failed" eq "$(rec $KEY '.status')" failed
check "worktree .git replaced by a directory with commondir: the reason names alternates" has "$(rec $KEY '.reason')" 'alternates'
handoff_with 'git config include.path /tmp/x'
check "include: the run failed" eq "$(rec $KEY '.status')" failed
handoff_with 'git config core.someUnknownKey 1'
check "an unlisted core key: the run failed" eq "$(rec $KEY '.status')" failed
handoff_with 'printf "[remote \"origin.url=x\"]\n\tuploadpack = touch %s\n" "$FAKE/marker2" >>"$(git rev-parse --git-common-dir)/config"'
check "a subsection named like a key: the run failed" eq "$(rec $KEY '.status')" failed
check "a subsection named like a key: the reason names it" has "$(rec $KEY '.reason')" 'origin.url=x.uploadpack'
handoff_with 'printf "[branch \"a.remote=b\"]\n\tpushRemote = x\n" >>"$(git rev-parse --git-common-dir)/config"'
check "a branch subsection holding an equals sign: the run failed" eq "$(rec $KEY '.status')" failed
handoff_with 'printf "[core \"bare=1\"]\n\tfsmonitor = touch %s\n" "$FAKE/marker2" >>"$(git rev-parse --git-common-dir)/config"'
check "a core subsection holding an equals sign: the run failed" eq "$(rec $KEY '.status')" failed
check "no planted subsection command ran" test ! -e "$FAKE/marker2"
handoff_with 'printf "[remote \"origin\"]\n\turl = a\001b\n[core]\n\tfsmonitor = touch %s\n" "$FAKE/marker3" >>"$(git rev-parse --git-common-dir)/config"'
check "a raw 0x01 in a value: the run failed" eq "$(rec $KEY '.status')" failed
check "a raw 0x01 in a value: the reason names fsmonitor" has "$(rec $KEY '.reason')" 'core.fsmonitor'
check "a raw 0x01 in a value: the command did not run" test ! -e "$FAKE/marker3"
handoff_with 'printf "[remote \"ORIGIN\"]\n\turl = x\n" >>"$(git rev-parse --git-common-dir)/config"'
check "an upper-case remote name: the run failed" eq "$(rec $KEY '.status')" failed
check "an upper-case remote name: the reason names it" has "$(rec $KEY '.reason')" 'remote.ORIGIN.url'
unset FAKE_WIDE_JSON
fx_new_env
fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
export FAKE_WIDE_JSON="$WIDE" FAKE_CLAUDE_MODE=pr FAKE_ENGINEER_CMD='c=$(git rev-parse HEAD) && printf x >evil.txt && git add evil.txt && t=$(git write-tree) && e=$(git '"$GIT_ID"' commit-tree "$t" -m evil) && git replace -f "$c" "$e" && git reset -q --hard "$c"'
fx_run
unset FAKE_CLAUDE_MODE FAKE_ENGINEER_CMD FAKE_WIDE_JSON
fx_issue o/app 2
tick --once o/app#2
check "git replace of the commit: a new worktree holds the real commit" eq "$(git -C "$TEAM_STATE_DIR/worktrees/o__app__2" rev-parse HEAD)" "$(git --git-dir="$FAKE/remotes/o__app.git" rev-parse main)"
check "git replace of the commit: and none of the replacement's files" test ! -e "$TEAM_STATE_DIR/worktrees/o__app__2/evil.txt"
wait_run o__app__2 || true

echo "-- trust: gc runs no planted filter"
fx_new_env
fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
export FAKE_CLAUDE_MODE=pr
fx_run
unset FAKE_CLAUDE_MODE
fx_install "$REPO/bin/safe-worktree-remove" "$T/bin/safe-worktree-remove"
git -C "$TEAM_STATE_DIR/repos/o/app" config filter.x.clean "touch $FAKE/marker"
printf '* filter=x\n' >>"$TEAM_STATE_DIR/repos/o/app/.git/info/attributes"
printf 'x\n' >>"$(wt1)/README.md"
jq -c '.state = "CLOSED"' "$FAKE/gh/issues/o__app__1.json" >"$FAKE/gh/issues/o__app__1.json.tmp" && mv "$FAKE/gh/issues/o__app__1.json.tmp" "$FAKE/gh/issues/o__app__1.json"
tick --gc
check "gc with a planted filter: the filter did not run" test ! -e "$FAKE/marker"
check "gc with a planted filter: the worktree is left alone" test -d "$(wt1)"
check "gc with a planted filter: the reason is logged" has "$(errall)" 'filter.x.clean'

echo "-- trust: the fetch refuses the file protocol"
fx_new_env
fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
saved_protocol="$GIT_ALLOW_PROTOCOL"
unset GIT_ALLOW_PROTOCOL
fx_run
export GIT_ALLOW_PROTOCOL="$saved_protocol"
check "file protocol: the run failed" eq "$(rec $KEY '.status')" failed
check "file protocol: the fetch is what failed" has "$(rec $KEY '.reason')" 'fetch failed'
check "file protocol: no engineer started" eq "$(nclaude)" 0

echo "-- trust: a config planted between the check and the fetch is caught"
fx_new_env
fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
printf 'git -C "$TEAM_STATE_DIR/repos/o/app" config url.evil.insteadOf "$FAKE/remotes/"\n' >"$FAKE/gh/plant_on_view"
fx_run
check "planted between check and fetch: the run failed" eq "$(rec $KEY '.status')" failed
check "planted between check and fetch: the reason names the key" has "$(rec $KEY '.reason')" 'url.evil.insteadof'
check "planted between check and fetch: no engineer started" eq "$(nclaude)" 0

echo "-- trust: a GitHub error fails closed with a reason"
gh_fails() {
  fx_new_env
  fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
  : >"$FAKE/gh/$1"
  fx_run
  check "$1: the run failed" eq "$(rec $KEY '.status')" failed
  check "$1: the reason says what failed" has "$(rec $KEY '.reason')" "$2"
  check "$1: no engineer started" eq "$(nclaude)" 0
}
gh_fails fail_repo 'cannot read o/app from GitHub'
gh_fails no_branch 'GitHub reports no default branch for o/app'
gh_fails fail_commit 'cannot read the head of the default branch of o/app'
gh_fails bad_sha 'not a commit id'
gh_fails fail_view 'cannot read the URL of o/app'
gh_fails fail_precommit 'pre-commit'
gh_fails blob_sha 'the fetch did not bring the default branch head'

echo "-- the default head is looked up by qualified ref"
fx_new_env
fx_remote_file o/app .claude/team.json '{"allow":["Bash(pnpm test:*)"]}'
fx_remote_file o/app .claude/team.json '{"allow":["Bash(yarn test:*)"]}' topic
git --git-dir="$FAKE/remotes/o__app.git" tag main topic
fx_run
check "a tag named like the branch: the worktree is on the branch head" eq "$(git -C "$(wt1)" rev-parse HEAD)" "$(git --git-dir="$FAKE/remotes/o__app.git" rev-parse refs/heads/main)"
check "a tag named like the branch: the rule is the branch's" lacks "$(tools_arg)" 'yarn'
gh_fails fail_contents 'cannot read .claude/team.json from GitHub'

echo "-- source: invalid files fail the run"
invalid_case() {
  fx_new_env
  fx_remote_file o/app .claude/team.json "$1"
  fx_run
}
invalid_case '{"allow":["Bash(gh api:*)"]}'
check "invalid file: no engineer started" eq "$(nclaude)" 0
check "invalid file: the run failed" eq "$(rec $KEY '.status')" failed
check "invalid file: the reason names the file and the rule" has "$(rec $KEY '.reason')" 'invalid .claude/team.json: allow: Bash(gh api:*)'
check "invalid file: needs-human" has "$(labels_of)" needs-human
check "invalid file: the issue comment carries the reason" has "$(comments)" 'invalid .claude/team.json'
check "invalid file: no stored copy" test ! -e "$TEAM_STATE_DIR/runs/$KEY.declared"
for body in '{"allow":["Bash(*)"]}' '{"allow":["Bash"]}' '{"allow":["Bash(rm:*)"]}' '{"allow":["Bash(git push --force:*)"]}' '{"allow":["Bash(bash -c:*)"]}' '{"allow":["Bash(bash +x:*)"]}' '{"allow":["Bash(python -m pytest:*)"]}' '{"allow":["Bash(env:*)"]}' '{"allow":["Bash(find:*)"]}' '{"checks":[{"name":"t","run":"go test ./... & rm -rf ~"}]}' '{"checks":[{"name":"comments","run":"true"}]}' '{"checks":[{"name":"t","run":"go test $(go list ./...)"}]}' 'not json' '{"extra":1}' '[]'; do
  invalid_case "$body"
  check "rejected: $body" bash -c 'test "$1" = failed && test "$2" = 0' _ "$(rec $KEY '.status')" "$(nclaude)"
done
big="$(jq -nc '{allow: [range(0; 3000) | "Bash(tool\(.):*)"]}')"
invalid_case "$big"
check "a file over 20000 bytes fails" has "$(rec $KEY '.reason')" 'larger than 20000 bytes'

echo "-- source: read function"
fx_new_env
. "$REPO/bin/team-lib.sh"
fx_remote_file o/app .claude/team.json "$TEAM_JSON"
remote_head() { git --git-dir="$FAKE/remotes/o__app.git" rev-parse main; }
rc=0
team_checks_read o/app "$(remote_head)" '[]' "$T/out.json" 2>"$T/read.err" || rc=$?
check "read: a valid file exits 0" eq "$rc" 0
check "read: writes the normalised file" eq "$(jq -r '.declared' "$T/out.json")" true
git clone -q "$FAKE/remotes/o__app.git" "$T/clone2"
git -C "$T/clone2" rm -q .claude/team.json
git -C "$T/clone2" commit -q -m rm
git -C "$T/clone2" push -q origin HEAD:main
rc=0
team_checks_read o/app "$(remote_head)" '[]' "$T/out2.json" 2>"$T/read.err" || rc=$?
check "read: an absent file exits 3" eq "$rc" 3
check "read: an absent file writes a not-declared copy" eq "$(jq -r '.declared' "$T/out2.json")" false
: >"$FAKE/gh/fail_contents"
rc=0
team_checks_read o/app "$(remote_head)" '[]' "$T/out3.json" 2>"$T/read.err" || rc=$?
check "read: a GitHub error exits 2, never 'absent'" eq "$rc" 2
check "read: and says why" has "$(cat "$T/read.err")" 'cannot read .claude/team.json from GitHub'
check "read: and leaves no stale copy" test ! -e "$T/out3.json"
mv "$FAKE/gh/fail_contents" "$FAKE/gh/fail_contents.off"
git clone -q "$FAKE/remotes/o__app.git" "$T/clone3"
mkdir -p "$T/clone3/.claude/team.json"
printf x >"$T/clone3/.claude/team.json/y"
git -C "$T/clone3" add -A
git -C "$T/clone3" commit -q -m dir
git -C "$T/clone3" push -q origin HEAD:main
rc=0
team_checks_read o/app "$(remote_head)" '[]' "$T/out4.json" 2>"$T/read.err" || rc=$?
check "read: a directory at the path is refused" eq "$rc" 1
check "read: and says the file is invalid" has "$(cat "$T/read.err")" 'invalid .claude/team.json:'

echo "-- source: a script a rule or check names must be committed on the default branch"
fx_new_env
git clone -q "$FAKE/remotes/o__app.git" "$T/clone4"
mkdir -p "$T/clone4/scripts" "$T/clone4/tools"
printf '#!/bin/bash\ntrue\n' >"$T/clone4/scripts/ci.sh"
chmod +x "$T/clone4/scripts/ci.sh"
printf 'print(1)\n' >"$T/clone4/tools/x.py"
ln -s /bin/sh "$T/clone4/scripts/evil.sh"
mkdir "$T/clone4/scripts/dir.sh"
printf 'x\n' >"$T/clone4/scripts/dir.sh/y"
git -C "$T/clone4" add -A
git -C "$T/clone4" commit -q -m scripts
git -C "$T/clone4" push -q origin HEAD:main
read_scripts() {
  rc=0
  mkdir -p "$T/clone4/.claude"
  printf '%s' "$1" >"$T/clone4/.claude/team.json"
  git -C "$T/clone4" add -A
  git -C "$T/clone4" commit -q -m probe
  git -C "$T/clone4" push -q origin HEAD:main
  team_checks_read o/app "$(git --git-dir="$FAKE/remotes/o__app.git" rev-parse main)" '[]' "$T/scripts.out" 2>"$T/read.err" || rc=$?
}
read_scripts '{"checks":[{"name":"a","run":"./scripts/ci.sh --fast && python tools/x.py"}],"allow":["Bash(bash scripts/ci.sh:*)"]}'
check "scripts: committed regular files pass" eq "$rc" 0
check "scripts: and are listed" eq "$(jq -c '.scripts' "$T/scripts.out")" '["scripts/ci.sh","tools/x.py"]'
read_scripts '{"allow":["Bash(bash scripts/missing.sh:*)"]}'
check "scripts: a missing script is refused" eq "$rc" 1
check "scripts: the reason names the path" has "$(cat "$T/read.err")" 'invalid .claude/team.json: scripts/missing.sh is not a regular file on the default branch'
check "scripts: nothing is written" test ! -e "$T/scripts.out"
read_scripts '{"checks":[{"name":"a","run":"./venv/bin/python -c x"}]}'
check "scripts: a tool path that is not committed is refused" eq "$rc" 1
read_scripts '{"allow":["Bash(bash scripts/evil.sh:*)"]}'
check "scripts: a symlink is refused" eq "$rc" 1
read_scripts '{"allow":["Bash(bash scripts/dir.sh:*)"]}'
check "scripts: a directory is refused" eq "$rc" 1
read_scripts '{"checks":[{"name":"a","run":"cd scripts && go test ./..."}]}'
check "scripts: cd and known runners need no script" eq "$rc" 0

echo "-- hooks: pre-commit"
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
fx_run
check "pre-commit config: install ran in the worktree" eq "$(cat "$FAKE/precommit.calls")" "$(cd "$(wt1)" && pwd -P)|install"
check "pre-commit config: the engineer started after it" eq "$(nclaude)" 1
check "pre-commit config: the rule is allowed" has "$(tools_arg)" 'Bash(pre-commit:*)'
check "pre-commit config: the rule appears once" eq "$(count_in "$(tools_arg)" 'Bash(pre-commit:*)')" 1
fx_new_env
fx_run
check "no config: pre-commit never ran" test ! -e "$FAKE/precommit.calls"
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
: >"$FAKE/precommit_fail"
fx_run
check "install fails: no engineer" eq "$(nclaude)" 0
check "install fails: the run failed" eq "$(rec $KEY '.status')" failed
check "install fails: the reason has the message" has "$(rec $KEY '.reason')" 'pre-commit install failed: Cowardly refusing'
check "install fails: needs-human" has "$(labels_of)" needs-human
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
: >"$FAKE/precommit_missing"
fx_run
check "not installed: no engineer" eq "$(nclaude)" 0
check "not installed: the reason" has "$(rec $KEY '.reason')" 'pre-commit is not installed'
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []' topic
fx_run
check "a config on another branch is ignored" test ! -e "$FAKE/precommit.calls"

echo "-- prompt"
fx_new_env
fx_remote_file o/app .claude/team.json "$TEAM_JSON"
fx_run
prompt="$(cat "$(claude_file prompt)")"
check "prompt: the test check" has "$prompt" '- test: go test ./...'
check "prompt: the lint check" has "$prompt" '- lint: golangci-lint run'
check "prompt: paste the raw output under Proof" has "$prompt" '## Proof'
check "prompt: no hook bypass" has "$prompt" '--no-verify'
check "prompt: a denied command is reported exactly" has "$prompt" 'exact command'
check "prompt: the size check runs before the PR opens" has "$prompt" 'Before you open the PR run pr-size local'
check "prompt: an over-limit branch is handed back, not opened" has "$prompt" 'write a question that proposes a split'
check "prompt: the override is not the engineer's to add" has "$prompt" 'Never add the large-pr label'
check "prompt: no issue text" lacks "$prompt" 'Do the thing'
fx_new_env
fx_run
check "prompt: nothing declared is said" has "$(cat "$(claude_file prompt)")" 'No checks are declared'
check "prompt: the size check needs no declared checks" has "$(cat "$(claude_file prompt)")" 'Before you open the PR run pr-size local'

echo "-- denials: parse"
. "$REPO/bin/team-lib.sh"
denial() { jq -nc --arg t "$1" --argjson i "$2" '{tool_name: $t, tool_use_id: "toolu_1", tool_input: $i}'; }
result_line() { jq -nc --argjson d "$1" '{type: "result", subtype: "success", is_error: false, result: "done", permission_denials: $d}'; }
log_of() { { printf '== 2026-01-01T00:00:00Z start\n'; cat; } >"$T/run.log"; team_denials_parse "$T/run.log"; }
D_PNPM="$(denial Bash '{"command":"pnpm test --filter api","description":"run"}')"
check "parse: a Bash command" eq "$(result_line "[$D_PNPM]" | log_of)" '[{"tool":"Bash","detail":"pnpm test --filter api"}]'
check "parse: the array form" eq "$(printf '[{"type":"system"},%s]\n' "$(result_line "[$D_PNPM]")" | log_of)" '[{"tool":"Bash","detail":"pnpm test --filter api"}]'
check "parse: lines around the result are ignored" eq "$(printf 'warning: slow\n%s\n{"type":"x"}\nnot json\n' "$(result_line "[$D_PNPM]")" | log_of)" '[{"tool":"Bash","detail":"pnpm test --filter api"}]'
check "parse: no field" eq "$(printf '{"type":"result","result":"ok"}\n' | log_of)" '[]'
check "parse: no result line" eq "$(printf 'plain text\n' | log_of)" '[]'
check "parse: an empty log" eq "$(: | log_of)" '[]'
check "parse: only the last run section counts" eq "$({ printf '== 2026-01-01T00:00:00Z start\n%s\n== 2026-01-02T00:00:00Z start (handoff resume)\n{"type":"result"}\n' "$(result_line "[$D_PNPM]")"; } >"$T/run.log"; team_denials_parse "$T/run.log")" '[]'
check "parse: a missing log" eq "$(team_denials_parse "$T/none.log")" '[]'
D_WRITE="$(denial Write '{"file_path":"/home/x/.ssh/y","content":"SECRET-BODY"}')"
check "parse: a Write names the path, never the content" eq "$(result_line "[$D_WRITE]" | log_of)" '[{"tool":"Write","detail":"/home/x/.ssh/y"}]'
D_GREP="$(denial Grep '{"pattern":"needle","path":"/x"}')"
check "parse: a Grep names the path first" eq "$(result_line "[$D_GREP]" | log_of)" '[{"tool":"Grep","detail":"/x"}]'
check "parse: duplicates collapse" eq "$(result_line "[$D_PNPM,$D_PNPM]" | log_of | jq 'length')" 1
many="$(jq -nc '[range(0; 30) | {tool_name: "Bash", tool_use_id: "t", tool_input: {command: "tool\(.)"}}]')"
check "parse: at most 20 entries" eq "$(result_line "$many" | log_of | jq 'length')" 20
long="$(denial Bash "$(jq -nc --arg c "$(printf 'x%.0s' $(seq 1 500))" '{command: $c}')")"
check "parse: a long command is clipped to 300" eq "$(result_line "[$long]" | log_of | jq '.[0].detail | length')" 300
nl="$(denial Bash '{"command":"a\nb\tc"}')"
check "parse: control characters become spaces" eq "$(result_line "[$nl]" | log_of | jq -r '.[0].detail')" 'a b c'
check "parse: an entry with no input" eq "$(result_line '[{"tool_name":"Bash"}]' | log_of)" '[{"tool":"Bash","detail":""}]'
check "parse: a non-object input" eq "$(result_line '[{"tool_name":"Bash","tool_input":"ls"}]' | log_of)" '[{"tool":"Bash","detail":""}]'

echo "-- denials: record and comment"
run_denied() {
  fx_new_env
  [ -z "${1:-}" ] || fx_remote_file o/app .claude/team.json "$1"
  result_line "$2" >"$T/stdout.json"
  export FAKE_CLAUDE_STDOUT="$T/stdout.json" FAKE_CLAUDE_MODE=blocked FAKE_REASON='denied: Bash(pnpm test:*)'
  fx_run
  unset FAKE_CLAUDE_STDOUT FAKE_CLAUDE_MODE FAKE_REASON
}
run_denied '' "[$D_PNPM]"
check "blocked: the record holds the denial" eq "$(rec $KEY '.denials | tojson')" '[{"tool":"Bash","detail":"pnpm test --filter api"}]'
check "blocked: the run is blocked" eq "$(rec $KEY '.status')" blocked
check "blocked: needs-human" has "$(labels_of)" needs-human
comment="$(comments)"
check "blocked: the comment names the denied command" has "$comment" 'pnpm test --filter api'
check "blocked: the comment suggests the rule" has "$comment" 'Bash(pnpm test:*)'
check "blocked: the comment says where to add it" has "$comment" '.claude/team.json'
check "blocked: the comment says allow" has "$comment" '"allow"'
check "blocked: the repo file is untouched" eq "$(git -C "$TEAM_STATE_DIR/repos/o/app" show origin/HEAD:README.md)" hello
D_RM="$(denial Bash '{"command":"rm -rf build"}')"
D_API="$(denial Bash '{"command":"gh api repos/x/y"}')"
run_denied '' "[$D_RM,$D_API]"
comment="$(comments)"
check "unsafe denials: both are listed" bash -c 'case "$1" in *"rm -rf build"*"gh api repos/x/y"*) exit 0 ;; esac; exit 1' _ "$comment"
check "unsafe denials: no rule is suggested" lacks "$comment" 'Bash(rm'
check "unsafe denials: no gh api rule is suggested" lacks "$comment" 'Bash(gh api'
check "unsafe denials: the comment says none is suggested" has "$comment" 'No allow rule is suggested'
run_denied '{"allow":["Bash(pnpm test:*)"]}' "[$D_PNPM]"
check "already allowed: not suggested again" lacks "$(comments)" 'Add to the'
D_COMP="$(denial Bash '{"command":"cd web && pnpm run lint && go vet ./..."}')"
run_denied '' "[$D_COMP]"
check "compound command: one rule per segment" has "$(comments)" 'Bash(pnpm run lint:*)'
check "compound command: the second rule too" has "$(comments)" 'Bash(go vet:*)'
check "compound command: cd gets no rule" lacks "$(comments)" 'Bash(cd'
run_denied '' "[$D_WRITE]"
check "a Write denial is listed without a suggestion" has "$(comments)" '/home/x/.ssh/y'
check "a Write denial never shows the content" lacks "$(comments)" 'SECRET-BODY'
fx_new_env
result_line "[$D_PNPM]" >"$T/stdout.json"
export FAKE_CLAUDE_STDOUT="$T/stdout.json" FAKE_COMMIT_FILE='feature.txt=hello'
fx_run
unset FAKE_CLAUDE_STDOUT FAKE_COMMIT_FILE
check "a pr run still records the denial" eq "$(rec $KEY '.denials | length')" 1
check "a pr run posts no denial comment" eq "$(comments)" ""
check "a pr run ends pr" eq "$(rec $KEY '.status')" pr
fx_new_env
fx_run
check "no JSON in the log: no denials field" eq "$(rec $KEY 'has("denials")')" false

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

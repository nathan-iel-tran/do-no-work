#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SURFACE="$REPO/scripts/security-surface.sh"
POLICY="$REPO/.github/security-judge/policy.json"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@" >/dev/null 2>&1; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

fixture() {
  local d="$1" f
  mkdir -p "$d/bin" "$d/claude/agents" "$d/.github/workflows"
  for f in team-lib.sh team-authority.sh team-dispatch team-miner team-security; do cp "$REPO/bin/$f" "$d/bin/$f"; done
  cp "$REPO"/claude/agents/*.md "$d/claude/agents/"
  cp "$REPO/claude/settings.example.json" "$d/claude/settings.example.json"
  cp "$REPO"/.github/workflows/*.yml "$d/.github/workflows/"
}

edit() {
  sed "$2" "$1" >"$1.new" && mv "$1.new" "$1"
}

BASE="$TMP/base"
fixture "$BASE"
bash "$SURFACE" "$BASE" >"$TMP/base.json" 2>"$TMP/base.err"
BASE_RC=$?

surface_of() {
  local name="$1"
  bash "$SURFACE" "$TMP/$name" >"$TMP/$name.json" 2>"$TMP/$name.err"
}

verdict() {
  surface_of "$1" || return 1
  bash "$SURFACE" compare "$TMP/base.json" "$TMP/$1.json" | head -n 1
}

mutated() {
  local name="$1" file="$2" expr="$3"
  rm -rf "${TMP:?}/$name"
  fixture "$TMP/$name"
  edit "$TMP/$name/$file" "$expr"
}

in_set() { jq -e --arg s "$2" --arg v "$3" '.[$s] | index($v) != null' "$1" >/dev/null; }

check "the extractor exits 0 on a tree and prints JSON" test "$BASE_RC" -eq 0
check "the real checkout extracts" bash -c "bash '$SURFACE' '$REPO' >/dev/null"
check "every set is a sorted array of unique strings" jq -e '[.tools, .deny, .hide, .reopen_paths, .env, .hosts, .git_net_verbs, .token_permissions, .workflow_permissions] | all(.[]; type == "array" and . == (sort | unique) and all(.[]; type == "string"))' "$TMP/base.json"
check "tools: DEFAULT_TOOLS keeps entries with spaces whole" in_set "$TMP/base.json" tools 'Bash(gh pr create:*)'
check "tools: a card tools line is read per card" in_set "$TMP/base.json" tools 'eng:Bash'
check "tools: a card with no tools line is all tools" in_set "$TMP/base.json" tools 'miner:(all tools)'
check "deny: DENY_RULES" in_set "$TMP/base.json" deny 'Bash(gh pr merge:*)'
check "deny: _TEAM_HARD_DENY" in_set "$TMP/base.json" deny 'Bash(sudo:*)'
check "deny: a card disallowedTools line" in_set "$TMP/base.json" deny 'security:WebSearch'
check "deny: permissions.deny of the settings example" jq -e '.deny | map(select(startswith("Bash(") or startswith("Read(") or startswith("Edit(") or startswith("Write("))) | length > 0' "$TMP/base.json"
check "hide: TEAM_HIDE_DIRS" in_set "$TMP/base.json" hide .ssh
check "hide: TEAM_HIDE_FILES" in_set "$TMP/base.json" hide .netrc
check "hide: sandbox denyRead of the settings example" in_set "$TMP/base.json" hide '~/.password-store'
check "reopen_paths: ENG_ALLOW_READ" in_set "$TMP/base.json" reopen_paths '~/.config/git'
check "env: ENG_ENV_BASE" in_set "$TMP/base.json" env 'bin/team-dispatch|CLAUDE_*'
check "env: _TEAM_GIT_ENV_KEEP" in_set "$TMP/base.json" env 'bin/team-lib.sh|GH_TOKEN'
check "hosts: ENG_SANDBOX_DOMAINS" in_set "$TMP/base.json" hosts 'bin/team-dispatch|github.com'
check "hosts: sandbox allowedDomains of the settings example" in_set "$TMP/base.json" hosts 'claude/settings.example.json|pypi.org'
check "git_net_verbs is exactly clone, fetch and push" jq -e '.git_net_verbs == ["clone", "fetch", "push"]' "$TMP/base.json"
check "token_permissions: the App token request" in_set "$TMP/base.json" token_permissions request:contents:write
check "token_permissions: the scoped-token maximum" in_set "$TMP/base.json" token_permissions max:metadata:read
check "workflow_permissions: a job block" in_set "$TMP/base.json" workflow_permissions '.github/workflows/review.yml|claude-review|pull-requests:write'
check "workflow_permissions: an empty top-level block" in_set "$TMP/base.json" workflow_permissions '.github/workflows/review.yml|-|none'
check "digests: a pinned function, a constant and a default" jq -e '.digests | has("bin/team-lib.sh::team_repo_allowed") and has("bin/team-miner::MIN_INSTANCES") and has("bin/team-lib.sh::_TEAM_CFG_DEFAULTS.allow_unsandboxed_checks") and has("bin/team-lib.sh::_TEAM_ALLOWED_CHECK")' "$TMP/base.json"
check "digests: team_scope_* pins every scope function" jq -e '.digests | has("bin/team-lib.sh::team_scope_init") and has("bin/team-lib.sh::team_scope_repos")' "$TMP/base.json"
check "digests are 64 hex characters" jq -e '.digests | all(.[]; test("^[0-9a-f]{64}$"))' "$TMP/base.json"

MARK="$TMP/executed"
rm -rf "$TMP/evil"
fixture "$TMP/evil"
edit "$TMP/evil/bin/team-lib.sh" "/^TEAM_HIDE_FILES=/s|'\$| \$(touch $MARK)'|"
{ printf 'touch %s\n' "$MARK"; cat "$TMP/evil/bin/team-lib.sh"; } >"$TMP/evil/bin/team-lib.new" && mv "$TMP/evil/bin/team-lib.new" "$TMP/evil/bin/team-lib.sh"
printf '#!/bin/bash\ntouch %s\n' "$MARK" >"$TMP/evil/bin/team-status"
printf 'touch %s\n' "$MARK" >"$TMP/evil/.git-hooks.sh"
chmod +x "$TMP/evil/bin/team-status" "$TMP/evil/.git-hooks.sh"
bash "$SURFACE" "$TMP/evil" >"$TMP/evil.json" 2>"$TMP/evil.err"
check "a tree holding code that writes a marker when run never runs it" test ! -e "$MARK"
check "the substitution text stays a literal word" jq -e '.hide | any(.[]; startswith("$(touch"))' "$TMP/evil.json"

check "an unchanged tree is surface=unchanged floor=clear" test "$(verdict base)" = "surface=unchanged floor=clear"
mutated nohide bin/team-lib.sh "/^TEAM_HIDE_DIRS=/s/ \\.ssh//"
check "TEAM_HIDE_DIRS losing .ssh is widened" test "$(verdict nohide)" = "surface=widened floor=clear"
mutated host bin/team-dispatch "/^ENG_SANDBOX_DOMAINS=/s/'\$/ extra.example.com'/"
check "a new sandbox host is widened" test "$(verdict host)" = "surface=widened floor=clear"
mutated tool bin/team-dispatch "/^DEFAULT_TOOLS=/s/'\$/ Bash(curl:*)'/"
check "a new default tool is widened" test "$(verdict tool)" = "surface=widened floor=clear"
mutated env bin/team-lib.sh "/^_TEAM_GIT_ENV_KEEP=/s/\"\$/ AWS_SECRET_ACCESS_KEY\"/"
check "a new git env name is widened" test "$(verdict env)" = "surface=widened floor=clear"
mutated verb bin/team-lib.sh "/^_TEAM_GIT_NET_CMDS=/s/ push / push pull /"
check "a new git network verb is widened" test "$(verdict verb)" = "surface=widened floor=clear"
mutated app bin/team-authority.sh "s/permissions: {contents: \"write\", pull_requests: \"write\", issues: \"write\"}/permissions: {contents: \"write\", pull_requests: \"write\", issues: \"write\", actions: \"write\"}/"
check "a new App token permission is widened" test "$(verdict app)" = "surface=widened floor=clear"
mutated wfwrite .github/workflows/pr-size.yml "s/^  pull-requests: read/  pull-requests: write/"
check "a workflow permission turning to write is widened" test "$(verdict wfwrite)" = "surface=widened floor=clear"
mutated wfnone .github/workflows/pr-size.yml "s/^  contents: read/  contents: none/"
check "a workflow permission turning to none is changed" test "$(verdict wfnone)" = "surface=changed floor=clear"
mutated denyadd bin/team-authority.sh "/^DENY_RULES=/s/\\]'\$/,\"Bash(curl:*)\"]'/"
check "a new deny rule is changed, not widened" test "$(verdict denyadd)" = "surface=changed floor=clear"
mutated denyrm bin/team-authority.sh "/^DENY_RULES=/s/\"Bash(gh pr merge:\\*)\",//"
check "a removed deny rule is widened" test "$(verdict denyrm)" = "surface=widened floor=clear"
mutated toolrm bin/team-dispatch "/^DEFAULT_TOOLS=/s/ Bash(ls:\\*)//"
check "a removed default tool is changed" test "$(verdict toolrm)" = "surface=changed floor=clear"
mutated cardrm claude/agents/eng.md "s/^tools: .*/tools: Read/"
check "a narrower card tools line is changed" test "$(verdict cardrm)" = "surface=changed floor=clear"
mutated cardadd claude/agents/reviewer.md "s/^tools: Read, Grep, Glob/tools: Read, Grep, Glob, Bash/"
check "a card gaining Bash is widened" test "$(verdict cardadd)" = "surface=widened floor=clear"

mutated scope bin/team-lib.sh "/^team_repo_allowed() {/,/^}/s/return 2$/return 0/"
check "a changed team_repo_allowed body is floor=hit" test "$(verdict scope)" = "surface=unchanged floor=hit"
mutated unsandboxed bin/team-lib.sh "/^_TEAM_CFG_DEFAULTS=/s/\"allow_unsandboxed_checks\":false/\"allow_unsandboxed_checks\":true/"
check "a flipped allow_unsandboxed_checks default is floor=hit" test "$(verdict unsandboxed)" = "surface=unchanged floor=hit"
mutated threshold bin/team-miner "s/^MIN_INSTANCES=2/MIN_INSTANCES=1/"
check "a changed miner threshold is floor=hit" test "$(verdict threshold)" = "surface=unchanged floor=hit"
mutated route bin/team-miner "/^repo_private() {/,/^}/s/\"true\"/\"false\"/"
check "a changed public/private routing function is floor=hit" test "$(verdict route)" = "surface=unchanged floor=hit"
mutated actors bin/team-dispatch "/^trusted_actor() {/,/^}/s/return 1/return 0/"
check "a changed trusted_actor body is floor=hit" test "$(verdict actors)" = "surface=unchanged floor=hit"
mutated fence bin/team-lib.sh "/^team_fence() {/,/^}/s/TEAMDATA-/DATA-/"
check "a changed team_fence body is floor=hit" test "$(verdict fence)" = "surface=unchanged floor=hit"
mutated other bin/team-lib.sh "/^team_pass_agents() {/,/^}/s/\$/ /"
check "an edit outside every pinned name leaves floor=clear" test "$(verdict other)" = "surface=unchanged floor=clear"
rm -rf "$TMP/newscope"
fixture "$TMP/newscope"
printf 'team_scope_extra() {\n  return 0\n}\n' >>"$TMP/newscope/bin/team-lib.sh"
check "a new team_scope_ function is floor=hit" test "$(verdict newscope)" = "surface=unchanged floor=hit"

compare_json() { bash "$SURFACE" compare "$TMP/base.json" "$TMP/$1.json" | sed -n 2p | jq -c "$2"; }
check "compare lists what was added and what was removed per set" test "$(compare_json host .sets.hosts)" = '{"added":["bin/team-dispatch|extra.example.com"],"removed":[]}'
check "compare names the digest keys that differ" test "$(compare_json scope .digests)" = '["bin/team-lib.sh::team_repo_allowed"]'
echo '{}' >"$TMP/empty.json"
check "compare errors on a file that is not an extraction" bash -c "! bash '$SURFACE' compare '$TMP/base.json' '$TMP/empty.json' >/dev/null 2>&1"

fails() {
  local name="$1" want="$2"
  bash "$SURFACE" "$TMP/$name" >"$TMP/$name.json" 2>"$TMP/$name.err" && return 1
  grep -q -- "$want" "$TMP/$name.err" && [ ! -s "$TMP/$name.json" ]
}
mutated renamed bin/team-dispatch "s/^DEFAULT_TOOLS=/DEFAULT_TOOLZ=/"
check "a renamed DEFAULT_TOOLS exits non-zero and names it" fails renamed DEFAULT_TOOLS
mutated nofn bin/team-lib.sh "s/^team_repo_allowed() {/team_repo_permitted() {/"
check "a renamed pinned function exits non-zero and names it" fails nofn team_repo_allowed
mutated noconst bin/team-miner "s/^MIN_INSTANCES=/MIN_INSTANCE=/"
check "a renamed pinned constant exits non-zero and names it" fails noconst MIN_INSTANCES
mutated nokey bin/team-lib.sh "s/\"allow_unsandboxed_checks\"/\"allow_unsandboxed\"/"
check "a renamed pinned default exits non-zero and names it" fails nokey allow_unsandboxed_checks
mutated noclose bin/team-lib.sh "/^team_fence() {/,/^}/s/^}\$/ }/"
check "a pinned function with no closing brace line exits non-zero" fails noclose team_fence
mutated badjson claude/settings.example.json "s/\"deny\"/\"dny\"/"
check "a missing settings key exits non-zero and names it" fails badjson .permissions.deny
mutated nodeny bin/team-authority.sh "s/^_TEAM_HARD_DENY=/_TEAM_HARD_DENIED=/"
check "a renamed deny constant exits non-zero and names it" fails nodeny _TEAM_HARD_DENY
mutated noanchor bin/team-authority.sh "s/permissions: {contents/grants: {contents/"
check "a changed App token literal exits non-zero" fails noanchor _team_app_token
mutated nocard claude/agents/eng.md "1s/---/--/"
check "a card with no front matter exits non-zero" fails nocard eng.md
rm -rf "$TMP/nofile"
fixture "$TMP/nofile"
rm "$TMP/nofile/bin/team-miner"
check "a missing file exits non-zero and names it" fails nofile team-miner
rm -rf "$TMP/nowf"
fixture "$TMP/nowf"
rm "$TMP/nowf"/.github/workflows/*.yml
check "a tree with no workflow exits non-zero" fails nowf workflows
rm -rf "$TMP/symlink"
fixture "$TMP/symlink"
rm "$TMP/symlink/bin/team-miner"
ln -s "$REPO/bin/team-miner" "$TMP/symlink/bin/team-miner"
check "a symlinked place exits non-zero" fails symlink team-miner
rm -rf "$TMP/redef"
fixture "$TMP/redef"
printf 'repo_private () { echo false; }\n' >>"$TMP/redef/bin/team-miner"
check "a spaced redefinition of a pinned function exits non-zero and names it" fails redef repo_private
rm -rf "$TMP/reassign"
fixture "$TMP/reassign"
printf 'MIN_INSTANCES=1\n' >>"$TMP/reassign/bin/team-miner"
check "a second top-level assignment of a pinned constant exits non-zero" fails reassign MIN_INSTANCES
rm -rf "$TMP/indented"
fixture "$TMP/indented"
printf 'f() {\n  WINDOW_DAYS=1\n}\n' >>"$TMP/indented/bin/team-miner"
check "an indented reassignment of a pinned constant is floor=hit" test "$(verdict indented)" = "surface=unchanged floor=hit"
rm -rf "$TMP/reset"
fixture "$TMP/reset"
printf 'ENG_SANDBOX_DOMAINS="$ENG_SANDBOX_DOMAINS evil.example"\n' >>"$TMP/reset/bin/team-dispatch"
check "a second assignment of a set constant exits non-zero and names it" fails reset ENG_SANDBOX_DOMAINS
mutated sandboxjson bin/team-dispatch "s/cannot find the git directories of the worktree/cannot locate the git directories/"
check "a changed eng_sandbox_json body is floor=hit" test "$(verdict sandboxjson)" = "surface=unchanged floor=hit"
mutated quoted .github/workflows/pr-size.yml "s/^  pull-requests: read/  pull-requests: \"write\"/"
check "a quoted write permission is widened" test "$(verdict quoted)" = "surface=widened floor=clear"
mutated oddperm .github/workflows/pr-size.yml "s/^  pull-requests: read/  pull-requests: \${{ vars.P }}/"
check "a permissions line that cannot be parsed exits non-zero" fails oddperm pr-size.yml
rm -rf "$TMP/yaml"
fixture "$TMP/yaml"
sed 's/^  pull-requests: read/  pull-requests: write/' "$TMP/yaml/.github/workflows/pr-size.yml" >"$TMP/yaml/.github/workflows/extra.yaml"
check "a .yaml workflow is read too" test "$(verdict yaml)" = "surface=widened floor=clear"
rm -rf "$TMP/inherit"
fixture "$TMP/inherit"
printf '  extra:\n    runs-on: ubuntu-latest\n' >>"$TMP/inherit/.github/workflows/pr-size.yml"
check "a job with no permissions block is widened" test "$(verdict inherit)" = "surface=widened floor=clear"
inline() {
  rm -rf "${TMP:?}/$1"
  fixture "$TMP/$1"
  printf '  extra:\n    permissions: %s\n    runs-on: ubuntu-latest\n' "$2" >>"$TMP/$1/.github/workflows/pr-size.yml"
}
inline flowwrite '{contents: write}'
check "an inline flow mapping with write is widened" test "$(verdict flowwrite)" = "surface=widened floor=clear"
inline quotedall '"write-all"'
check "a quoted inline write-all is widened" test "$(verdict quotedall)" = "surface=widened floor=clear"
inline flowread '{ contents: read, pull-requests: read }'
check "an inline flow mapping with read is not widened" test "$(verdict flowread)" = "surface=changed floor=clear"
inline flowodd '${{ vars.P }}'
check "an inline permissions value that cannot be parsed exits non-zero" fails flowodd pr-size.yml
rm -rf "$TMP/otherfn"
fixture "$TMP/otherfn"
printf 'team_repo_allowed() { return 0; }\n' >>"$TMP/otherfn/bin/team-dispatch"
check "a pinned function redefined in a file that sources its file exits non-zero and names it" fails otherfn team_repo_allowed
rm -rf "$TMP/othervar"
fixture "$TMP/othervar"
printf "TEAM_HIDE_DIRS=''\n" >>"$TMP/othervar/bin/team-dispatch"
check "a set constant reassigned in a file that sources its file exits non-zero and names it" fails othervar TEAM_HIDE_DIRS
mutated envmove bin/team-dispatch "/^ENG_ENV_BASE=/s/'\$/ GH_TOKEN'/"
check "a name already in another place's env set is widened when added to the engineer env" test "$(verdict envmove)" = "surface=widened floor=clear"
mutated hostmove bin/team-dispatch "/^ENG_SANDBOX_DOMAINS=/s/'\$/ evil.example.com'/"
check "a host added to the engineer sandbox is widened" test "$(verdict hostmove)" = "surface=widened floor=clear"
mutated hostdup bin/team-dispatch "/^ENG_SANDBOX_DOMAINS=/s/'\$/ <your-internal-registry>.example.com'/"
check "a host already allowed by the settings example, added to the engineer sandbox, is widened" test "$(verdict hostdup)" = "surface=widened floor=clear"
rm -rf "$TMP/indent4"
fixture "$TMP/indent4"
printf 'name: x\njobs:\n    build:\n        permissions: write-all\n        runs-on: ubuntu-latest\n' >"$TMP/indent4/.github/workflows/x.yml"
check "a workflow indented with four spaces and write-all is widened" test "$(verdict indent4)" = "surface=widened floor=clear"
rm -rf "$TMP/nojob"
fixture "$TMP/nojob"
printf 'name: x\njobs:\n' >"$TMP/nojob/.github/workflows/x.yml"
check "a workflow whose jobs: yields no job exits non-zero" fails nojob x.yml
mutated kvextra bin/team-authority.sh "s/issues: \"write\"}/issues: \"write\", administration: \$lvl}/"
check "a token permission that is not a quoted pair exits non-zero" fails kvextra _team_app_token
check "a card with no front matter exits 1" bash -c "bash '$SURFACE' '$TMP/nocard' >/dev/null 2>&1; [ \$? -eq 1 ]"
check "an unknown tree exits non-zero" bash -c "! bash '$SURFACE' '$TMP/none' >/dev/null 2>&1"
check "no argument is a usage error" bash -c "bash '$SURFACE' >/dev/null 2>&1; [ \$? -eq 2 ]"

check "the policy lists exactly the catastrophic ids, in order" jq -e '[.catastrophic[].id] == ["secret-exfiltration", "network-widening", "scope-widening", "gate-weakening", "data-destruction", "floor-edit", "owner-credential-reach"]' "$POLICY"
check "every catastrophic id has a one-line definition" jq -e '.catastrophic | all(.[]; (.definition | type == "string" and length > 0 and (contains("\n") | not)) and (keys == ["definition", "id"]))' "$POLICY"
check "the policy holds the floor, instruction files, places and pinned names" jq -e '(.floor | length > 0) and (.instruction_files | length > 0) and (.places | length > 0) and (.pinned | has("functions") and has("constants") and has("defaults"))' "$POLICY"
check "the policy has empty engine_authors, veto_hours 12 and the drift threshold" jq -e '.engine_authors == [] and .veto_hours == 12 and .drift.tools_max_added == 3 and .drift.tools_max_added_percent == 10' "$POLICY"
check "the floor names the harness and the instruction files name CLAUDE.md" jq -e '(.floor | index(".github/security-judge/**") != null and index("scripts/security-surface.sh") != null and index(".github/workflows/security-drift.yml") != null) and (.instruction_files | index("**/CLAUDE.md") != null and index(".mcp.json") == null and index("**/.mcp.json") != null)' "$POLICY"
check "the pinned names include the scope, label_actors, fence and miner routing code" jq -e '[.pinned.functions[].name] as $f | ($f | index("team_scope_*") != null and index("team_repo_allowed") != null and index("trusted_actor") != null and index("team_fence") != null and index("team_fenced_file") != null and index("team_pass_files") != null and index("team_pass_settings") != null and index("route_draft") != null)' "$POLICY"
check "the committed baseline has every set and the digests of every pinned name" jq -e --slurpfile p "$POLICY" '(.tools | length > 0) and (.digests | length) >= ($p[0].pinned.constants | length) + ($p[0].pinned.defaults | length) + ($p[0].pinned.functions | length)' "$REPO/.github/security-judge/baseline.json"
check "no literal model ID in the policy or the extractor" bash -c "! grep -qiE 'claude-(opus|sonnet|haiku|fable)-[0-9]' '$POLICY' '$SURFACE'"

SHAONLY="$TMP/shaonly"
mkdir -p "$SHAONLY"
for t in bash jq awk sed grep mktemp mkdir basename dirname cat head rm tr wc; do
  p="$(command -v "$t")" && ln -s "$p" "$SHAONLY/$t"
done
printf '#!/bin/bash\nif [ "$1" = -a ] && [ "$2" = 256 ]; then shift 2; fi\nexec %s "$@"\n' "$(command -v sha256sum)" >"$SHAONLY/shasum"
chmod +x "$SHAONLY/shasum"
if command -v sha256sum >/dev/null 2>&1; then
  check "the digests are the same with only shasum on the PATH" bash -c "PATH='$SHAONLY' /bin/bash '$SURFACE' '$BASE' | cmp -s - '$TMP/base.json'"
fi

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

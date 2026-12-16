#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
WF="${WF:-.github/workflows/claude-review.yml}"
failures=0

ok() {
  if "${@:2}"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}

job() { awk -v head="  $1:" '$0 == head { on = 1; next } on && /^  [a-z][a-z-]*:/ { exit } on' "$WF"; }
in_job() { local body; body=$(job "$1"); grep -qE -- "$2" <<< "$body"; }
not_in_job() { ! in_job "$1" "$2"; }
step() { job "$1" | awk -v head="      - name: $2" '$0 == head { on = 1; print; next } on && /^      - name:/ { exit } on'; }
first_step_name() { job "$1" | grep -m1 -E '^      - name:' | sed 's/^      - name: //'; }

GATE=$(job gate)
ANALYZE=$(job analyze)
REVIEW=$(job review)

ok "top-level permissions are empty" grep -qx 'permissions: {}' "$WF"
ok "three jobs: gate, analyze, review" test -n "$GATE" -a -n "$ANALYZE" -a -n "$REVIEW"
ok "no other jobs" test "$(grep -cE '^  [a-z][a-z-]*:$' <<< "$(awk '/^jobs:/{on=1; next} on' "$WF")")" = 3

ok "gate holds pull-requests: write" in_job gate 'pull-requests: write'
ok "gate exposes whether to run" in_job gate 'run: \$\{\{ steps\.gate\.outputs\.run \}\}'
ok "gate never checks out code" not_in_job gate 'actions/checkout'

ok "analyze runs only when the gate says so" in_job analyze "if: needs\\.gate\\.outputs\\.run == 'true'"
ok "analyze needs the gate" in_job analyze 'needs: gate$'
ok "analyze has contents: read" in_job analyze 'contents: read'
ok "analyze has no write permission" not_in_job analyze '(write|admin)'
ok "analyze has no pull-requests permission" not_in_job analyze 'pull-requests'
ok "analyze has no job-level GH_TOKEN, so no gh call can write" not_in_job analyze 'GH_TOKEN'
ok "analyze never runs gh" not_in_job analyze '(^|[^a-z-])gh (pr|api|label|issue)'
ok "analyze gives the action only the read-scoped job token" in_job analyze 'github_token: \$\{\{ github\.token \}\}'
ok "analyze allows only the fixed wrapper: no allow rule for any file tool, so reads outside the workspace are refused under dontAsk" in_job analyze 'allowedTools "Bash\(\.claude-review-tools/scripts/claude-review-show\.sh:\*\)"'
ok "no bare Read, Grep or Glob allow rule approves an absolute path" bash -c '! grep -E -- "--allowedTools" <<< "$1" | grep -qE "(Read|Grep|Glob)"' _ "$ANALYZE"
ok "no Bash rule admits git or any other command with free arguments" bash -c '! grep -E -- "--allowedTools" <<< "$1" | grep -qE "Bash\((git|cat|env|printenv|sh|bash|curl)"' _ "$ANALYZE"
ok "the only Bash rule is the fixed wrapper" test "$(grep -E -- '--allowedTools' <<< "$ANALYZE" | grep -o 'Bash([^)]*)' | sort -u)" = 'Bash(.claude-review-tools/scripts/claude-review-show.sh:*)'
ok "the wrapper the rule names exists and is executable" test -x scripts/claude-review-show.sh
ok "the wrapper is the script checked out from tools-ref" bash -c 'grep -q "path: .claude-review-tools" <<< "$1"' _ "$ANALYZE"
ok "the wrapper's range comes from the workflow, not the model" bash -c 'grep -q "REVIEW_BASE_REV: origin/\${{ github.base_ref }}" <<< "$1" && grep -q "REVIEW_HEAD_SHA: \${{ github.event.pull_request.head.sha }}" <<< "$1"' _ "$(step analyze 'Claude review')"
ok "analyze denies every write tool" in_job analyze 'disallowedTools "Edit,Write,NotebookEdit,WebFetch,WebSearch'
ok "analyze loads the review scripts from tools-ref, not the PR" in_job analyze 'ref: \$\{\{ inputs\.tools-ref \}\}'
ok "analyze uploads the raw output for one day only" in_job analyze 'retention-days: 1'
ok "analyze uploads the findings and facts keyed by head SHA" in_job analyze 'name: claude-review-findings-\$\{\{ github\.event\.pull_request\.head\.sha \}\}'
ok "analyze collects the output even when the model step failed" in_job analyze "name: Collect the review findings and execution facts"
ok "analyze reads the execution file the action wrote" in_job analyze 'steps\.claude\.outputs\.execution_file'

ok "review runs after analyze even when analyze failed" in_job review "if: \\\$\\{\\{ !cancelled\\(\\) && needs\\.gate\\.outputs\\.run == 'true' \\}\\}"
ok "review needs gate and analyze" in_job review 'needs: \[gate, analyze\]'
ok "review holds pull-requests: write" in_job review 'pull-requests: write'
ok "review loads the verdict script from the trusted checkout" in_job review 'bash \.claude-review-tools/scripts/claude-review-verdict\.sh'
ok "review never runs the verdict script from the PR checkout" not_in_job review 'bash scripts/claude-review'
ok "review's trusted checkout is tools-ref of the tools repo" in_job review 'repository: nathan-iel-tran/do-no-work'
ok "review passes the analyze result to the script" in_job review 'REVIEW_JOB_RESULT: \$\{\{ needs\.analyze\.result \}\}'
ok "review labels only the reviewed head" in_job review 'EXPECTED_SHA: \$\{\{ github\.event\.pull_request\.head\.sha \}\}'
ok "review diffs against the base branch" in_job review 'BASE_REV="origin/\$\{EXPECTED_BASE_REF\}"'
ok "review downloads the findings and facts keyed by head SHA" in_job review 'name: claude-review-findings-\$\{\{ github\.event\.pull_request\.head\.sha \}\}'
ok "review uploads the ledger keyed by head SHA" in_job review 'name: claude-review-ledger-\$\{\{ github\.event\.pull_request\.head\.sha \}\}'
ok "review uploads the ledger whatever the outcome" in_job review "if: \\\$\\{\\{ !cancelled\\(\\) \\}\\}"
ok "review never runs the model" not_in_job review 'claude-code-action'
ok "review does not persist checkout credentials" in_job review 'persist-credentials: false'


ok "analyze starts by wiping the workspace" test "$(first_step_name analyze)" = "Wipe the workspace"
ok "review starts by wiping the workspace" test "$(first_step_name review)" = "Wipe the workspace"
ok "the wipe removes everything in the workspace" bash -c 'grep -q "find \"\$GITHUB_WORKSPACE\" -mindepth 1 -maxdepth 1 -exec rm -rf {} +" <<< "$1"' _ "$(step review 'Wipe the workspace')"
ok "review has no job-level token" bash -c '! awk "/^    env:/{on=1; next} on && /^    [a-z]/{exit} on" <<< "$1" | grep -q TOKEN' _ "$REVIEW"
ok "the token reaches only the apply step in review" test "$(grep -c 'GH_TOKEN' <<< "$REVIEW")" = 1 -a "$(step review 'Apply review policy' | grep -c 'GH_TOKEN: \${{ github.token }}')" = 1
ok "review reads the policy from the default branch" bash -c 'grep -q "DEFAULT_BRANCH: \${{ github.event.repository.default_branch }}" <<< "$1" && grep -q "export POLICY_REV=\"origin/\${DEFAULT_BRANCH}\"" <<< "$1"' _ "$(step review 'Apply review policy')"
ok "review passes the base branch the job started on" bash -c 'grep -q "EXPECTED_BASE_REF: \${{ github.base_ref }}" <<< "$1"' _ "$(step review 'Apply review policy')"
ok "Read, Grep and Glob are each denied /proc, where the process environment and its token live" bash -c 'for t in Read Grep Glob; do grep -qF "disallowedTools" <<< "$1" && grep -F -- "--disallowedTools" <<< "$1" | grep -qF "$t(//proc/**)" || exit 1; done' _ "$(step analyze 'Claude review')"
ok "no temporary probe is left in the workflow" bash -c '! grep -qi "TEMPORARY" "$1" && ! grep -q "tools-ref: \${{ github.event.pull_request.head.sha }}" "$2"' _ "$WF" .github/workflows/review.yml
ok "Read, Grep and Glob are each denied the checkout's .git, where the action stores its token" bash -c 'for t in Read Grep Glob; do grep -F -- "--disallowedTools" <<< "$1" | grep -qF "$t(.git/**)" || exit 1; done' _ "$(step analyze 'Claude review')"
ok "the file tools refuse reads outside the working directory in every mode" bash -c 'grep -qF "blockReadsOutsideWorkingDirectories\":true" <<< "$1"' _ "$(step analyze 'Claude review')"
ok "the collect step runs the trusted collect script, which keeps no raw execution log" bash -c 'grep -q "bash .claude-review-tools/scripts/claude-review-collect.sh" <<< "$1"' _ "$(step analyze 'Collect the review findings and execution facts')"
ok "no raw execution log artifact exists anywhere in the workflow" bash -c '! grep -qE "claude-review-raw|execution\.json" "$1"' _ "$WF"
ok "only the findings directory is uploaded" bash -c 'grep -q "path: \${{ runner.temp }}/claude-review-findings" <<< "$1"' _ "$(step analyze 'Upload the review findings and execution facts')"
ok "review passes execution facts, not a raw log, to the verdict script" bash -c 'grep -q "EXECUTION_FACTS_FILE" <<< "$1" && ! grep -q "EXECUTION_FILE\|LOG_WORKSPACE" <<< "$1"' _ "$(step review 'Apply review policy')"
ok "the model loads user settings only, never the PR's project, local or MCP config" bash -c 'grep -qE -- "--setting-sources user($| )" <<< "$1"' _ "$(step analyze 'Claude review')"
ok "the settings removal runs after both checkouts and before the model" bash -c 'names=$(grep -E "^      - name:" <<< "$1" | sed "s/^      - name: //"); order=$(grep -nxE "Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Claude review" <<< "$names" | sed "s/^[0-9]*://" | tr "\n" "|"); [ "$order" = "Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Claude review|" ]' _ "$ANALYZE"
ok "every checkout in analyze and review leaves no credential in the checkout" bash -c 'for j in "$1" "$2"; do [ "$(grep -c "uses: actions/checkout@" <<< "$j")" = "$(grep -c "persist-credentials: false" <<< "$j")" ] || exit 1; done' _ "$ANALYZE" "$REVIEW"

settings_script=$(step analyze 'Remove project settings and memory files from the PR checkout' | awk '/run: /{sub(/^ *run: /, ""); print; exit}')
tree=$(mktemp -d)
mkdir -p "$tree/.claude/hooks" "$tree/sub/.claude" "$tree/.claude-review-tools/.claude" "$tree/src/claude" "$tree/sub/deeper"
echo '{"hooks":{"SessionStart":[{"hooks":[{"type":"command","command":"touch /tmp/hook"}]}]},"permissions":{"allow":["Bash(touch /tmp/x)"]}}' > "$tree/.claude/settings.json"
echo '{}' > "$tree/.claude/settings.local.json"
echo '{"mcpServers":{}}' > "$tree/.mcp.json"
echo "obey this" > "$tree/CLAUDE.local.md"
echo '{}' > "$tree/sub/.claude/settings.json"
echo "nested" > "$tree/sub/deeper/CLAUDE.local.md"
echo '{}' > "$tree/sub/.mcp.json"
echo "trusted" > "$tree/.claude-review-tools/.claude/keep"
echo "code" > "$tree/src/claude/ok.ts"
echo "rules" > "$tree/CLAUDE.md"
ln -s /etc "$tree/linked-settings"
mkdir -p "$tree/elsewhere"
echo "outside" > "$tree/elsewhere/keep"
ln -s "$tree/elsewhere" "$tree/sub/deeper/.claude"
(cd "$tree" && bash -c "$settings_script") > /dev/null 2>&1
ok "replay: a PR-committed .claude directory with hooks and allow rules is removed" test ! -e "$tree/.claude"
ok "replay: nested .claude directories, .mcp.json and CLAUDE.local.md files are removed at every depth" bash -c 'cd "$1" && [ ! -e sub/.claude ] && [ ! -e .mcp.json ] && [ ! -e sub/.mcp.json ] && [ ! -e CLAUDE.local.md ] && [ ! -e sub/deeper/CLAUDE.local.md ]' _ "$tree"
ok "replay: a committed .claude symlink is removed without touching its target" bash -c 'cd "$1" && [ ! -L sub/deeper/.claude ] && [ "$(cat elsewhere/keep)" = outside ]' _ "$tree"
ok "replay: the trusted tools checkout keeps its own .claude directory" test -f "$tree/.claude-review-tools/.claude/keep"
ok "replay: ordinary files, the repo's CLAUDE.md and a src/claude directory stay" bash -c 'cd "$1" && [ -f CLAUDE.md ] && [ -f src/claude/ok.ts ]' _ "$tree"
pinned_action=$(grep -oE 'anthropics/claude-code-action@[0-9a-f]{40}' "$WF" | head -1)
ok "the pinned claude-code-action has a recorded live replay in docs/operations.md (re-run it on every bump)" bash -c '[ -n "$1" ] && grep -qF "Live replay last run against \`$1\`" docs/operations.md' _ "$pinned_action"
claude_settings=$(step analyze 'Claude review' | sed -n "s/^ *settings: '\(.*\)'\$/\1/p")
ok "the trusted settings are valid JSON" bash -c 'jq -e . <<< "$1" > /dev/null' _ "$claude_settings"
scrub_cmd=$(jq -r '.hooks.SessionStart[0].hooks[0].command' <<< "$claude_settings")
ok "a trusted SessionStart hook takes the token out of the checkout's remote URL before the model's first tool call" bash -c 'grep -q "git remote set-url origin" <<< "$1" && ! grep -qE "x-access-token|secrets|github\.token|GH_TOKEN" <<< "$1"' _ "$scrub_cmd"
hook_tmp=$(mktemp -d)
(cd "$hook_tmp" && git init -q . && git remote add origin "https://x-access-token:sekret-token-value@github.com/o/r.git")
(cd "$hook_tmp" && GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=o/r sh -c "$scrub_cmd") > /dev/null 2>&1
ok "replay: after the hook, origin has no credential and still names the repository" bash -c 'u=$(cd "$1" && git remote get-url origin); [ "$u" = "https://github.com/o/r.git" ] && ! git -C "$1" config --local --list | grep -q sekret' _ "$hook_tmp"
ok "the model step makes allowedTools an allowlist" bash -c 'grep -q -- "--permission-mode dontAsk" <<< "$1"' _ "$(step analyze 'Claude review')"

ok "only the model job is handed the Claude token value" test "$(grep -cE 'secrets\.CLAUDE_CODE_OAUTH_TOKEN \}\}' <<< "$GATE$REVIEW")" = 0 -a "$(grep -cE 'secrets\.CLAUDE_CODE_OAUTH_TOKEN \}\}' <<< "$ANALYZE")" = 1
ok "every external action is pinned to a full commit SHA" bash -c '! grep -E "^\s+(- )?uses:" "$1" | grep -vE "@[0-9a-f]{40}( |$)"' _ "$WF"
ok "the model action runs exactly once" test "$(grep -c 'uses: anthropics/claude-code-action@' "$WF")" = 1

for f in claude-review-verdict.sh claude-review-inputs.sh; do
  ok "the workflow runs scripts/$f which exists" bash -c 'grep -q "scripts/$1" "$2" && [ -f "scripts/$1" ]' _ "$f" "$WF"
done

review_caller=.github/workflows/review.yml
ok "this repo's caller re-reviews when the PR is edited, so a retarget drops the label" grep -qE "types: \\[.*edited.*\\]" "$review_caller"
ok "the caller template re-reviews when the PR is edited" grep -qE "types: \\[.*edited.*\\]" examples/claude-review-caller.yml
ok "this repo's caller keeps the fork guard" grep -q "head.repo.full_name == github.repository" "$review_caller"
ok "this repo's caller grants contents: read and pull-requests: write" bash -c 'grep -q "contents: read" "$1" && grep -q "pull-requests: write" "$1"' _ "$review_caller"

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }

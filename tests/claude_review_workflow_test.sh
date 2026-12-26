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
SECOND_ANALYZE=$(job second-analyze)
SECOND_CHECK=$(job second-check)

ok "five jobs: gate, analyze, review, second-analyze, second-check" test -n "$GATE" -a -n "$ANALYZE" -a -n "$REVIEW" -a -n "$SECOND_ANALYZE" -a -n "$SECOND_CHECK"
ok "no other jobs" test "$(grep -cE '^  [a-z][a-z-]*:$' <<< "$(awk '/^jobs:/{on=1; next} on' "$WF")")" = 5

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

ok "only the model jobs are handed the Claude token value, once each" test "$(grep -cE 'secrets\.CLAUDE_CODE_OAUTH_TOKEN \}\}' <<< "$GATE$REVIEW$SECOND_CHECK")" = 0 -a "$(grep -cE 'secrets\.CLAUDE_CODE_OAUTH_TOKEN \}\}' <<< "$ANALYZE")" = 1 -a "$(grep -cE 'secrets\.CLAUDE_CODE_OAUTH_TOKEN \}\}' <<< "$SECOND_ANALYZE")" = 1
ok "every external action is pinned to a full commit SHA" bash -c '! grep -E "^\s+(- )?uses:" "$1" | grep -vE "@[0-9a-f]{40}( |$)"' _ "$WF"
ok "the model action runs once per model job" test "$(grep -c 'uses: anthropics/claude-code-action@' "$WF")" = 2 -a "$(grep -c 'uses: anthropics/claude-code-action@' <<< "$ANALYZE")" = 1 -a "$(grep -c 'uses: anthropics/claude-code-action@' <<< "$SECOND_ANALYZE")" = 1

for f in claude-review-verdict.sh claude-review-inputs.sh claude-review-second-input.sh claude-review-second-check.sh; do
  ok "the workflow runs scripts/$f which exists" bash -c 'grep -q "scripts/$1" "$2" && [ -f "scripts/$1" ]' _ "$f" "$WF"
done

review_caller=.github/workflows/review.yml

ok "review exposes the second-check outputs" bash -c 'for o in second_check second_batches second_plan_digest second_model; do grep -qE "^      $o: \\$\{\{ steps\.[a-z-]+\.outputs\.[a-z_]+ \}\}" <<< "$1" || exit 1; done' _ "$REVIEW"
ok "review hands the verdict script the first model and the workflow capability" bash -c 'grep -q "FIRST_MODEL: \${{ inputs.model }}" <<< "$1" && grep -qE "SECOND_CHECK_WORKFLOW: \"1\"" <<< "$1"' _ "$(step review 'Apply review policy')"
ok "review publishes the plan hand-off even when the verdict step failed" bash -c 'grep -qF "if: \${{ !cancelled() }}" <<< "$1" && grep -q "second-check.out" <<< "$1" && grep -q "GITHUB_OUTPUT" <<< "$1" && ! grep -q "GH_TOKEN" <<< "$1"' _ "$(step review 'Publish the second-check plan')"
ok "the publish step comes after the verdict step" bash -c 'names=$(grep -E "^      - name:" <<< "$1" | sed "s/^      - name: //"); [ "$(grep -nx "Apply review policy" <<< "$names" | cut -d: -f1)" -lt "$(grep -nx "Publish the second-check plan" <<< "$names" | cut -d: -f1)" ]' _ "$REVIEW"
ok "review uploads the plan keyed by head SHA only for shadow or enforce" bash -c 'u=$(grep -B6 -A3 "claude-review-second-plan-" <<< "$1"); grep -q "name: claude-review-second-plan-\${{ github.event.pull_request.head.sha }}" <<< "$u" && grep -q "shadow" <<< "$u" && grep -q "enforce" <<< "$u" && grep -q "!cancelled()" <<< "$u"' _ "$REVIEW"

SA_IF="if: \\\$\\{\\{ !cancelled\\(\\) && needs\\.gate\\.outputs\\.run == 'true' && \\(needs\\.review\\.outputs\\.second_check == 'shadow' \\|\\| needs\\.review\\.outputs\\.second_check == 'enforce'\\) \\}\\}"
ok "second-analyze needs the gate and review" in_job second-analyze 'needs: \[gate, review\]'
ok "second-analyze runs only for a positive shadow or enforce, even after a failed review job" in_job second-analyze "$SA_IF"
ok "second-analyze has contents: read and nothing else" bash -c '[ "$(awk "/^    permissions:/{on=1; next} on && /^    [a-z]/{exit} on" <<< "$1" | tr -d " \n")" = "contents:read" ]' _ "$SECOND_ANALYZE"
ok "second-analyze has no write permission, no pull-requests, no GH_TOKEN and no gh call" bash -c '! grep -qE "(write|admin|pull-requests|GH_TOKEN|DISCORD|(^|[^a-z-])gh (pr|api|label|issue))" <<< "$1"' _ "$SECOND_ANALYZE"
ok "second-analyze matrix comes from the plan's batches, fail-fast off, four at a time" bash -c 'grep -q "batch: \${{ fromJSON(needs.review.outputs.second_batches) }}" <<< "$1" && grep -q "fail-fast: false" <<< "$1" && grep -q "max-parallel: 4" <<< "$1" && grep -q "timeout-minutes: 20" <<< "$1"' _ "$SECOND_ANALYZE"
ok "second-analyze starts by wiping the workspace" test "$(first_step_name second-analyze)" = "Wipe the workspace"
ok "second-analyze loads the review scripts from tools-ref and the PR head, with no stored credential" bash -c 'grep -q "ref: \${{ inputs.tools-ref }}" <<< "$1" && grep -q "ref: \${{ github.event.pull_request.head.sha }}" <<< "$1" && [ "$(grep -c "uses: actions/checkout@" <<< "$1")" = 2 ] && [ "$(grep -c "persist-credentials: false" <<< "$1")" = 2 ]' _ "$SECOND_ANALYZE"
ok "second-analyze step order: wipe, checkouts, settings removal, inputs, plan download, chunk ids, baked Claude Code, model, collect, upload" bash -c 'names=$(grep -E "^      - name:" <<< "$1" | sed "s/^      - name: //" | tr "\n" "|"); [ "$names" = "Wipe the workspace|Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Save PR inputs|Download the second-check plan|Write the batch chunk ids|Find the runner'\''s baked Claude Code|Claude second check|Collect the second-check findings and execution facts|Upload the second-check batch findings|" ]' _ "$SECOND_ANALYZE"
ok "second-analyze removes project settings exactly as analyze does" test "$(step second-analyze 'Remove project settings and memory files from the PR checkout')" = "$(step analyze 'Remove project settings and memory files from the PR checkout')"
ok "second-analyze saves the PR inputs exactly as analyze does" test "$(step second-analyze 'Save PR inputs')" = "$(step analyze 'Save PR inputs')"
ok "second-analyze downloads the plan by head SHA into the dir the wrapper reads" bash -c 'grep -q "name: claude-review-second-plan-\${{ github.event.pull_request.head.sha }}" <<< "$1" && grep -q "path: \${{ runner.temp }}/claude-review-second" <<< "$1"' _ "$(step second-analyze 'Download the second-check plan')"
ok "the chunk-id step runs the trusted script on the matrix batch with the plan digest from the review job" bash -c 'grep -q "bash .claude-review-tools/scripts/claude-review-second-input.sh \"\$BATCH_ID\"" <<< "$1" && grep -q "BATCH_ID: \${{ matrix.batch.id }}" <<< "$1" && grep -q "PLAN_DIGEST: \${{ needs.review.outputs.second_plan_digest }}" <<< "$1" && grep -q "PLAN_FILE: \${{ runner.temp }}/claude-review-second/plan.json" <<< "$1"' _ "$(step second-analyze 'Write the batch chunk ids')"
ok "the chunk-id step comes after the inputs step recreated the input directory" bash -c 'names=$(grep -E "^      - name:" <<< "$1"); [ "$(grep -n "Save PR inputs" <<< "$names" | cut -d: -f1)" -lt "$(grep -n "Write the batch chunk ids" <<< "$names" | cut -d: -f1)" ]' _ "$SECOND_ANALYZE"
SECOND_STEP=$(step second-analyze 'Claude second check')
ok "the second model step is id second-claude on the model from the review job and the batch's turns" bash -c 'grep -q "id: second-claude" <<< "$1" && grep -q -- "--model \${{ needs.review.outputs.second_model }}" <<< "$1" && grep -q -- "--max-turns \${{ matrix.batch.max_turns }}" <<< "$1"' _ "$SECOND_STEP"
ok "the second model step points the wrapper at the plan, in env" bash -c 'grep -q "REVIEW_CHUNK_PLAN: \${{ runner.temp }}/claude-review-second/plan.json" <<< "$1" && grep -q "REVIEW_BASE_REV: origin/\${{ github.base_ref }}" <<< "$1" && grep -q "REVIEW_HEAD_SHA: \${{ github.event.pull_request.head.sha }}" <<< "$1"' _ "$SECOND_STEP"
ok "second-claude has the same action pin as claude" test "$(grep 'uses: anthropics/claude-code-action@' <<< "$SECOND_STEP")" = "$(grep 'uses: anthropics/claude-code-action@' <<< "$(step analyze 'Claude review')")"
ok "the second collect reads second-claude's outputs into its own directory" bash -c 'grep -q "steps.second-claude.outputs.structured_output" <<< "$1" && grep -q "steps.second-claude.outputs.execution_file" <<< "$1" && grep -q "claude-review-collect.sh \"\$RUNNER_TEMP/claude-review-second-upload/claude-review-second-batch-\${{ github.event.pull_request.head.sha }}-\${{ matrix.batch.id }}\"" <<< "$1" && grep -qF "if: \${{ !cancelled() }}" <<< "$1"' _ "$(step second-analyze 'Collect the second-check findings and execution facts')"
ok "the batch upload is keyed by head SHA and batch id, kept one day" bash -c 'u=$1; grep -q "name: claude-review-second-batch-\${{ github.event.pull_request.head.sha }}-\${{ matrix.batch.id }}" <<< "$u" && grep -q "path: \${{ runner.temp }}/claude-review-second-upload\$" <<< "$u" && grep -q "retention-days: 1" <<< "$u" && grep -qF "if: \${{ !cancelled() }}" <<< "$u"' _ "$(step second-analyze 'Upload the second-check batch findings')"

ok "second-check needs gate, review and second-analyze" in_job second-check 'needs: \[gate, review, second-analyze\]'
ok "second-check runs after a failed review or second-analyze, only for a positive shadow or enforce" in_job second-check "$SA_IF"
ok "second-check holds contents: read and pull-requests: write" bash -c '[ "$(awk "/^    permissions:/{on=1; next} on && /^    [a-z]/{exit} on" <<< "$1" | tr -d " \n")" = "contents:readpull-requests:write" ]' _ "$SECOND_CHECK"
ok "second-check never runs the model" not_in_job second-check 'claude-code-action|CLAUDE_CODE_OAUTH_TOKEN'
ok "second-check starts by wiping the workspace" test "$(first_step_name second-check)" = "Wipe the workspace"
ok "second-check checkouts leave no credential and load tools from tools-ref" bash -c 'grep -q "ref: \${{ inputs.tools-ref }}" <<< "$1" && [ "$(grep -c "uses: actions/checkout@" <<< "$1")" = "$(grep -c "persist-credentials: false" <<< "$1")" ]' _ "$SECOND_CHECK"
ok "second-check downloads the plan and every batch artifact by pattern with merge-multiple, so one or many unpack the same" bash -c 'grep -q "pattern: claude-review-second-batch-\${{ github.event.pull_request.head.sha }}-\*" <<< "$1" && grep -q "merge-multiple: true" <<< "$1" && grep -q "name: claude-review-second-plan-\${{ github.event.pull_request.head.sha }}" <<< "$1"' _ "$SECOND_CHECK"
ok "second-check has no job-level token" bash -c '! awk "/^    env:/{on=1; next} on && /^    [a-z]/{exit} on" <<< "$1" | grep -q TOKEN' _ "$SECOND_CHECK"
ok "GH_TOKEN and DISCORD_* appear only on the decision step" bash -c 'd=$2; [ "$(grep -c "GH_TOKEN" <<< "$1")" = 1 ] && [ "$(grep -c "GH_TOKEN" <<< "$d")" = 1 ] && [ "$(grep -c "DISCORD_" <<< "$1")" = "$(grep -c "DISCORD_" <<< "$d")" ] && grep -q "DISCORD_BOT_TOKEN: \${{ secrets.DISCORD_BOT_TOKEN }}" <<< "$d" && grep -q "DISCORD_OWNER_ID: \${{ secrets.DISCORD_OWNER_ID }}" <<< "$d"' _ "$SECOND_CHECK" "$(step second-check 'Decide the second check')"
ok "the decision step passes the mode, the plan, the digest and the model job result from the review and second-analyze jobs" bash -c 'for l in "SECOND_MODE: \${{ needs.review.outputs.second_check }}" "PLAN_DIGEST: \${{ needs.review.outputs.second_plan_digest }}" "SECOND_JOB_RESULT: \${{ needs.second-analyze.result }}" "EXPECTED_SHA: \${{ github.event.pull_request.head.sha }}" "EXPECTED_BASE_REF: \${{ github.base_ref }}" "DEFAULT_BRANCH: \${{ github.event.repository.default_branch }}"; do grep -qF "$l" <<< "$1" || exit 1; done; grep -q "POLICY_REV=\"origin/\${DEFAULT_BRANCH}\"" <<< "$1" && grep -q "bash .claude-review-tools/scripts/claude-review-second-check.sh" <<< "$1"' _ "$(step second-check 'Decide the second check')"
ok "the decision step has a run URL for the audit line" bash -c 'grep -q "RUN_URL: \${{ github.server_url }}/\${{ github.repository }}/actions/runs/\${{ github.run_id }}" <<< "$1"' _ "$(step second-check 'Decide the second check')"
ok "the second ledger and audit upload runs whatever the outcome, keyed by head SHA, kept 90 days" bash -c 'u=$1; grep -qF "if: \${{ !cancelled() }}" <<< "$u" && grep -q "name: claude-review-second-ledger-\${{ github.event.pull_request.head.sha }}" <<< "$u" && grep -q "retention-days: 90" <<< "$u" && grep -q "second-ledger.json" <<< "$u" && grep -q "audit.jsonl" <<< "$u"' _ "$(step second-check 'Upload the second-check ledger and audit line')"
ok "workflow_call declares DISCORD_BOT_TOKEN and DISCORD_OWNER_ID as optional secrets, the OAuth token stays required" bash -c 'on=$(awk "/^on:/{on=1; next} /^permissions:/{exit} on" "$1"); for s in DISCORD_BOT_TOKEN DISCORD_OWNER_ID; do awk -v s="      $s:" "\$0 == s {f=1; next} f && /^      [A-Z]/ {exit} f" <<< "$on" | grep -qx "        required: false" || exit 1; done; awk "\$0 == \"      CLAUDE_CODE_OAUTH_TOKEN:\" {f=1; next} f && /^      [A-Z]/ {exit} f" <<< "$on" | grep -qx "        required: true"' _ "$WF"
ok "review.yml passes both optional secrets" bash -c 'grep -q "DISCORD_BOT_TOKEN: \${{ secrets.DISCORD_BOT_TOKEN }}" "$1" && grep -q "DISCORD_OWNER_ID: \${{ secrets.DISCORD_OWNER_ID }}" "$1"' _ "$review_caller"
ok "the plan hand-off never reaches a model job with a secret: no DISCORD_ or GH_TOKEN outside review and second-check" bash -c '! grep -qE "DISCORD_|GH_TOKEN" <<< "$1$2"' _ "$ANALYZE" "$SECOND_ANALYZE"

parity() { grep -qF -- "$1" <<< "$(step analyze 'Claude review')" && grep -qF -- "$1" <<< "$SECOND_STEP"; }
FIRST_ARGS=$(step analyze 'Claude review' | sed -n '/claude_args: |/,$p')
SECOND_ARGS=$(printf '%s\n' "$SECOND_STEP" | sed -n '/claude_args: |/,$p')
ok "parity: settings input is byte for byte the same" test -n "$(grep -E "^ *settings: " <<< "$SECOND_STEP")" -a "$(grep -E "^ *settings: " <<< "$SECOND_STEP")" = "$(step analyze 'Claude review' | grep -E "^ *settings: ")"
for flag in --permission-mode --setting-sources --allowedTools --disallowedTools --json-schema; do
  ok "parity: $flag is byte for byte the same" test -n "$(grep -E -- "^ *$flag " <<< "$FIRST_ARGS")" -a "$(grep -E -- "^ *$flag " <<< "$FIRST_ARGS")" = "$(grep -E -- "^ *$flag " <<< "$SECOND_ARGS")"
done
ok "parity: the second step adds only --model and --max-turns to the first step's flags" test "$(grep -vE -- '^ *--(model|max-turns) ' <<< "$FIRST_ARGS")" = "$(grep -vE -- '^ *--(model|max-turns) ' <<< "$SECOND_ARGS")"
ok "review-eval loads the second pass from the workflow" bash -c './scripts/review-eval/review-eval reviewer "file:$1" --pass second | jq -e ".pass == \"second\" and (.prompt | contains(\"second-check-chunks.txt\"))" > /dev/null' _ "$PWD/$WF"
ok "this repo's caller re-reviews when the PR is edited, so a retarget drops the label" grep -qE "types: \\[.*edited.*\\]" "$review_caller"
ok "the caller template re-reviews when the PR is edited" grep -qE "types: \\[.*edited.*\\]" examples/claude-review-caller.yml
ok "this repo's caller keeps the fork guard" grep -q "head.repo.full_name == github.repository" "$review_caller"
ok "this repo's caller grants contents: read and pull-requests: write" bash -c 'grep -q "contents: read" "$1" && grep -q "pull-requests: write" "$1"' _ "$review_caller"

SHA=$(grep -m1 -o 'anthropics/claude-code-action@[0-9a-f]\{40\}' "$WF" | cut -d@ -f2)
for j in analyze second-analyze; do
  BAKED=$(step "$j" "Find the runner's baked Claude Code")
  ok "$j looks up the baked Claude Code with the trusted script" bash -c 'grep -qF "bash .claude-review-tools/scripts/claude-review-baked-claude.sh" <<< "$1"' _ "$BAKED"
  ok "$j reads the version from the action directory of the SHA it runs" bash -c 'grep -qx "          ACTION_SHA: $2" <<< "$1" && grep -qF "ACTION_DIR=\"\$(dirname \"\$RUNNER_WORKSPACE\")/_actions/anthropics/claude-code-action/\$ACTION_SHA\"" <<< "$1"' _ "$BAKED" "$SHA"
  ok "$j lookup step has id baked and no secret" bash -c 'grep -qx "        id: baked" <<< "$1" && ! grep -q "secrets\." <<< "$1"' _ "$BAKED"
done
ok "every claude-code-action step uses one SHA" test "$(grep -o 'anthropics/claude-code-action@[0-9a-f]*' "$WF" | sort -u | wc -l | tr -d ' ')" = 1
ok "both Claude steps pass the baked path" test "$(grep -c 'path_to_claude_code_executable: \${{ steps.baked.outputs.path }}' "$WF")" = 2
ok "analyze runs the lookup right before the Claude review" bash -c 'grep -E "^      - name:" <<< "$1" | grep -A1 "Find the runner" | tail -1 | grep -q "Claude review"' _ "$ANALYZE"
ok "second-analyze runs the lookup right before the second check" bash -c 'grep -E "^      - name:" <<< "$1" | grep -A1 "Find the runner" | tail -1 | grep -q "Claude second check"' _ "$SECOND_ANALYZE"

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }

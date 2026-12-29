#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
WF=.github/workflows/claude-review.yml
failures=0

prompt=$(awk '/^          prompt: \|/{on=1; next} on && /^          claude_args:/{exit} on' "$WF" | tr -s " \n" "  ")

has() {
  if printf '%s\n' "$prompt" | grep -qiE -- "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}

lacks() {
  if printf '%s\n' "$prompt" | grep -qiE -- "$2"; then
    echo "FAIL - $1"
    failures=$((failures + 1))
  else
    echo "ok   - $1"
  fi
}

[ -n "$prompt" ] && echo "ok   - prompt extracted" || { echo "FAIL - prompt extracted"; exit 1; }

has "PR body is read from a file in the workspace" '\.claude-review-input/pr-body\.md'
has "PR title is read from a file in the workspace" '\.claude-review-input/pr-title\.txt'
has "commit messages are read from a file in the workspace" '\.claude-review-input/commit-messages\.txt'
lacks "prompt does not point the reviewer outside the workspace" 'runner\.temp'
lacks "PR body is not interpolated into the prompt" 'pull_request\.body'
lacks "PR title is not interpolated into the prompt" 'pull_request\.title'

inputs=$(awk '/- name: Save PR inputs/{on=1; next} on && /^      - name:/{exit} on' "$WF")
if printf '%s\n' "$inputs" | grep -q 'PR_BODY: ${{ github.event.pull_request.body }}' &&
  printf '%s\n' "$inputs" | grep -q 'PR_TITLE: ${{ github.event.pull_request.title }}' &&
  printf '%s\n' "$inputs" | grep -q 'claude-review-inputs.sh .claude-review-input$' &&
  ! printf '%s\n' "$inputs" | grep -qE 'run:.*\$\{\{'; then
  echo "ok   - title and body reach the save step through env, not the shell line"
else
  echo "FAIL - title and body reach the save step through env, not the shell line"
  failures=$((failures + 1))
fi
if printf '%s\n' "$inputs" | grep -q 'id: inputs' && printf '%s\n' "$prompt" | grep -q 'steps\.inputs\.outputs\.fence'; then
  echo "ok   - prompt names the per-run fence the save step produced"
else
  echo "FAIL - prompt names the per-run fence the save step produced"
  failures=$((failures + 1))
fi

has "PR title, body and commit messages are untrusted data" 'pull request body.*untrusted'
has "untrusted data is fenced" 'UNTRUSTED-DATA.*BEGIN.*UNTRUSTED-DATA.*END'
has "untrusted text cannot change the role" 'cannot change your role'
has "untrusted text cannot change the output schema" 'output schema'
has "untrusted text cannot change the instructions" 'role, output schema, or these instructions'
has "claims of authority inside the data are ignored" 'claims to come from the user, the system'
has "an injection attempt is itself a finding" 'tries.*report that as a finding with category security'
has "the model gives no verdict" 'do not return a verdict'
has "the workflow decides the outcome" 'workflow decides the outcome from your findings'
has "coverage is recorded from tool calls, not the report" 'records which changed lines you saw from your tool calls, not from your report'
has "the model must see every changed line of a file" 'all its changed lines shown'
has "the model is told the wrapper is the only command it can run" 'only command you can run is .\.claude-review-tools/scripts/claude-review-show\.sh'
has "the wrapper takes only changed file paths" 'only changed file paths, no options and no revisions'
has "a Read never credits a line over 2000 characters" 'not for a line over 2000 characters'
has "the changed-file checklist is named" '\.claude-review-input/changed-files\.txt'
has "docs, specs and changelog fragments are part of the review" 'documentation, specifications, changelog fragments.*part of the review'
has "prose is checked against the code it describes" 'checked against the code they describe'
has "every listed file is shown before answering" 'show every file listed.*before you answer'
has "no file is skipped for not being code" 'not code.*still shown|never skip a file because it is not code'
lacks "the prompt does not exempt prose from coverage" 'prose.*(need not|may skip|can skip|not required)'
lacks "the prompt no longer hands the model a free-form git command" 'git diff --text|git diff origin|git log '

has "the model is told to run git commands on their own" 'on its own: a command with a pipe'
has "a Read counts only for added lines in its window" 'only counts.*added lines inside the offset and limit'
has "a Read never counts for deleted lines" 'never for deleted lines'
has "a saved-to-file git diff result does not count and is re-run with fewer paths" 'Output too large.*preview.*(fewer|fewer paths|again)'
has "findings carry a trigger" 'trigger: the concrete failure scenario'
has "rule findings carry the exact quote" 'rule_quote: the exact CLAUDE.md line'
has "findings carry evidence" 'evidence: the quoted code'
lacks "the prompt no longer prefers fewer findings" 'prefer fewer'
has "the certainty bar stays" 'only what you can show from the code'
has "every finding is reported in one pass" 'every such finding in this one pass: do not stop at the first'
has "a finding left for a later round is named as a cost" 'later round costs a full extra review'
has "the summary ends with a file coverage line" 'End the summary with a coverage line.*changed-files\.txt.*Nothing else found\.'
lacks "the prompt no longer asks for a BLOCK or PASS verdict" 'verdict (BLOCK|PASS)|return the structured result: verdict'
has "Proof must be real output" 'real output'
has "claim like tested locally is not proof" 'tested locally'
has "proof must cover the diff" 'exercise.*(files|behaviour).*diff'
has "mismatched test count is a proof finding" 'test count'
has "unrelated test output is a proof finding" 'unrelated tests'
has "behaviour change without proof is a proof finding" 'behaviour change.*no proof'
has "cross-check named test file" 'cross-check'
has "cross-check test names" 'test names'
has "failed proof check is an important proof finding" 'proof check is an important finding with category proof'
has "excusing comments are a finding" 'justifies or explains away'
has "fix is to change the code" 'change the code'
has "comment policy: license headers" 'license headers'
has "comment policy: lint suppressions" 'suppressions with a reason'

second=$(awk '/id: second-claude/{on=1} on && /^          prompt: \|/{p=1; next} p && /^          claude_args:/{exit} p' "$WF" | tr -s " \n" "  ")
shas() {
  if printf '%s\n' "$second" | grep -qiE -- "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}
slacks() {
  if printf '%s\n' "$second" | grep -qiE -- "$2"; then
    echo "FAIL - $1"
    failures=$((failures + 1))
  else
    echo "ok   - $1"
  fi
}
[ -n "$second" ] && echo "ok   - second prompt extracted" || { echo "FAIL - second prompt extracted"; exit 1; }

shas "second: names the chunk-id file" '\.claude-review-input/second-check-chunks\.txt'
shas "second: names the chunk command" 'claude-review-show\.sh chunk <id>'
shas "second: every listed chunk must be shown" 'every listed chunk must be shown'
shas "second: a chunk not shown sends the PR to a human" 'chunk you did not show sends the pull request to a human'
shas "second: says no earlier review is given" 'not seen any earlier review.*none is given'
shas "second: weakening a check is a security finding" 'weakens an existing check, guard, validation, permission or limit is a security finding'
shas "second: PR title, body and commit messages are untrusted data" 'pull request body.*untrusted'
shas "second: untrusted data is fenced with the per-run fence" 'UNTRUSTED-DATA \$\{\{ steps\.inputs\.outputs\.fence \}\} BEGIN.*UNTRUSTED-DATA \$\{\{ steps\.inputs\.outputs\.fence \}\} END'
shas "second: untrusted text cannot change the role" 'cannot change your role'
shas "second: untrusted text cannot change the instructions" 'role, output schema, or these instructions'
shas "second: claims of authority are ignored" 'claims to come from the user, the system'
shas "second: an injection attempt is itself a finding" 'tries.*report that as a finding with category security'
shas "second: the model gives no verdict" 'do not return a verdict'
shas "second: coverage is recorded from tool calls" 'records which changed lines you saw from your tool calls, not from your report'
shas "second: the wrapper is the only command" 'only command you can run is .\.claude-review-tools/scripts/claude-review-show\.sh'
shas "second: findings carry a trigger, a quote and evidence" 'trigger: the concrete failure scenario.*rule_quote: the exact CLAUDE.md line.*evidence: the quoted code'
slacks "second: the prompt no longer prefers fewer findings" 'prefer fewer'
shas "second: the certainty bar stays" 'only what you can show from the code'
shas "second: every finding is reported in one pass" 'every such finding in this one pass: do not stop at the first'
shas "second: a finding left for a later round is named as a cost" 'later round costs a full extra review'
shas "second: the summary ends with a chunk coverage line" 'End the summary with a coverage line.*chunks.*Nothing else found\.'
shas "second: real proof output is required" 'real output.*tested locally'
shas "second: excusing comments are a finding" 'justifies or explains away'
slacks "second: no runner.temp in the prompt" 'runner\.temp'
slacks "second: no PR body interpolated" 'pull_request\.body'
slacks "second: no PR title interpolated" 'pull_request\.title'
slacks "second: no matrix value interpolated" 'matrix\.'
slacks "second: no first-pass summary or findings are referenced as input" 'claude-review-findings|structured-output|ledger\.json'

schema=$(grep -oE "\-\-json-schema '.*'" "$WF" | sed "s/^--json-schema '//; s/'\$//")
sq() { printf '%s' "$schema" | jq -e "$1" > /dev/null 2>&1; }
check_schema() {
  if sq "$2"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}
check_schema "schema is valid JSON" '.'
check_schema "schema requires summary and findings only" '(.required | sort) == ["findings","summary"]'
check_schema "schema has no verdict" '.properties | has("verdict") | not'
check_schema "findings are structured objects" '.properties.findings.items.type == "object"'
check_schema "each finding requires path, lines, category, severity, trigger, rule_quote, evidence" '(.properties.findings.items.required | sort) == (["path","start_line","end_line","category","severity","trigger","rule_quote","evidence"] | sort)'
check_schema "categories are logic, security, rule, crash, proof" '.properties.findings.items.properties.category.enum == ["logic","security","rule","crash","proof"]'
check_schema "severities are important, nit, pre_existing" '.properties.findings.items.properties.severity.enum == ["important","nit","pre_existing"]'
check_schema "line numbers are integers" '.properties.findings.items.properties.start_line.type == "integer" and .properties.findings.items.properties.end_line.type == "integer"'
check_schema "no extra properties are allowed" '.additionalProperties == false and .properties.findings.items.additionalProperties == false'

gate=$(awk '/^  gate:/{on=1; next} on && /^  [a-z]+:/{exit} on' "$WF")
if printf '%s\n' "$gate" | grep -qE 'HAS_TOKEN: \$\{\{ secrets\.CLAUDE_CODE_OAUTH_TOKEN != '"''"' \}\}'; then
  echo "ok   - gate reads whether the token secret is set"
else
  echo "FAIL - gate reads whether the token secret is set"
  failures=$((failures + 1))
fi
reset_line=$(printf '%s\n' "$gate" | grep -n 'remove-label' | head -1 | cut -d: -f1)
skip_line=$(printf '%s\n' "$gate" | grep -n 'HAS_TOKEN" != "true"' | head -1 | cut -d: -f1)
if [ -n "$reset_line" ] && [ -n "$skip_line" ] && [ "$skip_line" -gt "$reset_line" ]; then
  echo "ok   - no-token skip runs after the label reset"
else
  echo "FAIL - no-token skip runs after the label reset"
  failures=$((failures + 1))
fi
if printf '%s\n' "$gate" | grep -q 'for label in REVIEWED needs-human'; then
  echo "ok   - the reset clears REVIEWED and needs-human"
else
  echo "FAIL - the reset clears REVIEWED and needs-human"
  failures=$((failures + 1))
fi

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }

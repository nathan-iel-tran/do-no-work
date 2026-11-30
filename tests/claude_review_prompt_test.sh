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

[ -n "$prompt" ] && echo "ok   - prompt extracted" || { echo "FAIL - prompt extracted"; exit 1; }

has "PR body is read from a file in the workspace" '\.claude-review-input/pr-body\.md'
if printf '%s\n' "$prompt" | grep -qi 'runner\.temp'; then
  echo "FAIL - prompt does not point the reviewer outside the workspace"
  failures=$((failures + 1))
else
  echo "ok   - prompt does not point the reviewer outside the workspace"
fi
if grep -qE 'prompt: \|' "$WF" && ! printf '%s\n' "$prompt" | grep -q 'pull_request\.body'; then
  echo "ok   - PR body is not interpolated into the prompt"
else
  echo "FAIL - PR body is not interpolated into the prompt"
  failures=$((failures + 1))
fi
save=$(awk '/- name: Save PR body/{on=1; next} on && /^      - name:/{exit} on' "$WF")
save_path=$(printf '%s\n' "$save" | grep -oE '> "[^"]+"' | head -1 | sed 's/^> "//; s/"$//')
prompt_path=$(printf '%s\n' "$prompt" | grep -oE '[^ `]*pr-body\.md' | head -1)
if printf '%s\n' "$save" | grep -q 'PR_BODY: ${{ github.event.pull_request.body }}' && [ "$save_path" = '.claude-review-input/pr-body.md' ] && printf '%s\n' "$save" | grep -q 'mkdir -p .claude-review-input'; then
  echo "ok   - PR body saved via env to a file under the workspace"
else
  echo "FAIL - PR body saved via env to a file under the workspace"
  failures=$((failures + 1))
fi
if [ -n "$save_path" ] && [ "$save_path" = "$prompt_path" ]; then
  echo "ok   - prompt names the file the save step writes"
else
  echo "FAIL - prompt names the file the save step writes (step: '$save_path', prompt: '$prompt_path')"
  failures=$((failures + 1))
fi
has "PR body treated as untrusted" 'pull request body.*untrusted'
has "Proof must be real output" 'real output'
has "claim like tested locally is not proof" 'tested locally'
has "proof must cover the diff" 'exercise.*(files|behaviour).*diff'
has "mismatched test count is blocking" 'test count'
has "unrelated test output is blocking" 'unrelated tests'
has "behaviour change without proof is blocking" 'behaviour change.*no proof'
has "cross-check named test file" 'cross-check'
has "cross-check test names" 'test names'
has "failed proof check is BLOCK" 'proof.*verdict BLOCK|verdict BLOCK.*proof'
has "excusing comments are a finding" 'justifies or explains away'
has "fix is to change the code" 'change the code'
has "comment policy: license headers" 'license headers'
has "comment policy: lint suppressions" 'suppressions with a reason'

gate=$(awk '/- name: Reset REVIEWED and gate/{on=1; next} on && /^      - name:/{exit} on' "$WF")
if printf '%s\n' "$gate" | grep -qE 'HAS_TOKEN: \$\{\{ secrets\.CLAUDE_CODE_OAUTH_TOKEN != '"''"' \}\}'; then
  echo "ok   - gate reads whether the token secret is set"
else
  echo "FAIL - gate reads whether the token secret is set"
  failures=$((failures + 1))
fi
reset_line=$(printf '%s\n' "$gate" | grep -n 'remove-label REVIEWED' | head -1 | cut -d: -f1)
skip_line=$(printf '%s\n' "$gate" | grep -n 'HAS_TOKEN" != "true"' | head -1 | cut -d: -f1)
if [ -n "$reset_line" ] && [ -n "$skip_line" ] && [ "$skip_line" -gt "$reset_line" ]; then
  echo "ok   - no-token skip runs after the label reset"
else
  echo "FAIL - no-token skip runs after the label reset"
  failures=$((failures + 1))
fi

[ "$failures" -eq 0 ] && echo "all passed" || { echo "$failures failed"; exit 1; }

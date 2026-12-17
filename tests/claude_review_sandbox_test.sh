#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
WF="${CLAUDE_REVIEW_WORKFLOW:-$ROOT/.github/workflows/claude-review.yml}"
CALLER="${CLAUDE_REVIEW_CALLER:-$ROOT/.github/workflows/review.yml}"
fail=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT

ok() {
  local name="$1"
  shift
  if "$@"; then
    echo "ok   - $name"
  else
    echo "FAIL - $name"
    fail=1
  fi
}

job() { awk -v head="  $1:" '$0 == head { on = 1; next } on && /^  [a-z][a-z-]*:/ { exit } on' "$WF"; }
step() { job analyze | awk -v head="      - name: $1" '$0 == head { on = 1; print; next } on && /^      - name:/ { exit } on'; }
CLAUDE=$(step "Claude review")
ARGS=$(printf '%s\n' "$CLAUDE" | sed -n '/claude_args: |/,$p')
ok "the only Bash rule the model gets is the fixed wrapper" test "$(grep -E -- '--allowedTools' <<< "$ARGS" | grep -o 'Bash([^)]*)' | sort -u)" = 'Bash(.claude-review-tools/scripts/claude-review-show.sh:*)'
ok "no allow rule admits git, cat, env or a shell with free arguments" bash -c '! grep -E -- "--allowedTools" <<< "$1" | grep -qE "Bash\((git|cat|env|printenv|sh|bash|curl)"' _ "$ARGS"
ok "the allowed tools are an allowlist: dontAsk" grep -q -- '--permission-mode dontAsk' <<< "$ARGS"
ok "Read, Grep and Glob are each denied /proc, where the process environment and its token live" bash -c 'for t in Read Grep Glob; do grep -F -- "--disallowedTools" <<< "$1" | grep -qF "$t(//proc/**)" || exit 1; done' _ "$ARGS"
ok "Read, Grep and Glob are each denied the checkout's .git, where the action stores its token" bash -c 'for t in Read Grep Glob; do grep -F -- "--disallowedTools" <<< "$1" | grep -qF "$t(.git/**)" || exit 1; done' _ "$ARGS"
ok "no bare Read, Grep or Glob allow rule approves an absolute path" bash -c '! grep -E -- "--allowedTools" <<< "$1" | grep -qE "(Read|Grep|Glob)"' _ "$ARGS"
ok "the file tools refuse reads outside the working directory in every mode" bash -c 'grep -qF "blockReadsOutsideWorkingDirectories\":true" <<< "$1"' _ "$CLAUDE"
ok "the wrapper's range comes from the workflow, not the model" bash -c 'grep -q "REVIEW_BASE_REV: origin/\${{ github.base_ref }}" <<< "$1" && grep -q "REVIEW_HEAD_SHA: \${{ github.event.pull_request.head.sha }}" <<< "$1"' _ "$CLAUDE"
ok "the model loads user settings only, never the PR's project, local or MCP config" grep -qE -- '--setting-sources user($| )' <<< "$ARGS"
ok "the settings removal runs after both checkouts and before the model" bash -c 'names=$(grep -E "^      - name:" <<< "$1" | sed "s/^      - name: //"); order=$(grep -nxE "Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Claude review" <<< "$names" | sed "s/^[0-9]*://" | tr "\n" "|"); [ "$order" = "Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Claude review|" ]' _ "$(job analyze)"
ok "every checkout leaves no credential in the checkout" bash -c '[ "$(grep -c "uses: actions/checkout@" "$1")" = "$(grep -c "persist-credentials: false" "$1")" ]' _ "$WF"

tools_step=$(step "Checkout trusted review tools")
ok "the wrapper and the verdict script come from the trusted tools checkout" bash -c 'grep -q "path: .claude-review-tools" <<< "$1"' _ "$tools_step"
ok "the tools checkout loads exactly inputs.tools-ref" bash -c '[ "$(grep -E "^ *ref:" <<< "$1" | sed "s/^ *ref: *//")" = "\${{ inputs.tools-ref }}" ]' _ "$tools_step"
ok "tools-ref defaults to main" bash -c '[ "$(awk "/^      tools-ref:/{on=1; next} on && /default:/{print \$2; exit}" "$1")" = main ]' _ "$WF"
ok "this repo's workflows set tools-ref to nothing but main" bash -c 'for v in $(grep -hE "^ *tools-ref: *[^ ]" "$@" | sed -E "s/^ *tools-ref: *//; s/ *#.*\$//"); do [ "$v" = main ] || exit 1; done' _ "$WF" "$CALLER"
ok "no workflow ties tools-ref to the pull request" bash -c '! grep -E "tools-ref:.*(pull_request|head|github\.sha)" "$@" > /dev/null' _ "$WF" "$CALLER"

for wf in "$WF" "$CALLER"; do
  ok "$(basename "$wf") has no probe, debug or experiment step, no temp file and no config or environment dump" bash -c '! grep -qiE "probe|debug|temporary|experiment|set -x|/tmp/|printenv|git config|git remote -v" "$1"' _ "$wf"
done
ungated=0
for j in $(awk '/^jobs:/ { on = 1; next } on && /^  [a-z][a-z-]*:$/ { sub(/^  /, ""); sub(/:$/, ""); print }' "$WF"); do
  [ "$j" = gate ] && continue
  body=$(job "$j")
  grep -qE "^    if: .*needs\.gate\.outputs\.run == 'true'" <<< "$body" || ungated=$((ungated + 1))
done
ok "every job but the gate runs only when the gate allowed the review" test "$ungated" = 0

settings_script=$(step "Remove project settings and memory files from the PR checkout" | awk '/run: /{sub(/^ *run: /, ""); print; exit}')
tree="$TMP/tree"
mkdir -p "$tree/.claude/hooks" "$tree/sub/.claude" "$tree/.claude-review-tools/.claude" "$tree/src/claude" "$tree/sub/deeper" "$tree/elsewhere"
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

claude_settings=$(printf '%s\n' "$CLAUDE" | sed -n "s/^ *settings: '\(.*\)'\$/\1/p")
ok "the trusted settings are valid JSON" bash -c 'jq -e . <<< "$1" > /dev/null' _ "$claude_settings"
ok "the trusted settings hold only the workspace read block and one SessionStart hook" bash -c '[ "$(jq -c "[keys, (.hooks | keys), (.hooks.SessionStart | length), (.hooks.SessionStart[0].hooks | length)]" <<< "$1")" = "[[\"hooks\",\"permissions\"],[\"SessionStart\"],1,1]" ]' _ "$claude_settings"
scrub_cmd=$(jq -r '.hooks.SessionStart[0].hooks[0].command' <<< "$claude_settings")
ok "a trusted SessionStart hook takes the token out of the checkout's remote URL before the model's first tool call" bash -c 'grep -q "git remote set-url origin" <<< "$1" && ! grep -qE "x-access-token|secrets|github\.token|GH_TOKEN" <<< "$1"' _ "$scrub_cmd"
ok "the hook does nothing but rewrite the remote URL: no redirect, pipe, second command or file" bash -c '! grep -qE "[>|;&<]|tee|/tmp" <<< "$1"' _ "$scrub_cmd"
hook_tmp="$TMP/hook"
mkdir -p "$hook_tmp"
(cd "$hook_tmp" && git init -q . && git remote add origin "https://x-access-token:sekret-token-value@github.com/o/r.git")
(cd "$hook_tmp" && GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=o/r sh -c "$scrub_cmd") > /dev/null 2>&1
ok "replay: after the hook, origin has no credential and still names the repository" bash -c 'u=$(cd "$1" && git remote get-url origin); [ "$u" = "https://github.com/o/r.git" ] && ! git -C "$1" config --local --list | grep -q sekret' _ "$hook_tmp"
ok "the prompt names the wrapper as the way to see the diff" grep -q 'claude-review-show.sh' "$WF"
ok "the prompt no longer hands out a free git command" bash -c '! sed -n "/prompt: |/,/claude_args:/p" "$1" | grep -qE "git (diff|log) "' _ "$WF"

ok "every claude-code-action step in every job pins the recorded SHA" bash -c 'n=$(grep -c "uses: anthropics/claude-code-action@" "$1"); [ "$n" = 2 ] && [ "$(grep -c "uses: anthropics/claude-code-action@4411a9e9b0283becf4b924f7bce360fd7756c78c # v1.0.290\$" "$1")" = "$n" ]' _ "$WF"
ok "the second model job runs the same sandbox flags: dontAsk, user settings only, wrapper-only Bash, /proc and .git denied" bash -c 'a=$(awk "/id: second-claude/{on=1} on" "$1"); grep -q -- "--permission-mode dontAsk" <<< "$a" && grep -qE -- "--setting-sources user($| )" <<< "$a" && [ "$(grep -E -- "--allowedTools" <<< "$a" | grep -o "Bash([^)]*)" | sort -u)" = "Bash(.claude-review-tools/scripts/claude-review-show.sh:*)" ] && for t in Read Grep Glob; do grep -F -- "--disallowedTools" <<< "$a" | grep -qF "$t(//proc/**)" && grep -F -- "--disallowedTools" <<< "$a" | grep -qF "$t(.git/**)" || exit 1; done && grep -qF "blockReadsOutsideWorkingDirectories\":true" <<< "$a"' _ "$WF"
ok "second-analyze removes project settings before the model, after both checkouts" bash -c 'names=$(grep -E "^      - name:" <<< "$1" | sed "s/^      - name: //"); order=$(grep -nxE "Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Claude second check" <<< "$names" | sed "s/^[0-9]*://" | tr "\n" "|"); [ "$order" = "Checkout PR head|Checkout trusted review tools|Remove project settings and memory files from the PR checkout|Claude second check|" ]' _ "$(job second-analyze)"
ok "the second model job's only secret is the Claude token, and it has no job-level env token" bash -c 'b=$1; [ "$(grep -o "secrets\.[A-Z_]*" <<< "$b" | sort -u)" = "secrets.CLAUDE_CODE_OAUTH_TOKEN" ] && ! grep -q "GH_TOKEN" <<< "$b"' _ "$(job second-analyze)"

[ "$fail" -eq 0 ] && echo "all passed" || { echo "failed"; exit 1; }

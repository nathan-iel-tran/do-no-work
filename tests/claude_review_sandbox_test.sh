#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SHOW="$ROOT/scripts/claude-review-show.sh"
WF="$ROOT/.github/workflows/claude-review.yml"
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

repo="$TMP/repo"
mkdir -p "$repo/src"
(
  cd "$repo" || exit 1
  git init -q -b main .
  git config user.email t@example.invalid
  git config user.name t
  seq 1 10 | sed 's/^/line /' > src/app.ts
  seq 1 10 | sed 's/^/line /' > src/util.ts
  echo "login" > src/login.ts
  git add .
  git commit -qm base
  git checkout -q -b two
  echo "changed" >> src/app.ts
  echo "changed" >> src/util.ts
  git add -A
  git commit -qm "PR text the author controls"
  git checkout -q main
)
HEAD_SHA=$(cd "$repo" && git rev-parse two)

show() { (cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" "$@"); }
refuses() {
  local out
  out=$(show "$@" 2>&1 > /dev/null)
  [ $? -ne 0 ] || return 1
  [ -n "$out" ]
}

REAL=$(cd "$repo" && git diff --text --no-renames main...two)
ok "diff prints the pull request diff" test "$(show diff)" = "$REAL"
ok "diff of one changed path prints only that file" bash -c '[ "$(grep -c "^diff --git" <<< "$1")" = 1 ]' _ "$(show diff src/app.ts)"
ok "stat prints a diffstat" bash -c 'grep -q "2 files changed" <<< "$1"' _ "$(show stat)"
ok "log prints the commits with their patches" bash -c 'grep -q "^commit " <<< "$1" && grep -q "^diff --git" <<< "$1"' _ "$(show log)"
ok "--help exits 0" bash "$SHOW" --help

planted="$TMP/planted.txt"
ok "replay: the old rule Bash(git log:*) admits git log --output, which writes author-controlled text anywhere" bash -c 'cd "$1" && git log -1 --format=%B --output="$2" two && grep -q "PR text the author controls" "$2"' _ "$repo" "$planted"
rm -f "$planted"
ok "--output on log is refused" refuses log -1 --format=%B "--output=$planted"
ok "--output on diff is refused" refuses diff "--output=$planted"
ok "--output on stat is refused" refuses stat "--output=$planted"
ok "no refused call wrote a file" test ! -e "$planted"
ok "--no-index is refused" refuses diff --no-index /dev/null /proc/self/environ
ok "a /proc path is refused" refuses diff /proc/self/environ
ok "a home file is refused" refuses diff "$HOME/.gitconfig"
ok "a parent traversal is refused" refuses diff ../../etc/passwd
ok "a file the pull request does not change is refused" refuses diff src/login.ts
ok "a revision is refused" refuses diff HEAD~1
ok "an option is refused" refuses diff -p
ok "an unknown mode is refused" refuses show HEAD
ok "one bad path among good ones refuses the whole call" refuses diff src/app.ts /etc/passwd

bad() { (cd "$repo" && env "$@" bash "$SHOW" diff > /dev/null 2>&1); [ $? -ne 0 ]; }
ok "a base that is an option is refused" bad REVIEW_BASE_REV=--output=/tmp/x REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a head that is not a full commit id is refused" bad REVIEW_BASE_REV=main REVIEW_HEAD_SHA=two
ok "a missing range is refused" bad -u REVIEW_BASE_REV -u REVIEW_HEAD_SHA

mkdir -p "$TMP/shim"
REAL_GIT=$(command -v git)
cat > "$TMP/shim/git" <<SHIM
#!/bin/bash
echo "\${GH_TOKEN:-unset}:\${CLAUDE_CODE_OAUTH_TOKEN:-unset}:\${GIT_DIR:-unset}" >> "$TMP/gitlog"
exec "$REAL_GIT" "\$@"
SHIM
chmod +x "$TMP/shim/git"
: > "$TMP/gitlog"
(cd "$repo" && PATH="$TMP/shim:$PATH" GH_TOKEN=sekret CLAUDE_CODE_OAUTH_TOKEN=sekret2 GIT_DIR=/elsewhere REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" diff > /dev/null 2>&1)
ok "git runs without a token or GIT_DIR in its environment" bash -c '[ -s "$1" ] && [ -z "$(grep -v "^unset:unset:unset$" "$1")" ]' _ "$TMP/gitlog"

marker="$TMP/fsmonitor-ran"
printf '#!/bin/bash\ntouch "%s"\nexit 0\n' "$marker" > "$TMP/fsmon.sh"
chmod +x "$TMP/fsmon.sh"
(cd "$repo" && git config core.fsmonitor "$TMP/fsmon.sh" && git config core.hooksPath "$TMP/nohooks" && git config diff.external "$TMP/fsmon.sh")
show diff > /dev/null 2>&1
show log > /dev/null 2>&1
ok "a planted fsmonitor, hooks path or external diff does not run" test ! -e "$marker"

step() { awk -v head="      - name: $1" '$0 == head { on = 1; print; next } on && /^      - name:/ { exit } on' "$WF"; }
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
ok "the wrapper is loaded from the trusted tools checkout" grep -q 'path: .claude-review-tools' "$WF"
ok "this repo's caller never loads the review tools from the PR's own head" bash -c '! grep -q "tools-ref" "$1"' _ "$ROOT/.github/workflows/review.yml"
ok "the model loads user settings only, never the PR's project, local or MCP config" grep -qE -- '--setting-sources user($| )' <<< "$ARGS"
ok "the settings removal runs after both checkouts and before the model" bash -c 'names=$(grep -E "^      - name:" "$1" | sed "s/^      - name: //"); order=$(grep -nxE "Checkout PR head|Checkout trusted verdict script|Remove project settings and memory files from the PR checkout|Claude review" <<< "$names" | sed "s/^[0-9]*://" | tr "\n" "|"); [ "$order" = "Checkout PR head|Checkout trusted verdict script|Remove project settings and memory files from the PR checkout|Claude review|" ]' _ "$WF"
ok "every checkout leaves no credential in the checkout" bash -c '[ "$(grep -c "uses: actions/checkout@" "$1")" = "$(grep -c "persist-credentials: false" "$1")" ]' _ "$WF"

settings_script=$(step "Remove project settings and memory files from the PR checkout" | awk '/run: /{sub(/^ *run: /, ""); print; exit}')
tree=$(mktemp -d)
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
scrub_cmd=$(jq -r '.hooks.SessionStart[0].hooks[0].command' <<< "$claude_settings")
ok "a trusted SessionStart hook takes the token out of the checkout's remote URL before the model's first tool call" bash -c 'grep -q "git remote set-url origin" <<< "$1" && ! grep -qE "x-access-token|secrets|github\.token|GH_TOKEN" <<< "$1"' _ "$scrub_cmd"
hook_tmp=$(mktemp -d)
(cd "$hook_tmp" && git init -q . && git remote add origin "https://x-access-token:sekret-token-value@github.com/o/r.git")
(cd "$hook_tmp" && GITHUB_SERVER_URL=https://github.com GITHUB_REPOSITORY=o/r sh -c "$scrub_cmd") > /dev/null 2>&1
ok "replay: after the hook, origin has no credential and still names the repository" bash -c 'u=$(cd "$1" && git remote get-url origin); [ "$u" = "https://github.com/o/r.git" ] && ! git -C "$1" config --local --list | grep -q sekret' _ "$hook_tmp"
ok "the prompt names the wrapper as the way to see the diff" grep -q 'claude-review-show.sh' "$WF"
ok "the prompt no longer hands out a free git command" bash -c '! sed -n "/prompt: |/,/claude_args:/p" "$1" | grep -qE "git (diff|log) "' _ "$WF"

[ "$fail" -eq 0 ] && echo "all passed" || { echo "failed"; exit 1; }

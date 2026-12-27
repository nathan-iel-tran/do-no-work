#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/claude/skills/backlog/flip-todo-on-merge.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir -p "$HOME" "$tmp/bin" "$tmp/repo"

stub_install "$tmp/bin" gh <<'GH'
#!/bin/bash
echo "$*" >> "$FAKE_DIR/calls"
case "$1 $2" in
  "pr list") echo 7 ;;
  "pr view") cat "$FAKE_DIR/view.json" ;;
  "pr diff")
    [ -f "$FAKE_DIR/diff.fail" ] && { echo "HTTP 406: diff too large" >&2; exit 1; }
    cat "$FAKE_DIR/diff.txt" ;;
  *) exit 1 ;;
esac
GH
export PATH="$tmp/bin:$PATH" FAKE_DIR="$tmp/fake"
mkdir -p "$FAKE_DIR"
git -C "$tmp/repo" init -q
git -C "$tmp/repo" remote add origin git@github.com:me/repo.git

check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got '$2', want '$3')"; fail=1; fi
}

setup() {
  printf '%s\n' '{"title":"[feat-169] add thing","headRefName":"feat-169-add-thing","number":7}' > "$FAKE_DIR/view.json"
  rm -f "$FAKE_DIR/diff.fail" "$FAKE_DIR/calls"
  cat > "$FAKE_DIR/diff.txt" <<'DIFF'
diff --git a/src/app.sh b/src/app.sh
--- a/src/app.sh
+++ b/src/app.sh
@@ -1 +1,2 @@
+- [ ] feat-169 not in todo file
diff --git a/TODO.md b/TODO.md
--- a/TODO.md
+++ b/TODO.md
@@ -1,2 +1,3 @@
 # Todo
+- [ ] feat-169 apply on host later
 - [ ] unrelated
DIFF
  cat > "$tmp/repo/TODO.md" <<'TODO'
# Todo
- [ ] feat-169 original task
- [ ] feat-169 apply on host later
- [x] feat-169 already done
- [ ] feat-1690 other id
- [ ] unrelated
TODO
}

run() { (cd "$tmp/repo" && bash "$SCRIPT" "$@" 2>&1 < /dev/null); }
line() { sed -n "${1}p" "$tmp/repo/TODO.md"; }

setup
out="$(run 7)"
check "pre-existing line flips" "$(line 2)" "- [x] feat-169 original task"
check "line added by the PR stays open" "$(line 3)" "- [ ] feat-169 apply on host later"
check "already ticked line untouched" "$(line 4)" "- [x] feat-169 already done"
check "longer id not matched" "$(line 5)" "- [ ] feat-1690 other id"
check "unrelated line untouched" "$(line 6)" "- [ ] unrelated"
case $out in *"Lines flipped      : 1"*) echo "ok   summary counts one flip" ;; *) echo "FAIL summary: $out"; fail=1 ;; esac

setup
before="$(cat "$tmp/repo/TODO.md")"
out="$(run 7 --dry-run)"
check "dry-run writes nothing" "$(cat "$tmp/repo/TODO.md")" "$before"
case $out in *"DRY-RUN"*"would flip"*|*"Would flip"*) echo "ok   dry-run reports the flip" ;; *) echo "FAIL dry-run output: $out"; fail=1 ;; esac

setup
touch "$FAKE_DIR/diff.fail"
rc=0
out="$(run 7)" || rc=$?
check "diff failure exits 0" "$rc" "0"
check "diff failure flips nothing" "$(cat "$tmp/repo/TODO.md")" "$before"
case $out in *"gh pr diff"*"nothing flipped"*) echo "ok   diff failure is logged" ;; *) echo "FAIL diff failure log: $out"; fail=1 ;; esac

setup
printf '%s' '{"tool":"Bash","tool_input":{"command":"gh pr merge 7 --squash"}}' | (cd "$tmp/repo" && bash "$SCRIPT" >/dev/null 2>&1)
check "PR number read from hook stdin" "$(line 2)" "- [x] feat-169 original task"
check "stdin path still skips added line" "$(line 3)" "- [ ] feat-169 apply on host later"

setup
printf '%s\n' '{"title":"fix things","headRefName":"misc","number":7}' > "$FAKE_DIR/view.json"
out="$(run 7)"
check "no IDs flips nothing" "$(cat "$tmp/repo/TODO.md")" "$before"

setup
rm "$tmp/repo/TODO.md"
rc=0
out="$(run 7)" || rc=$?
check "missing TODO.md exits 0" "$rc" "0"

setup
printf '%s\n' '{"title":"[feat-48] sandbox","headRefName":"feat-48-sandbox","number":7}' > "$FAKE_DIR/view.json"
: > "$FAKE_DIR/diff.txt"
cat > "$tmp/repo/TODO.md" <<'TODO'
# Todo
- [ ] feat-48 follow-up: x
- [ ] feat-48 evidence: y
- [ ] feat-48 follow-ups (out of scope): z
- [ ] feat-48 thing
- [ ] `claude-review` (feat-48 follow-up): later mention
- [ ] feat-48 Follow-Up: mixed case
- [ ] feat-48: follow-up: colon before the word
- [ ] feat-48 follow-upgrade is a different word
TODO
out="$(run 7)"
check "follow-up line stays open" "$(line 2)" "- [ ] feat-48 follow-up: x"
check "evidence line stays open" "$(line 3)" "- [ ] feat-48 evidence: y"
check "follow-ups line stays open" "$(line 4)" "- [ ] feat-48 follow-ups (out of scope): z"
check "real line beside follow-ups flips" "$(line 5)" "- [x] feat-48 thing"
check "id mentioned mid-line stays open" "$(line 6)" '- [ ] `claude-review` (feat-48 follow-up): later mention'
check "follow-up match ignores case" "$(line 7)" "- [ ] feat-48 Follow-Up: mixed case"
check "colon before the word still follow-up" "$(line 8)" "- [ ] feat-48: follow-up: colon before the word"
check "follow-upgrade is not follow-up" "$(line 9)" "- [x] feat-48 follow-upgrade is a different word"
case $out in *"Lines flipped      : 2"*) echo "ok   summary counts two flips" ;; *) echo "FAIL summary: $out"; fail=1 ;; esac
case $out in *"Skipped (follow-up/evidence): 5"*) echo "ok   summary counts five follow-up skips" ;; *) echo "FAIL follow-up summary: $out"; fail=1 ;; esac

hook() { printf '%s' "$1" | (cd "$tmp/repo" && bash "$SCRIPT" 2>&1); }
calls() { cat "$FAKE_DIR/calls" 2>/dev/null || true; }

setup
before="$(cat "$tmp/repo/TODO.md")"
rc=0
run >/dev/null || rc=$?
check "no PR number exits 0" "$rc" "0"
check "no PR number flips nothing" "$(cat "$tmp/repo/TODO.md")" "$before"
check "no PR number makes no gh call" "$(calls)" ""

setup
hook '{"tool":"Bash","tool_input":{"command":"git commit -m \"[NO-TICKET] chore: x\""}}' >/dev/null
check "non-merge command flips nothing" "$(cat "$tmp/repo/TODO.md")" "$before"
check "non-merge command makes no gh call" "$(calls)" ""

setup
hook '{"tool":"Bash","tool_input":{"command":"gh pr merge 7 -R someone/other --squash"}}' >/dev/null
check "merge in another repo flips nothing" "$(cat "$tmp/repo/TODO.md")" "$before"

setup
hook '{"tool":"Bash","tool_input":{"command":"gh pr merge 7 --repo me/repo --squash"}}' >/dev/null
check "merge naming the cwd repo flips" "$(line 2)" "- [x] feat-169 original task"
case $(calls) in *"pr view 7 -R me/repo"*"pr diff 7 -R me/repo"*) echo "ok   gh calls carry the named repo" ;; *) echo "FAIL gh calls: $(calls)"; fail=1 ;; esac

exit $fail

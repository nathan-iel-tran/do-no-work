#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/claude/skills/backlog/flip-todo-on-merge.sh"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir -p "$HOME" "$tmp/bin" "$tmp/repo"

cat > "$tmp/bin/gh" <<'GH'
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
chmod +x "$tmp/bin/gh"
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
+- [ ] **[ops] feat-169 apply on host** later
 - [ ] unrelated
DIFF
  cat > "$tmp/repo/TODO.md" <<'TODO'
# Todo
- [ ] feat-169 original task
- [ ] **[ops] feat-169 apply on host** later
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
check "line added by the PR stays open" "$(line 3)" "- [ ] **[ops] feat-169 apply on host** later"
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
check "stdin path still skips added line" "$(line 3)" "- [ ] **[ops] feat-169 apply on host** later"

setup
printf '%s\n' '{"title":"fix things","headRefName":"misc","number":7}' > "$FAKE_DIR/view.json"
out="$(run 7)"
check "no IDs flips nothing" "$(cat "$tmp/repo/TODO.md")" "$before"

setup
rm "$tmp/repo/TODO.md"
rc=0
out="$(run 7)" || rc=$?
check "missing TODO.md exits 0" "$rc" "0"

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

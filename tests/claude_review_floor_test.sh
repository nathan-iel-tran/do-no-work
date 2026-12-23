#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/scripts/claude-review-lib"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# shellcheck source=/dev/null
. "$LIB/policy.sh"
# shellcheck source=/dev/null
. "$LIB/ledger.sh"
# shellcheck source=/dev/null
. "$LIB/outcome.sh"
# shellcheck source=/dev/null
. "$REPO/tests/claude_review_fixture.sh"

DEFAULTS=$(policy_defaults)

EXPECTED_FLOOR='[".github/review-policy.json",".github/workflows/review.yml",".github/workflows/claude-review.yml","examples/claude-review-caller.yml","scripts/claude-review-*","scripts/claude-review-lib/**","claude/hooks/gate-self-merge.sh","claude/hooks/autonomy-gate.sh","claude/hooks/autonomy_gate.py","claude/hooks/autonomy-toggle.sh","claude/hooks/push-guard.py","claude/hooks/openspec-autonomy.sh","claude/hooks/guard-log.sh","claude/hooks/guard_log.py","claude/settings.example.json"]'
check "the built-in human_floor is exactly the designed list" "[ \"\$(jq -c .human_floor '$LIB/default-policy.json')\" = '$EXPECTED_FLOOR' ]"

FLOOR=()
while IFS= read -r g; do FLOOR+=("$g"); done < <(jq -r '.human_floor[]' "$LIB/default-policy.json")

floor_of() {
  local changed
  changed=$(jq -n --arg p "$1" --arg o "${2:-100644}" --arg n "${3:-100644}" --argjson b "${4:-false}" \
    '[{path: $p, added: 1, deleted: 0, binary: $b, mode_old: $o, mode_new: $n}]')
  classify_files "$changed" "${5:-$DEFAULTS}" | jq -r '.[0].human_floor'
}
is_floor() { [ "$(floor_of "$@")" = true ]; }
not_floor() { [ "$(floor_of "$@")" = false ]; }
tier_of() {
  local changed
  changed=$(jq -n --arg p "$1" '[{path: $p, added: 1, deleted: 0, binary: false, mode_old: "100644", mode_new: "100644"}]')
  classify_files "$changed" "$DEFAULTS" | jq -r '.[0].tier'
}

FLOOR_PATHS=(
  .github/review-policy.json .github/workflows/review.yml .github/workflows/claude-review.yml
  examples/claude-review-caller.yml
  scripts/claude-review-verdict.sh scripts/claude-review-inputs.sh scripts/claude-review-show.sh
  scripts/claude-review-collect.sh scripts/claude-review-second-input.sh scripts/claude-review-second-check.sh
  scripts/claude-review-lib/policy.sh scripts/claude-review-lib/second-check-eval.json scripts/claude-review-lib/deep/x.jq
  claude/hooks/gate-self-merge.sh claude/hooks/autonomy-gate.sh claude/hooks/autonomy_gate.py
  claude/hooks/autonomy-toggle.sh claude/hooks/push-guard.py claude/hooks/openspec-autonomy.sh
  claude/hooks/guard-log.sh claude/hooks/guard_log.py
  claude/settings.example.json
)
for p in "${FLOOR_PATHS[@]}"; do
  check "floor (built-in policy alone): $p" "is_floor '$p'"
done

for p in scripts/claude-review-collect.sh claude/settings.example.json; do
  check "floor with no repo policy file, T1 or T2 alike: $p" "is_floor '$p' 100644 100644 false \"\$DEFAULTS\""
done

for p in Claude/Settings.Example.json SCRIPTS/claude-review-show.sh .GitHub/Workflows/Claude-Review.yml \
  CLAUDE/HOOKS/PUSH-GUARD.PY Scripts/Claude-Review-Lib/Policy.sh Examples/Claude-Review-Caller.yml; do
  check "floor, case variant: $p" "is_floor '$p'"
done

check "floor: a symlink committed at a floor path" "is_floor scripts/claude-review-x.sh 000000 120000"
check "floor: a floor file turned into a symlink" "is_floor claude/settings.example.json 100644 120000"
check "floor: a deleted floor file" "is_floor claude/hooks/gate-self-merge.sh 100755 000000"
check "floor: a binary file at a floor path is skipped as binary and still floor" "[ \"\$(classify_files '[{\"path\":\"scripts/claude-review-x.bin\",\"added\":0,\"deleted\":0,\"binary\":true,\"mode_old\":\"000000\",\"mode_new\":\"100644\"}]' \"\$DEFAULTS\" | jq -c '.[0] | [.human_floor, .skip_reason]')\" = '[true,\"binary\"]' ]"
check "floor: a floor path git quotes (control character in the name)" "is_floor '\"scripts/claude-review-lib/a\\tb.sh\"'"
check "floor: a quoted path outside the floor is not floor" "not_floor '\"src/a\\tb.ts\"'"
check "floor: a floor path skipped as generated is still floor" "[ \"\$(classify_files '[{\"path\":\"scripts/claude-review-x.min.js\",\"added\":1,\"deleted\":0,\"binary\":false,\"mode_old\":\"100644\",\"mode_new\":\"100644\"}]' \"\$DEFAULTS\" | jq -c '.[0] | [.human_floor, .skip_reason]')\" = '[true,\"generated\"]' ]"

for p in claude/hooks/stop-gate.sh claude/hooks/block-secrets.sh claude/hooks/worktree-guard.sh claude/hooks/session-context.sh \
  bin/team-dispatch bin/team-lib.sh bin/dnw-apply claude/agents/eng.md claude/settings.json \
  scripts/claude-reviewer.sh scripts/claude-review scripts/review-eval/review-eval scripts/changelog.sh \
  .github/workflows/ci.yml examples/claude-review-caller.yaml src/app.ts docs/config.md README.md; do
  check "not floor: $p" "not_floor '$p'"
done

check "AI-checkable guard: claude/hooks/stop-gate.sh is T2 but not floor" "[ \"\$(tier_of claude/hooks/stop-gate.sh)\" = T2 ] && not_floor claude/hooks/stop-gate.sh"
for p in claude/hooks/block-secrets.sh claude/hooks/worktree-guard.sh; do
  check "AI-checkable guard: $p is T2 but not floor" "[ \"\$(tier_of $p)\" = T2 ] && not_floor $p"
done

check "floor: every tracked scripts/claude-review-* file is floor" "
  missing=\$(git -C '$REPO' ls-files | grep -E '^scripts/claude-review-' | while IFS= read -r f; do is_floor \"\$f\" || echo \"\$f\"; done); [ -z \"\$missing\" ] || { echo \"\$missing\" >&2; false; }"
check "floor: every non-wildcard floor glob names a tracked file" "
  missing=''
  for g in \"\${FLOOR[@]}\"; do
    case \"\$g\" in *'*'*) continue ;; esac
    [ -n \"\$(git -C '$REPO' ls-files -- \"\$g\")\" ] || missing=\"\$missing \$g\"
  done
  [ -z \"\$missing\" ] || { echo \"not tracked:\$missing\" >&2; false; }"

check "review_config: every glob matches a human_floor glob" "
  missing=''
  while IFS= read -r g; do
    any_glob_nocase \"\$g\" \"\${FLOOR[@]}\" || missing=\"\$missing \$g\"
  done < <(jq -r '.review_config[]' '$LIB/default-policy.json')
  [ -z \"\$missing\" ] || { echo \"review_config outside the floor:\$missing\" >&2; false; }"
check "review_config: every review_config file classifies as floor too" "
  while IFS= read -r g; do
    case \"\$g\" in *'*'*) continue ;; esac
    is_floor \"\$g\" || exit 1
  done < <(jq -r '.review_config[]' '$LIB/default-policy.json')"

HOOKS_DIR="$REPO/claude/hooks"
RUNTIME_ONLY="push-main-allow.txt"

hook_refs() {
  local f="$1" name file tok
  grep -oE '(dirname "(\$0|\$\{BASH_SOURCE\[0\]\})"\)|\$\{?(HERE|HOOK_DIR|HOOKS_DIR|SCRIPT_DIR)\}?)/[A-Za-z0-9_.-]+' "$f" |
    sed -E 's#^.*/##'
  grep -oE 'load_module\(["'"'"'][^"'"'"']+["'"'"'](, *["'"'"'][^"'"'"']+["'"'"'])?\)' "$f" |
    sed -E 's/^load_module\(["'"'"']([^"'"'"']+)["'"'"'](, *["'"'"']([^"'"'"']+)["'"'"'])?\)$/\1 \3/' |
    while read -r name file; do
      if [ -n "$file" ]; then echo "$file"; else echo "$name.py"; fi
    done
  grep -oE 'os\.path\.join\((HERE|os\.path\.dirname\(os\.path\.abspath\(__file__\)\)), *["'"'"'][^"'"'"']+["'"'"']' "$f" |
    sed -E 's/^.*, *["'"'"']([^"'"'"']+)["'"'"']$/\1/'
  grep -E '^[[:space:]]*(import|from)[[:space:]]' "$f" | sed -E 's/^[[:space:]]*(import|from)[[:space:]]+//' | tr -c 'A-Za-z0-9_\n' '\n' |
    while read -r tok; do
      [ -n "$tok" ] && [ -e "$HOOKS_DIR/$tok.py" ] && echo "$tok.py"
    done
  return 0
}

floor_hook_files() {
  local g
  for g in "${FLOOR[@]}"; do
    case "$g" in claude/hooks/*) echo "${g#claude/hooks/}" ;; esac
  done
}

unlisted_refs() {
  local dir="$1" hook ref
  while IFS= read -r hook; do
    [ -f "$dir/$hook" ] || continue
    hook_refs "$dir/$hook" | sort -u | while IFS= read -r ref; do
      [ "$ref" = "$RUNTIME_ONLY" ] && continue
      any_glob_nocase "claude/hooks/$ref" "${FLOOR[@]}" || echo "$hook -> $ref"
    done
  done < <(floor_hook_files)
}

REFS_ALL=$(for h in $(floor_hook_files); do hook_refs "$HOOKS_DIR/$h"; done | sort -u | paste -sd' ' -)
check "floor hooks: the scan finds the known sibling references" "[[ ' $REFS_ALL ' == *' guard-log.sh '* && ' $REFS_ALL ' == *' push-guard.py '* && ' $REFS_ALL ' == *' autonomy_gate.py '* && ' $REFS_ALL ' == *' guard_log.py '* ]]"
check "floor hooks: the scan finds the runtime-only allow list push-guard reads" "[[ ' $REFS_ALL ' == *' $RUNTIME_ONLY '* ]]"
check "floor hooks: the runtime-only file is never tracked (else it must join the floor)" "[ -z \"\$(git -C '$REPO' ls-files -- 'claude/hooks/$RUNTIME_ONLY')\" ]"
check "floor hooks: every file a floor hook loads from its own directory matches a floor glob" "[ -z \"\$(unlisted_refs '$HOOKS_DIR')\" ]"

COPY="$TMP/hooks"
mkdir -p "$COPY"
for h in $(floor_hook_files); do cp "$HOOKS_DIR/$h" "$COPY/$h"; done
check "floor hooks: a clean copy of the hooks passes the same scan" "[ -z \"\$(unlisted_refs '$COPY')\" ]"

printf '%s\n' '. "$(dirname "$0")/extra-helper.sh"' >> "$COPY/gate-self-merge.sh"
check "floor hooks: a sourced sibling off the floor fails the scan and names it" "[[ \"\$(unlisted_refs '$COPY')\" == *'gate-self-merge.sh -> extra-helper.sh'* ]]"
cp "$HOOKS_DIR/gate-self-merge.sh" "$COPY/gate-self-merge.sh"

printf '%s\n' 'load_module("extra_mod")' >> "$COPY/autonomy_gate.py"
check "floor hooks: load_module(name) of an unlisted sibling fails and names name.py" "[[ \"\$(unlisted_refs '$COPY')\" == *'autonomy_gate.py -> extra_mod.py'* ]]"
cp "$HOOKS_DIR/autonomy_gate.py" "$COPY/autonomy_gate.py"

printf '%s\n' 'load_module("x", "extra-two.py")' >> "$COPY/autonomy_gate.py"
check "floor hooks: load_module(name, file) of an unlisted sibling fails and names the file" "[[ \"\$(unlisted_refs '$COPY')\" == *'autonomy_gate.py -> extra-two.py'* ]]"
cp "$HOOKS_DIR/autonomy_gate.py" "$COPY/autonomy_gate.py"

printf '%s\n' 'DATA = os.path.join(HERE, "extra-data.json")' >> "$COPY/autonomy_gate.py"
check "floor hooks: os.path.join(HERE, file) of an unlisted sibling fails and names the file" "[[ \"\$(unlisted_refs '$COPY')\" == *'autonomy_gate.py -> extra-data.json'* ]]"
cp "$HOOKS_DIR/autonomy_gate.py" "$COPY/autonomy_gate.py"

printf '%s\n' 'import rules_gate' >> "$COPY/push-guard.py"
check "floor hooks: importing a sibling hook module off the floor fails and names it" "[[ \"\$(unlisted_refs '$COPY')\" == *'push-guard.py -> rules_gate.py'* ]]"
cp "$HOOKS_DIR/push-guard.py" "$COPY/push-guard.py"
check "floor hooks: restoring the copies passes again" "[ -z \"\$(unlisted_refs '$COPY')\" ]"

repo="$TMP/repo"
mkdir -p "$repo"
(
  cd "$repo" || exit 1
  git init -q -b main .
  git config user.email t@example.invalid
  git config user.name t
  mkdir -p claude/hooks scripts src
  echo 'echo gate' > claude/hooks/gate-self-merge.sh
  echo '{}' > claude/settings.example.json
  echo 'echo collect' > scripts/claude-review-collect.sh
  echo 'x' > src/app.ts
  git add -A
  git commit -qm base
  git checkout -q -b pr
  git mv claude/hooks/gate-self-merge.sh claude/hooks/gate.sh
  echo '{"a":1}' > Claude-Settings.json
  ln -s src/app.ts scripts/claude-review-x.sh
  git rm -q scripts/claude-review-collect.sh
  mkdir -p scripts/claude-review-lib
  echo 'z' > "$(printf 'scripts/claude-review-lib/a\tb.sh')"
  echo 'y' >> src/app.ts
  git add -A
  git commit -qm pr
  git config core.ignorecase false
  variant_blob=$(echo '{}' | git hash-object -w --stdin)
  variant_tree=$(printf '100644 blob %s\tSettings.Example.json\n' "$variant_blob" | git mktree)
  variant_root=$({ git ls-tree HEAD; printf '040000 tree %s\tClaude\n' "$variant_tree"; } | git mktree)
  git update-ref refs/heads/prcase "$(git commit-tree "$variant_root" -p HEAD -m variant)"
)
PR_HEAD=$(cd "$repo" && git rev-parse prcase)
PR_FILES=$(cd "$repo" && changed_files_json main "$PR_HEAD")
PR_CLASSIFIED=$(classify_files "$PR_FILES" "$DEFAULTS")
flag_of() { jq -r --arg p "$1" '.[] | select(.path == $p) | .human_floor' <<< "$PR_CLASSIFIED"; }
check "git: renaming a floor hook away counts through the deleted old path" "[ \"\$(flag_of claude/hooks/gate-self-merge.sh)\" = true ]"
check "git: the rename's new name is its own, non-floor path" "[ \"\$(flag_of claude/hooks/gate.sh)\" = false ]"
check "git: a case variant of the deny-rules file added by a PR is floor" "[ \"\$(flag_of Claude/Settings.Example.json)\" = true ]"
check "git: a symlink committed at a floor path is floor" "[ \"\$(flag_of scripts/claude-review-x.sh)\" = true ]"
check "git: a deleted review script is floor" "[ \"\$(flag_of scripts/claude-review-collect.sh)\" = true ]"
check "git: a floor path that git quotes in the diff is floor" "[ \"\$(jq -r '.[] | select(.path | startswith(\"\\\"scripts/claude-review-lib/a\")) | .human_floor' <<< \"\$PR_CLASSIFIED\")\" = true ]"
check "git: an ordinary file in the same PR is not floor" "[ \"\$(flag_of src/app.ts)\" = false ] && [ \"\$(flag_of Claude-Settings.json)\" = false ]"

mini_policy_repo() {
  local dir="$1" policy="$2"
  mkdir -p "$dir/.github"
  (
    cd "$dir" || exit 1
    git init -q -b main .
    git config user.email t@example.invalid
    git config user.name t
    echo base > a.txt
    printf '%s' "$policy" > .github/review-policy.json
    git add -A
    git commit -qm base
  )
}
repo_policy() { (cd "$1" && policy_load main .github/review-policy.json); }

mini_policy_repo "$TMP/polrepo" '{"human_floor":["deploy/**"]}'
REPO_POLICY=$(repo_policy "$TMP/polrepo")
check "repo policy: a repo human_floor glob makes its paths floor" "is_floor deploy/run.sh 100644 100644 false '$REPO_POLICY'"
check "repo policy: the built-in floor still applies" "is_floor claude/settings.example.json 100644 100644 false '$REPO_POLICY'"
check "repo policy: other paths stay off the floor" "not_floor src/app.ts 100644 100644 false '$REPO_POLICY'"

cat > "$TMP/gh" <<'STUB'
echo "$*" >> "$LOG"
case "$1 $2" in
  "pr comment") cat > "$COMMENT" ;;
  "pr view")
    jq -n -c --arg h "$STUB_HEAD" '{headRefOid: $h, baseRefName: "main", labels: []}'
    ;;
  "label list") echo '[{"name":"needs-human"},{"name":"REVIEWED"}]' ;;
esac
exit 0
STUB
chmod +x "$TMP/gh"
e2e="$TMP/e2e"
cr_repo "$e2e"
cr_branch "$e2e" floorpr claude/settings.example.json
cr_branch "$e2e" collectpr scripts/claude-review-collect.sh
cr_branch "$e2e" plainpr src/app.ts
(
  cd "$e2e" || exit 1
  git checkout -q -B badpolicy main
  printf '{"second_check": {"mode": "auto"}}' > .github/review-policy.json
  git add -A && git commit -qm "bad policy"
  git checkout -q -B badpr badpolicy
  echo "changed" >> src/app.ts
  git add -A && git commit -qm "change under a bad policy"
  git checkout -q main
)
WS=/runner/work/r/r
export LOG="$TMP/log" COMMENT="$TMP/comment.md"
FAKEBIN="$TMP/failing-ls-tree"
mkdir -p "$FAKEBIN"
printf '#!/bin/bash\nfor a in "$@"; do\n  [ "$a" = ls-tree ] && { echo "fatal: simulated ls-tree failure" >&2; exit 128; }\ndone\nexec "%s" "$@"\n' "$(command -v git)" > "$FAKEBIN/git"
chmod +x "$FAKEBIN/git"
verdict() {
  local branch="$1" policy_rev="${2:-main}" sha
  : > "$LOG"
  : > "$COMMENT"
  printf '{"summary":"Looks fine.","findings":[]}' > "$TMP/review.json"
  cr_exec "$TMP/exec-$branch.json" "$WS" '[]' "$(cd "$e2e" && git diff "main...$branch")"
  exec_log_analyze "$TMP/exec-$branch.json" "$WS" > "$TMP/facts.json"
  sha=$(cd "$e2e" && git rev-parse "$branch")
  (
    cd "$e2e" || exit 1
    env PATH="${VERDICT_PATH:-$PATH}" GH="$TMP/gh" REPO=o/r PR=7 EXPECTED_SHA="$sha" BASE_REV=main POLICY_REV="$policy_rev" EXPECTED_BASE_REF=main \
      STRUCTURED_OUTPUT_FILE="$TMP/review.json" EXECUTION_FACTS_FILE="$TMP/facts.json" \
      LEDGER_OUT="$TMP/ledger.json" STUB_HEAD="$sha" \
      bash "$REPO/scripts/claude-review-verdict.sh"
  ) > "$TMP/out" 2>&1
  RC=$?
}
labelled() { grep -q -- "--add-label $1" "$LOG"; }

verdict plainpr
check "verdict: a clean first pass over an ordinary file still applies REVIEWED" "[ \$RC = 0 ] && labelled REVIEWED && ! labelled needs-human"
verdict floorpr
check "verdict: a clean first pass over the deny rules is needs-human" "[ \$RC = 0 ] && labelled needs-human && ! labelled REVIEWED"
check "verdict: the reason is human_floor and names the file" "jq -e '[.outcome.reasons[].code] | index(\"human_floor\")' '$TMP/ledger.json' >/dev/null && grep -qF 'claude/settings.example.json' '$COMMENT'"
check "verdict: the ledger flags the file as floor" "[ \"\$(jq -r '.files[] | select(.path == \"claude/settings.example.json\") | .human_floor' '$TMP/ledger.json')\" = true ]"
verdict collectpr
check "verdict: a clean first pass over claude-review-collect.sh is needs-human with human_floor" "[ \$RC = 0 ] && labelled needs-human && ! labelled REVIEWED && jq -e '[.outcome.reasons[].code] | index(\"human_floor\")' '$TMP/ledger.json' >/dev/null"
verdict badpr badpolicy
check "verdict: a repo policy with a bad second_check mode fails closed to needs-human" "[ \$RC = 1 ] && labelled needs-human && ! labelled REVIEWED && jq -e '[.outcome.reasons[] | select(.code == \"error\" and (.text | startswith(\"policy unreadable\")))] | length == 1' '$TMP/ledger.json' >/dev/null"
VERDICT_PATH="$FAKEBIN:$PATH" verdict plainpr
check "verdict: a failing git ls-tree reading the policy ends needs-human, never REVIEWED" "[ \$RC = 1 ] && labelled needs-human && ! labelled REVIEWED && jq -e '[.outcome.reasons[] | select(.code == \"error\" and (.text | startswith(\"policy unreadable\")))] | length == 1' '$TMP/ledger.json' >/dev/null"

exit "$fail"

#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LOG="$REPO/claude/commands/log.md"
PRUNE="$REPO/claude/commands/prune.md"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }
line_of() { grep -n "$1" "$2" | head -1 | cut -d: -f1; }

commit_step=$(awk '/^### [0-9]+\. Commit all changes/{f=1;next} /^### /{f=0} f' "$PRUNE")
sweep_step=$(awk '/^### [0-9]+\. Sweep dead worktrees/{f=1;next} /^### /{f=0} f' "$PRUNE")
log_report=$(awk '/^### [0-9]+\. Report/{f=1;next} /^### /{f=0} f' "$LOG")

check "log.md runs /prune" 'grep -q "/prune" "$LOG"'
check "log.md runs prune before Report" '[ "$(line_of "/prune" "$LOG")" -lt "$(line_of "^### .*Report" "$LOG")" ]'
check "log.md Report includes prune output" 'printf "%s\n" "$log_report" | grep -q "/prune"'
check "prune.md sweep step found" '[ -n "$sweep_step" ]'
check "prune.md calls safe-worktree-remove --sweep" 'printf "%s\n" "$sweep_step" | grep -q "safe-worktree-remove --sweep"'
check "prune.md sweep is one plain call per repo" 'printf "%s\n" "$sweep_step" | grep -q "one plain Bash call per repo"'
check "prune.md sweep skips linked worktrees" 'printf "%s\n" "$sweep_step" | grep -q "skip directories that are themselves linked worktrees"'
check "prune.md sweep forbids rm, remove --force, branch -D" 'printf "%s\n" "$sweep_step" | grep -q "Never use .rm., .git worktree remove --force. or .git branch -D."'
check "prune.md --dry-run is an option, not the default" 'printf "%s\n" "$sweep_step" | grep -q -- "--dry-run. is an option when asked, not the default"'
check "prune.md commit step found" '[ -n "$commit_step" ]'
check "prune.md commit step has no && chains" '! printf "%s\n" "$commit_step" | grep -q "&&"'
check "prune.md personal-kb push is plain" 'printf "%s\n" "$commit_step" | grep -q "personal-kb push\`\$"'
check "prune.md commit step has no force or main push" '! printf "%s\n" "$commit_step" | grep -Eq "push.*(--force|-f |origin main|origin HEAD:main)"'
check "prune.md other repos go through gh pr create" 'printf "%s\n" "$commit_step" | grep -q "gh pr create"'
check "prune.md decides read-only before it makes a worktree" '[ "$(line_of "^### [0-9]*\. Check each active repo (read-only)" "$PRUNE")" -lt "$(line_of "worktree add" "$PRUNE")" ]'
check "prune.md makes the worktree before the commit step" '[ "$(line_of "worktree add" "$PRUNE")" -lt "$(line_of "^### [0-9]*\. Commit all changes" "$PRUNE")" ]'
check "prune.md skips a repo with nothing to prune" 'grep -q "A repo with no edits to make gets no worktree and no branch" "$PRUNE"'

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'rm -rf "$TMP"' EXIT
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null
mkdir "$TMP/bin"
printf '#!/bin/bash\ncase "$*" in "pr list -R acme/demo --state open --json headRefName --jq "*) cat "$FAKE_OPEN_PRS";; *) exit 1;; esac\n' > "$TMP/bin/gh"
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$REPO/bin:$PATH" FAKE_OPEN_PRS="$TMP/open_prs"
documented() { grep -o "\`[^\`]*$1[^\`]*\`" "$PRUNE" | head -1 | tr -d '`'; }
as_run() { printf '%s\n' "$1" | sed -e "s|~/Github|$TMP/Github|g" -e "s|<worktree>|$TMP/Github/demo-prune-$2|g" -e "s|<owner>|acme|g" -e "s|<repo>|demo|g" -e "s|<stamp>|$2|g"; }
run_doc() { rc=0; eval "$(as_run "$1" "$2")" > "$TMP/out" 2> "$TMP/err" || rc=$?; }
has_branch() { git -C "$TMP/Github/demo" show-ref --verify --quiet "refs/heads/$1"; }

git init -q -b main "$TMP/seed"
echo "# plan" > "$TMP/seed/PLAN.md"
git -C "$TMP/seed" add PLAN.md
git -C "$TMP/seed" commit -q -m base
git clone -q --bare "$TMP/seed" "$TMP/origin.git"
mkdir "$TMP/Github"
git clone -q "$TMP/origin.git" "$TMP/Github/demo"

add_wt=$(documented "worktree add")
remove_wt=$(documented "safe-worktree-remove <worktree>")
stage=$(documented "<worktree> add ")
commit=$(documented "<worktree> commit ")
check "prune.md documents the worktree, removal, stage and commit commands" '[ -n "$add_wt" ] && [ -n "$remove_wt" ] && [ -n "$stage" ] && [ -n "$commit" ]'

open_prs=$(documented "gh pr list")
skip_prefix=$(grep -o "prints a branch starting with \`[^\`]*\`" "$PRUNE" | head -1 | cut -d'`' -f2)
made_branch=$(printf '%s\n' "$add_wt" | sed -n 's/.* -b \([^ ]*\)<stamp> .*/\1/p')
check "prune.md documents the open prune PR lookup and its branch prefix" '[ -n "$open_prs" ] && [ -n "$skip_prefix" ]'
check "the open-PR skip prefix is the prefix of the branch /prune makes" '[ -n "$made_branch" ] && [ "$skip_prefix" = "$made_branch" ]'
printf 'feat-1-other\n%s20260101-000000\n' "$made_branch" > "$FAKE_OPEN_PRS"
run_doc "$open_prs" 20260102-030405
check "documented lookup finds a repo whose prune PR is still open" '[ $rc -eq 0 ] && grep -q "^$skip_prefix" "$TMP/out"'
printf 'feat-1-other\n' > "$FAKE_OPEN_PRS"
run_doc "$open_prs" 20260102-030405
check "documented lookup finds nothing when only other PRs are open" '[ $rc -eq 0 ] && ! grep -q "^$skip_prefix" "$TMP/out"'

run_doc "$add_wt" 20260102-030405
check "documented worktree add works" '[ $rc -eq 0 ] && [ -d "$TMP/Github/demo-prune-20260102-030405" ]'
run_doc "$add_wt" 20260102-030406
check "a second run the same day does not collide with the first" '[ $rc -eq 0 ] && [ -d "$TMP/Github/demo-prune-20260102-030406" ] && [ -d "$TMP/Github/demo-prune-20260102-030405" ]'

check "an unedited prune worktree has a clean status" '[ -z "$(git -C "$TMP/Github/demo-prune-20260102-030405" status --porcelain)" ]'
run_doc "$remove_wt" 20260102-030405
check "documented removal takes an unchanged worktree and its branch" '[ $rc -eq 0 ] && [ ! -d "$TMP/Github/demo-prune-20260102-030405" ] && ! has_branch chore-prune-20260102-030405'
check "the removal leaves the other run and the primary checkout alone" '[ -d "$TMP/Github/demo-prune-20260102-030406" ] && has_branch chore-prune-20260102-030406 && [ -f "$TMP/Github/demo/PLAN.md" ]'

echo "# plan (done)" > "$TMP/Github/demo-prune-20260102-030406/PLAN.md"
run_doc "$stage" 20260102-030406
check "documented stage works in a repo with no CHANGELOG.md or CLAUDE.md" '[ $rc -eq 0 ]'
run_doc "$commit" 20260102-030406
check "documented commit records the edit" '[ $rc -eq 0 ] && [ "$(git -C "$TMP/Github/demo-prune-20260102-030406" log --format=%s -1)" = "chore: prune docs for context efficiency" ]'
run_doc "$remove_wt" 20260102-030406
check "documented removal refuses a worktree with an unpushed commit" '[ $rc -eq 1 ] && [ -d "$TMP/Github/demo-prune-20260102-030406" ] && has_branch chore-prune-20260102-030406'
check "the primary checkout is never edited" '[ -z "$(git -C "$TMP/Github/demo" status --porcelain)" ] && [ "$(cat "$TMP/Github/demo/PLAN.md")" = "# plan" ]'

exit $fail

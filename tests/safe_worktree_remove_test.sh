#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SWR="$REPO/bin/safe-worktree-remove"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(cd "$(mktemp -d)" && pwd -P)"
trap 'kill $(jobs -p) 2>/dev/null || true; rm -rf "$TMP"' EXIT
mkdir "$TMP/bin"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
echo "$PWD $*" >> "$FAKE_GH/calls.log"
[ ! -f "$FAKE_GH/fail" ] || { echo "gh: HTTP 502" >&2; exit 1; }
case "$*" in
  *"--state merged"*"headRefOid"*) cat "$FAKE_GH/merged.json" ;;
  *"--head"*"--state merged"*) [ ! -f "$FAKE_GH/single_merged" ] || echo 7 ;;
  *) echo "gh: unexpected: $*" >&2; exit 1 ;;
esac
FAKE
export PATH="$TMP/bin:$PATH" FAKE_GH="$TMP/gh"
export GIT_AUTHOR_NAME=t GIT_AUTHOR_EMAIL=t@example.com GIT_COMMITTER_NAME=t GIT_COMMITTER_EMAIL=t@example.com
export GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

n=0
fixture() {
  n=$((n + 1))
  W="$TMP/case$n"
  mkdir -p "$W" "$FAKE_GH"
  find "$FAKE_GH" -type f -delete
  echo "[]" > "$FAKE_GH/merged.json"
  M="$W/main"
  git init -q -b main "$M"
  echo base > "$M/f"
  git -C "$M" add f
  git -C "$M" commit -q -m base
  MERGED=""
}
mkwt() {
  git -C "$M" worktree add -q -b "$1" "$W/$1"
  echo "$1" > "$W/$1/$1.txt"
  git -C "$W/$1" add "$1.txt"
  git -C "$W/$1" commit -q -m "$1"
}
head_of() { git -C "$W/$1" rev-parse HEAD; }
merged() {
  local sha=${2:-$(head_of "$1")}
  MERGED="$MERGED{\"headRefName\":\"$1\",\"headRefOid\":\"$sha\"},"
  printf '[%s]\n' "${MERGED%,}" > "$FAKE_GH/merged.json"
}
sweep() { rc=0; "$SWR" --sweep "$@" > "$W/out" 2> "$W/err" || rc=$?; }
has_branch() { git -C "$M" show-ref --verify --quiet "refs/heads/$1"; }

echo "-- single path mode keeps its behaviour"
fixture
git -C "$M" worktree add -q -b clean "$W/clean"
rc=0; "$SWR" "$W/clean" --branch > "$W/out" 2> "$W/err" || rc=$?
check "clean worktree removed" "[ $rc -eq 0 ] && [ ! -d '$W/clean' ] && grep -q 'removed worktree $W/clean' '$W/out'"
check "--branch deletes the branch" "! has_branch clean"
mkwt dirty
echo x > "$W/dirty/untracked"
rc=0; "$SWR" "$W/dirty" > "$W/out" 2> "$W/err" || rc=$?
check "dirty worktree refused with the old message" "[ $rc -eq 1 ] && grep -q 'safe-worktree-remove: refusing: uncommitted or untracked changes in $W/dirty' '$W/err'"
mkwt local
rc=0; "$SWR" "$W/local" > "$W/out" 2> "$W/err" || rc=$?
check "unpushed local commit refused with the old message" "[ $rc -eq 1 ] && [ -d '$W/local' ] && grep -q 'safe-worktree-remove: refusing: local has commits that are not pushed, not on the default branch, and not in a merged PR' '$W/err'"
echo 1 > "$FAKE_GH/single_merged"
rc=0; "$SWR" "$W/local" > "$W/out" 2> "$W/err" || rc=$?
check "a merged PR for the branch lets single-path mode remove it" "[ $rc -eq 0 ] && [ ! -d '$W/local' ]"
rc=0; "$SWR" "$M" > "$W/out" 2> "$W/err" || rc=$?
check "main checkout refused" "[ $rc -eq 1 ] && grep -q 'is the main checkout' '$W/err'"
rc=0; "$SWR" > "$W/out" 2> "$W/err" || rc=$?
check "no argument exits 1 with usage" "[ $rc -eq 1 ] && grep -q 'usage:' '$W/err'"

echo "-- help"
rc=0; out=$("$SWR" --help 2>&1) || rc=$?
check "--help exits 0 with usage" "[ $rc -eq 0 ] && printf '%s' \"\$out\" | grep -q 'Usage:'"
rc=0; "$SWR" -h > "$W/out" 2>&1 || rc=$?
check "-h exits 0 with usage" "[ $rc -eq 0 ] && grep -q 'Usage:' '$W/out'"

echo "-- merged PR with matching head"
fixture
mkwt shipped
merged shipped
sweep "$M"
check "exit 0" "[ $rc -eq 0 ]"
check "worktree removed" "[ ! -d '$W/shipped' ] && grep -q '^removed $W/shipped\$' '$W/out'"
check "local branch deleted" "! has_branch shipped"
check "summary counts" "grep -q '^sweep: 1 removed, 0 kept, 0 pruned\$' '$W/out'"
check "gh asked once, from the main checkout" "[ \"\$(wc -l < '$FAKE_GH/calls.log' | tr -d ' ')\" = 1 ] && grep -q '^$M ' '$FAKE_GH/calls.log'"
check "gh asked for headRefName and headRefOid of merged PRs" "grep -q 'headRefName,headRefOid' '$FAKE_GH/calls.log'"

echo "-- kept worktrees"
fixture
mkwt moved
merged moved "$(git -C "$M" rev-parse HEAD)"
mkwt nopr
mkwt closed
git -C "$M" worktree add -q -b fresh "$W/fresh"
git -C "$M" worktree add -q --detach "$W/detached"
mkwt dirtymerged
merged dirtymerged
echo x > "$W/dirtymerged/untracked"
mkwt lockedmerged
merged lockedmerged
git -C "$M" worktree lock "$W/lockedmerged"
sweep "$M"
check "exit 0 when some are kept" "[ $rc -eq 0 ]"
check "head differs is kept" "[ -d '$W/moved' ] && grep -q '^kept $W/moved: ' '$W/out' && has_branch moved"
check "no PR is kept" "[ -d '$W/nopr' ] && grep -q '^kept $W/nopr: ' '$W/out'"
check "open or closed PR is kept" "[ -d '$W/closed' ] && grep -q '^kept $W/closed: ' '$W/out'"
check "clean worktree with no commits and no merged PR is kept" "[ -d '$W/fresh' ] && grep -q '^kept $W/fresh: ' '$W/out'"
check "detached HEAD is kept" "[ -d '$W/detached' ] && grep -q '^kept $W/detached: .*detached' '$W/out'"
check "dirty merged worktree is kept with the existing reason" "[ -d '$W/dirtymerged' ] && grep -q '^kept $W/dirtymerged: refusing: uncommitted or untracked changes' '$W/out'"
check "locked merged worktree is kept" "[ -d '$W/lockedmerged' ] && grep -q '^kept $W/lockedmerged: refusing: .*locked' '$W/out'"
check "the main checkout is never listed" "! grep -Fq -e 'kept $M:' -e 'removed $M' -e 'would remove $M' '$W/out'"
check "nothing was removed" "grep -q '^sweep: 0 removed, 7 kept, 0 pruned\$' '$W/out'"
git -C "$M" worktree unlock "$W/lockedmerged"

echo "-- git refuses a removal"
fixture
mkwt withsub
mkwt after
git init -q -b main "$W/sub"
git -C "$W/sub" commit -q --allow-empty -m s
git -C "$W/withsub" -c protocol.file.allow=always submodule add -q "$W/sub" vendor
git -C "$W/withsub" commit -q -m sub
merged withsub
merged after
sweep "$M"
check "a refusal from git keeps that worktree and the sweep goes on" "[ $rc -eq 0 ] && [ -d '$W/withsub' ] && grep -q '^kept $W/withsub: git refused' '$W/out' && [ ! -d '$W/after' ] && grep -q '^sweep: 1 removed, 1 kept, 0 pruned\$' '$W/out'"

echo "-- worktree in use by a process"
fixture
mkwt busy
merged busy
(cd "$W/busy" && exec sleep 60) &
sleeper=$!
sleep 1
sweep "$M"
check "a worktree that is a process's cwd is kept" "[ -d '$W/busy' ] && grep -q '^kept $W/busy: refusing: in use by process' '$W/out'"
kill "$sleeper" 2>/dev/null || true

if [ -d /proc/self ]; then
  echo "-- process cwd forms (Linux /proc)"
  fixture
  git -C "$M" worktree add -q -b inuse "$W/inuse"
  mkdir "$W/inuse/deep"
  (cd "$W/inuse/deep" && exec sleep 60) &
  sleeper=$!
  sleep 1
  rc=0; "$SWR" "$W/inuse" > "$W/out" 2> "$W/err" || rc=$?
  check "a process in a subdirectory counts, reported as pid(comm)" "[ $rc -eq 1 ] && [ -d '$W/inuse' ] && grep -q '^safe-worktree-remove: refusing: in use by process(es): $sleeper(sleep)\$' '$W/err'"
  rm -rf "$W/inuse/deep"
  rc=0; "$SWR" "$W/inuse" > "$W/out" 2> "$W/err" || rc=$?
  check "a process whose cwd was deleted under the worktree still counts" "[ $rc -eq 1 ] && [ -d '$W/inuse' ] && grep -q 'in use by process(es): $sleeper(sleep)' '$W/err'"
  kill "$sleeper" 2>/dev/null || true
  wait "$sleeper" 2>/dev/null || true
  fixture
  git -C "$M" worktree add -q -b pre "$W/pre"
  mkdir "$W/pre-other"
  (cd "$W/pre-other" && exec sleep 60) &
  sleeper=$!
  sleep 1
  rc=0; "$SWR" "$W/pre" > "$W/out" 2> "$W/err" || rc=$?
  check "a process in a directory that only shares the prefix does not count" "[ $rc -eq 0 ] && [ ! -d '$W/pre' ]"
  kill "$sleeper" 2>/dev/null || true
  wait "$sleeper" 2>/dev/null || true
  fixture
  NLWT="$W/nl"$'\n'"wt"
  git -C "$M" worktree add -q -b nl "$NLWT"
  (cd "$NLWT" && exec sleep 60) &
  sleeper=$!
  sleep 1
  rc=0; "$SWR" "$NLWT" > "$W/out" 2> "$W/err" || rc=$?
  check "a worktree path with a newline is still seen as in use" "[ $rc -eq 1 ] && [ -d \"\$NLWT\" ] && grep -q 'in use by process' '$W/err'"
  kill "$sleeper" 2>/dev/null || true
  wait "$sleeper" 2>/dev/null || true
  fixture
  git -C "$M" worktree add -q -b scanfail "$W/scanfail"
  mkdir "$W/fakefind"
  printf '#!/bin/bash\nexit 1\n' > "$W/fakefind/find"
  chmod +x "$W/fakefind/find"
  rc=0; PATH="$W/fakefind:$PATH" "$SWR" "$W/scanfail" > "$W/out" 2> "$W/err" || rc=$?
  check "a find without -printf refuses and removes nothing" "[ $rc -eq 1 ] && [ -d '$W/scanfail' ] && grep -q 'find has no -printf' '$W/err'"
  printf '#!/bin/bash\nexit 0\n' > "$W/fakefind/find"
  rc=0; PATH="$W/fakefind:$PATH" "$SWR" "$W/scanfail" > "$W/out" 2> "$W/err" || rc=$?
  check "a scan that finds no process at all refuses and removes nothing" "[ $rc -eq 1 ] && [ -d '$W/scanfail' ] && grep -q 'scan found no process' '$W/err'"
fi

echo "-- directory already deleted"
fixture
mkwt gone
mkwt shipped
merged shipped
rm -rf "$W/gone"
sweep "$M"
check "stale entry pruned and counted" "[ $rc -eq 0 ] && grep -q '^sweep: 1 removed, 0 kept, 1 pruned\$' '$W/out'"
check "pruned entry is no longer registered" "! git -C '$M' worktree list --porcelain | grep -q '$W/gone'"
fixture
mkwt gone
rm -rf "$W/gone"
sweep --dry-run "$M"
check "dry run reports the prune and leaves it registered" "grep -q '^sweep: 0 would remove, 0 kept, 1 pruned\$' '$W/out' && git -C '$M' worktree list --porcelain | grep -q '$W/gone'"

echo "-- dry run"
fixture
mkwt shipped
merged shipped
sweep --dry-run "$M"
check "prints would remove" "[ $rc -eq 0 ] && grep -q '^would remove $W/shipped\$' '$W/out'"
check "removes nothing" "[ -d '$W/shipped' ] && has_branch shipped"
check "summary uses would remove" "grep -q '^sweep: 1 would remove, 0 kept, 0 pruned\$' '$W/out'"

echo "-- gh failing"
fixture
mkwt shipped
merged shipped
echo 1 > "$FAKE_GH/fail"
sweep "$M"
check "exit 1 with a reason" "[ $rc -eq 1 ] && grep -q '^safe-worktree-remove: ' '$W/err'"
check "nothing removed" "[ -d '$W/shipped' ] && has_branch shipped"
rm "$FAKE_GH/fail"
mkdir "$TMP/nogh"
for t in git dirname readlink awk sed tr cat bash env uname sort; do ln -sf "$(command -v $t)" "$TMP/nogh/$t"; done
rc=0; PATH="$TMP/nogh" "$SWR" --sweep "$M" > "$W/out" 2> "$W/err" || rc=$?
check "gh missing exits 1 and removes nothing" "[ $rc -eq 1 ] && grep -q '^safe-worktree-remove: .*gh' '$W/err' && [ -d '$W/shipped' ]"

echo "-- run from inside a linked worktree"
fixture
mkwt here
mkwt other
merged here
merged other
rc=0; (cd "$W/here" && "$SWR" --sweep > "$W/out" 2> "$W/err") || rc=$?
check "sweeps the same repo" "[ $rc -eq 0 ] && [ ! -d '$W/other' ] && grep -q '^removed $W/other\$' '$W/out'"
check "the worktree it stands in is kept as in use" "[ -d '$W/here' ] && grep -q '^kept $W/here: refusing: in use by process' '$W/out'"
check "summary counts" "grep -q '^sweep: 1 removed, 1 kept, 0 pruned\$' '$W/out'"
rc=0; "$SWR" --sweep "$W/here" > "$W/out" 2> "$W/err" || rc=$?
check "a linked worktree path as the argument sweeps the repo" "[ $rc -eq 0 ] && [ ! -d '$W/here' ] && grep -q '^removed $W/here\$' '$W/out'"

echo "-- main checkout is not the parent of the git common dir"
fixture
P="$W/parent"
git init -q -b main "$P"
git -C "$P" -c protocol.file.allow=always submodule add -q "$M" sub
git -C "$P" commit -q -m sub
M="$P/sub"
mkwt shipped
merged shipped
sweep "$M"
check "submodule: sweeps the submodule's worktrees" "[ $rc -eq 0 ] && [ ! -d '$W/shipped' ] && grep -q '^removed $W/shipped\$' '$W/out' && grep -q '^sweep: 1 removed, 0 kept, 0 pruned\$' '$W/out'"
check "submodule: gh asked from the first worktree git lists" "grep -q '^$P/.git/modules/sub ' '$FAKE_GH/calls.log'"
fixture
SM="$W/sepmain"
git init -q -b main --separate-git-dir "$W/sepgit" "$SM"
echo base > "$SM/f"
git -C "$SM" add f
git -C "$SM" commit -q -m base
M="$SM"
mkwt shipped
merged shipped
sweep "$M"
check "separate-git-dir: sweeps the work tree's repo" "[ $rc -eq 0 ] && [ ! -d '$W/shipped' ] && grep -q '^removed $W/shipped\$' '$W/out' && grep -q '^sweep: 1 removed, 0 kept, 0 pruned\$' '$W/out'"
check "separate-git-dir: gh asked from the first worktree git lists" "grep -q '^$W/sepgit ' '$FAKE_GH/calls.log'"
mkwt single
rc=0; "$SWR" "$W/single" > "$W/out" 2> "$W/err" || rc=$?
check "separate-git-dir: single path mode finds the work tree" "[ $rc -eq 1 ] && grep -q 'not pushed' '$W/err'"
git -C "$M" worktree add -q -b clean "$W/clean"
rc=0; "$SWR" "$W/clean" > "$W/out" 2> "$W/err" || rc=$?
check "separate-git-dir: clean worktree removed in single path mode" "[ $rc -eq 0 ] && [ ! -d '$W/clean' ]"

echo "-- usage and not a repo"
mkdir "$TMP/plain"
rc=0; "$SWR" --sweep "$TMP/plain" > "$W/out" 2> "$W/err" || rc=$?
check "not a git repo exits 1" "[ $rc -eq 1 ] && grep -q '^safe-worktree-remove: ' '$W/err'"
rc=0; "$SWR" --sweep --bogus > "$W/out" 2> "$W/err" || rc=$?
check "unknown option exits 1" "[ $rc -eq 1 ] && grep -q '^safe-worktree-remove: ' '$W/err'"
rc=0; "$SWR" --dry-run "$M" > "$W/out" 2> "$W/err" || rc=$?
check "--dry-run without --sweep exits 1" "[ $rc -eq 1 ] && grep -q '^safe-worktree-remove: ' '$W/err'"

exit "$fail"

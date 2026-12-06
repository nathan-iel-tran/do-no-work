#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
ROOT="$PWD"
SHOW="$ROOT/scripts/claude-review-show.sh"
fail=0
TMP=$(mktemp -d)
trap 'rm -rf "$TMP"' EXIT
# shellcheck source=/dev/null
. "$ROOT/tests/claude_review_fixture.sh"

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
cr_repo "$repo"
cr_branch "$repo" two src/app.ts src/util.ts
cr_branch "$repo" odd "src/a b.ts" ":(top)x.ts"
HEAD_SHA=$(cd "$repo" && git rev-parse two)
ODD_SHA=$(cd "$repo" && git rev-parse odd)

show() { (cd "$repo" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$HEAD_SHA" bash "$SHOW" "$@"); }
refuses() {
  local out
  out=$(show "$@" 2>&1 > /dev/null)
  [ $? -ne 0 ] || return 1
  [ -n "$out" ]
}

REAL=$(cd "$repo" && git diff --text --no-renames main...two)
ok "diff prints the whole pull request diff" test "$(show diff)" = "$REAL"
ok "diff of one changed path prints only that file" bash -c '[ "$(grep -c "^diff --git" <<< "$1")" = 1 ] && grep -q "^diff --git a/src/app.ts" <<< "$1"' _ "$(show diff src/app.ts)"
ok "stat prints a diffstat" bash -c 'grep -q "2 files changed" <<< "$1"' _ "$(show stat)"
ok "log prints the commits with their patches" bash -c 'grep -q "^commit " <<< "$1" && grep -q "^diff --git a/src/app.ts" <<< "$1"' _ "$(show log)"
ok "log indents the commit message, so it cannot start a diff header" bash -c '! grep -q "^diff --git" <<< "$(cd "$2" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$3" bash "$4" log | grep -v "^diff --git a/src/")"' _ "" "$repo" "$HEAD_SHA" "$SHOW"
ok "a path with a space is accepted when it is a changed file" bash -c 'cd "$1" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" bash "$3" diff "src/a b.ts" | grep -q "^diff --git"' _ "$repo" "$ODD_SHA" "$SHOW"
ok "a path that looks like pathspec magic is taken literally" bash -c 'cd "$1" && REVIEW_BASE_REV=main REVIEW_HEAD_SHA="$2" bash "$3" diff ":(top)x.ts" | grep -q "^diff --git"' _ "$repo" "$ODD_SHA" "$SHOW"
ok "--help exits 0" bash "$SHOW" --help

planted="$TMP/planted.txt"
ok "replay: git log --output would write author-controlled text to any file" bash -c 'cd "$1" && git log -1 --format=%B --output="$2" two && [ -s "$2" ]' _ "$repo" "$planted"
rm -f "$planted"
ok "--output on diff is refused" refuses diff "--output=$planted"
ok "--output on log is refused" refuses log -1 --format=%B "--output=$planted"
ok "--output on stat is refused" refuses stat "--output=$planted"
ok "nothing was written by any of them" test ! -e "$planted"
ok "--no-index is refused" refuses diff --no-index /dev/null /proc/self/environ
ok "--no-index through log is refused" refuses log --no-index /dev/null /proc/self/environ
ok "an absolute path outside the pull request is refused" refuses diff /proc/self/environ
ok "a path under /proc is refused" refuses diff /proc/1/environ
ok "a home file is refused" refuses diff "$HOME/.gitconfig"
ok "a parent traversal is refused" refuses diff ../../etc/passwd
ok "a file the pull request does not change is refused" refuses diff src/auth/login.ts
ok "a revision argument is refused" refuses diff HEAD~1
ok "a range argument is refused" refuses diff main..two
ok "a short option is refused" refuses diff -p
ok "a long option is refused" refuses diff --text
ok "-- is refused" refuses diff -- src/app.ts
ok "an unknown mode is refused" refuses show HEAD
ok "no mode is refused" refuses
ok "one bad path among good ones refuses the whole call" refuses diff src/app.ts /etc/passwd

bad() { (cd "$repo" && env "$@" bash "$SHOW" diff > /dev/null 2>&1); [ $? -ne 0 ]; }
ok "a base that is an option is refused" bad REVIEW_BASE_REV=--output=/tmp/x REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a base with a space is refused" bad "REVIEW_BASE_REV=main two" REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a head that is not a full commit id is refused" bad REVIEW_BASE_REV=main REVIEW_HEAD_SHA=two
ok "a missing base is refused" bad -u REVIEW_BASE_REV REVIEW_HEAD_SHA="$HEAD_SHA"
ok "a missing head is refused" bad REVIEW_BASE_REV=main -u REVIEW_HEAD_SHA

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
ok "git is run, but without a token or a GIT_DIR in its environment" bash -c '[ -s "$1" ] && [ -z "$(grep -v "^unset:unset:unset$" "$1")" ]' _ "$TMP/gitlog"

marker="$TMP/fsmonitor-ran"
printf '#!/bin/bash\ntouch "%s"\nexit 0\n' "$marker" > "$TMP/fsmon.sh"
chmod +x "$TMP/fsmon.sh"
(cd "$repo" && git config core.fsmonitor "$TMP/fsmon.sh" && git config core.hooksPath "$TMP/nohooks" && git config diff.external "$TMP/fsmon.sh")
show diff > /dev/null 2>&1
show log > /dev/null 2>&1
ok "a planted fsmonitor, hooks path or external diff does not run" test ! -e "$marker"

[ "$fail" -eq 0 ] && echo "all passed" || { echo "failed"; exit 1; }

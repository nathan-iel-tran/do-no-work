#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $err
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/guard/pre-push"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home" GIT_CONFIG_NOSYSTEM=1
unset XDG_CONFIG_HOME GIT_DIR GIT_WORK_TREE
mkdir -p "$HOME/.claude/hooks" "$HOME/.local/share/do-no-work/guard"
ln -s "$HOOK" "$HOME/.local/share/do-no-work/guard/pre-push"
mkdir "$TMP/no"
for tool in npm npx brew uv curl; do
  printf '#!/bin/bash\necho "%s $*" >>"%s"\necho "test bug: the real %s would have run" >&2\nexit 97\n' "$tool" "$TMP/reached" "$tool" >"$TMP/no/$tool"
  chmod +x "$TMP/no/$tool"
done
export PATH="$TMP/no:$PATH" npm_config_prefix="$TMP/npm"
W="$TMP/work"
ZERO=0000000000000000000000000000000000000000

git init -q --bare "$TMP/origin.git"
git init -q --bare "$TMP/kb.git"
git init -q -b feature "$W"
git -C "$W" config user.email t@example.com
git -C "$W" config user.name t
git -C "$W" remote add origin "$TMP/origin.git"
git -C "$W" remote add kb "$TMP/kb.git/"
commit() { git -C "$W" commit -q --allow-empty -m "$1"; }
head_sha() { git -C "$W" rev-parse HEAD; }
remote_sha() { git -C "$TMP/$1.git" rev-parse -q --verify "refs/heads/$2" 2>/dev/null || echo none; }
push() {
  rc=0
  err=$(CLAUDECODE=1 git -C "$W" push -q "$@" 2>&1) || rc=$?
}
refused() {
  local name=$1 why=$2 remote=$3 branch=$4 before
  shift 4
  before=$(remote_sha "$remote" "$branch")
  push "$@"
  check "refused: $name" '[ "$rc" != 0 ] && [[ "$err" == *"pre-push guard: refused:"*"$why"* ]] && [ "$(remote_sha "$remote" "$branch")" = "$before" ]'
}

commit one
"$REPO/install.sh" --no-deps --guard-repos "$W" >/dev/null
env -u CLAUDECODE git -C "$W" push -q origin feature:main
check "outside a session a push to main goes through" '[ "$(remote_sha origin main)" = "$(head_sha)" ]'
CLAUDECODE="" git -C "$W" push -q origin feature:master
check "an empty CLAUDECODE is outside a session" '[ "$(remote_sha origin master)" = "$(head_sha)" ]'

commit two
refused "update of main" "refs/heads/main" origin main origin feature:main
check "a missing direct-main list makes no noise" '[[ "$err" != *direct-main-repos* ]]'
refused "update of master by full ref" "refs/heads/master" origin master origin HEAD:refs/heads/master
refused "delete of main" "refs/heads/main" origin main origin :main
refused "delete of master with --delete" "refs/heads/master" origin master origin --delete master
refused "forced update of main" "refs/heads/main" origin main --force origin feature:main
refused "main beside another branch" "refs/heads/main" origin other origin feature:other feature:main
git -C "$W" config push.default upstream
git -C "$W" config branch.feature.remote origin
git -C "$W" config branch.feature.merge refs/heads/main
refused "main through the branch's upstream" "refs/heads/main" origin main
git -C "$W" config remote.origin.push HEAD:refs/heads/main
refused "main through a configured refspec" "refs/heads/main" origin main origin
git -C "$W" config --unset remote.origin.push
git -C "$W" config --unset branch.feature.merge
git -C "$W" config push.default simple

push origin feature
check "a feature branch is pushed" '[ "$rc" = 0 ] && [ "$(remote_sha origin feature)" = "$(head_sha)" ]'
git -C "$W" commit -q --amend --allow-empty -m rewritten
push --force origin feature
check "a force push of a feature branch is allowed" '[ "$rc" = 0 ] && [ "$(remote_sha origin feature)" = "$(head_sha)" ]'
git -C "$W" tag main
push origin refs/tags/main
check "a tag named main is not the branch" '[ "$rc" = 0 ]'
push origin feature:refs/heads/main-2
check "a branch whose name starts with main is allowed" '[ "$rc" = 0 ] && [ "$(remote_sha origin main-2)" = "$(head_sha)" ]'

printf '# direct pushes\n\n%s\n' "$TMP/kb.git" >"$HOME/.claude/hooks/direct-main-repos"
push kb feature:main
check "a listed repo: main is created" '[ "$rc" = 0 ] && [ "$(remote_sha kb main)" = "$(head_sha)" ]'
commit three
push kb feature:main
check "a listed repo: main is fast-forwarded" '[ "$rc" = 0 ] && [ "$(remote_sha kb main)" = "$(head_sha)" ]'
commit "two words"
refused "main from a source written with spaces" "refs/heads/main" origin main origin 'HEAD^{/two words}:refs/heads/main'
refused "master from such a source" "refs/heads/master" origin master origin 'HEAD^{/two words}:master'
refused "main from such a source, forced" "refs/heads/main" origin main --force origin 'HEAD^{/two words}:refs/heads/main'
push kb 'HEAD^{/two words}:main'
check "a listed repo: main is fast-forwarded from a source written with spaces" '[ "$rc" = 0 ] && [ "$(remote_sha kb main)" = "$(head_sha)" ]'
git -C "$W" commit -q --amend --allow-empty -m "rewritten again"
refused "a listed repo: main rewritten from a source written with spaces" "only be fast-forwarded" kb main --force kb 'HEAD^{/rewritten again}:main'
refused "a listed repo: main rewritten" "only be fast-forwarded" kb main --force kb feature:main
refused "a listed repo: main deleted" "only be fast-forwarded" kb main kb :main
refused "an unlisted repo stays refused" "default branch" origin main origin feature:refs/heads/main

direct() {
  rc=0
  err=$(cd "$W" && printf 'refs/heads/feature %s refs/heads/main %s\n' "$(head_sha)" "${3:-$ZERO}" | CLAUDECODE=1 "$HOOK" "$1" "$2" 2>&1) || rc=$?
}
printf 'https://example.com/o/other\nhttps://github.com/o/kb.git' >"$HOME/.claude/hooks/direct-main-repos"
for url in git@github.com:o/kb.git ssh://git@github.com/o/kb https://github.com/o/kb/ https://user@github.com/o/kb.git github.com:o/kb; do
  direct kb "$url"
  check "listed URL form $url" '[ "$rc" = 0 ]'
done
for url in https://github.com/o/kb2 https://github.com/x/kb https://example.com/github.com/o/kb https://example.com/a@github.com/o/kb /srv/o/kb; do
  direct kb "$url"
  check "unlisted URL $url" '[ "$rc" = 1 ]'
done
direct kb https://user:tok@example.com/o/x
check "a refusal names the remote without the user part of its URL" '[ "$rc" = 1 ] && [[ "$err" == *" example.com/o/x is a default branch"* ]] && [[ "$err" != *tok* ]]'
direct kb https://github.com/o/kb 1111111111111111111111111111111111111111
check "a remote commit this repo does not have cannot be a fast-forward" '[ "$rc" = 1 ] && [[ "$err" == *"only be fast-forwarded"* ]]'
rm -f "$HOME/.claude/hooks/direct-main-repos"
raw() {
  rc=0
  err=$(cd "$W" && printf '%s\n' "$1" | CLAUDECODE=1 "$HOOK" origin "$TMP/origin.git" 2>&1) || rc=$?
}
S=$(head_sha)
raw "refs/heads/feature $S refs/heads/x $ZERO"
check "a well-formed line for another branch passes" '[ "$rc" = 0 ]'
raw "refs/heads/feature $S${S:0:24} refs/heads/x $ZERO${ZERO:0:24}"
check "a well-formed line with longer object names passes" '[ "$rc" = 0 ]'
for line in "refs/heads/main" "$S refs/heads/main $ZERO" "refs/heads/feature nothex refs/heads/x $ZERO" "refs/heads/feature $S refs/heads/x short" "refs/heads/feature ${S}a refs/heads/x $ZERO" \
  "refs/heads/feature $S x $ZERO" "refs/heads/feature $S  $ZERO" "refs/heads/feature	$S	refs/heads/main	$ZERO"; do
  raw "$line"
  check "refused: a ref line the hook cannot read: '$line'" '[ "$rc" = 1 ] && [[ "$err" == *"pre-push guard: refused:"*"cannot read"* ]]'
done
rc=0
(cd "$W" && CLAUDECODE=1 "$HOOK" origin "$TMP/origin.git" </dev/null) || rc=$?
check "no refs and no chained hook: exit 0" '[ "$rc" = 0 ]'

echo less >"$HOME/.claude/autonomy-level"
commit four
refused "dial less: any push" "autonomy level is less" origin feature origin feature
env -u CLAUDECODE git -C "$W" push -q origin feature
check "dial less outside a session is left to the owner" '[ "$(remote_sha origin feature)" = "$(head_sha)" ]'
if [ "$(id -u)" != 0 ]; then
  chmod 000 "$HOME/.claude/autonomy-level"
  commit five
  refused "dial unreadable" "cannot read" origin feature origin feature
  chmod 600 "$HOME/.claude/autonomy-level"
fi
echo full >"$HOME/.claude/autonomy-level"

W="$TMP/chained"
git init -q -b feature "$W"
git -C "$W" config user.email t@example.com
git -C "$W" config user.name t
git -C "$W" remote add origin "$TMP/origin.git"
printf '#!/bin/bash\n{ echo "args=$*"; cat; } >>"%s"\nexit "$(cat "%s")"\n' "$TMP/chained.log" "$TMP/chained.rc" >"$W/.git/hooks/pre-push"
chmod +x "$W/.git/hooks/pre-push"
echo 0 >"$TMP/chained.rc"
"$REPO/install.sh" --no-deps --guard-repos "$W" >/dev/null
commit c1
push origin feature:c1
check "the chained hook gets git's arguments and ref lines" '[ "$rc" = 0 ] && grep -qxF "args=origin $TMP/origin.git" "$TMP/chained.log" && grep -qxF "refs/heads/feature $(head_sha) refs/heads/c1 $ZERO" "$TMP/chained.log"'
commit "c one more"
: >"$TMP/chained.log"
push origin 'HEAD^{/c one more}:refs/heads/c4'
check "the chained hook gets a line whose source has spaces unchanged" '[ "$rc" = 0 ] && grep -qxF "HEAD^{/c one more} $(head_sha) refs/heads/c4 $ZERO" "$TMP/chained.log"'
: >"$TMP/chained.log"
refused "main in a repo with a chained hook" "refs/heads/main" origin main --force origin feature:refs/heads/main
check "a refused push never reaches the chained hook" '[ ! -s "$TMP/chained.log" ]'
echo 1 >"$TMP/chained.rc"
push origin feature:c2
check "the chained hook's failure fails the push" '[ "$rc" != 0 ] && [ "$(remote_sha origin c2)" = none ]'
echo 0 >"$TMP/chained.rc"
: >"$TMP/chained.log"
env -u CLAUDECODE git -C "$W" push -q origin feature:c3
check "the chained hook runs outside a session too" 'grep -q "refs/heads/c3" "$TMP/chained.log"'
: >"$TMP/chained.log"
(cd "$W" && CLAUDECODE=1 "$HOOK" --chained "$W/.git/hooks/pre-push.dnw-chained" origin url </dev/null)
check "with no ref lines the chained hook gets an empty stdin" '[ "$(cat "$TMP/chained.log")" = "args=origin url" ] && [ "$(grep -c "" "$TMP/chained.log")" = 1 ]'
check "no package manager was reached" '[ ! -e "$TMP/reached" ]'

[ "$fail" = 0 ] && echo "all action_guard_push tests passed"
exit "$fail"

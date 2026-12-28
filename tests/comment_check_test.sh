#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
HOOK="$REPO/scripts/comment-check.sh"
fail=0
out="" rc=0

pass() { echo "ok   $1"; }
bad() { echo "FAIL $1"; fail=1; }
is() { if [ "$2" = "$3" ]; then pass "$1"; else bad "$1: want '$3', got '$2'"; fi; }
has() { case "$2" in *"$3"*) pass "$1" ;; *) bad "$1: no '$3' in: $2" ;; esac; }
lacks() { case "$2" in *"$3"*) bad "$1: found '$3' in: $2" ;; *) pass "$1" ;; esac; }
count() { if [ -s "$1" ]; then wc -l <"$1" | tr -d ' '; else echo 0; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
unset PRE_COMMIT_TO_REF PRE_COMMIT_REMOTE_BRANCH PRE_COMMIT_REMOTE_NAME
export HOME="$TMP/home"
export XDG_CACHE_HOME="$TMP/cache"
mkdir -p "$HOME" "$TMP/bin" "$TMP/served"
export FAKE_CURL_LOG="$TMP/curl.log" FAKE_GH_LOG="$TMP/gh.log" SERVED="$TMP/served"
PIN=0123456789abcdef0123456789abcdef01234567
OTHER_PIN=fedcba9876543210fedcba9876543210fedcba98
FETCH_URL="https://raw.githubusercontent.com/acme/.github/$PIN/scripts"

stub_install "$TMP/bin" curl <<'FAKE'
#!/bin/bash
echo "$*" >>"$FAKE_CURL_LOG"
dest="" url=""
while [ $# -gt 0 ]; do
  case "$1" in
    -o) dest="$2"; shift ;;
    --max-time) shift ;;
    -*) ;;
    *) url="$1" ;;
  esac
  shift
done
name="${url##*/}"
if [ "${FAKE_CURL_FAIL:-}" = all ] || [ "${FAKE_CURL_FAIL:-}" = "$name" ]; then
  echo "curl: (22) The requested URL returned error: 404" >&2
  exit 22
fi
if [ "${FAKE_CURL_EMPTY:-}" = "$name" ]; then
  : >"$dest"
  exit 0
fi
cat "$SERVED/$name" >"$dest"
FAKE

stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
echo "$*" >>"$FAKE_GH_LOG"
[ -z "${FAKE_GH_FAIL:-}" ] || { echo "gh: HTTP 502" >&2; exit 1; }
printf '%s\n' "${FAKE_PRS:-[]}"
FAKE
export PATH="$TMP/bin:$PATH"

cp "$REPO/tests/fixtures/fleet-comment-check/check-comments.sh" "$REPO/tests/fixtures/fleet-comment-check/comment-scan.awk" "$TMP/served/"

R="$TMP/repo"
git init -q "$R"
git -C "$R" symbolic-ref HEAD refs/heads/main
G() { git -C "$R" -c user.name=t -c user.email=t@t "$@"; }
mkdir -p "$R/.github/workflows"
printf '%s\n' 'name: Comment check' 'jobs:' '  comment-check:' "    uses: acme/.github/.github/workflows/comment-check.yml@$PIN" '    with:' "      ref: $PIN" >"$R/.github/workflows/comment-check.yml"
printf '%s\n' '#!/bin/bash' 'echo base' >"$R/base.sh"
G add -A
G commit -q -m base
G update-ref refs/remotes/origin/main HEAD
G symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

G checkout -q -b bad
printf '%s\n' '#!/bin/bash' '# print a greeting' 'echo hello' >"$R/bad.sh"
G add -A
G commit -q -m bad
BAD="$(G rev-parse HEAD)"

G checkout -q -b clean main
printf '%s\n' '#!/bin/bash' 'echo hello' >"$R/clean.sh"
G add -A
G commit -q -m clean
CLEAN="$(G rev-parse HEAD)"

G checkout -q -b unpinned main
sed "s#@$PIN#@main#" "$R/.github/workflows/comment-check.yml" >"$R/wf.tmp"
mv "$R/wf.tmp" "$R/.github/workflows/comment-check.yml"
G add -A
G commit -q -m unpinned
UNPINNED="$(G rev-parse HEAD)"

G checkout -q -b noflow main
G rm -q .github/workflows/comment-check.yml
G commit -q -m noflow
NOFLOW="$(G rev-parse HEAD)"

variant() {
  G checkout -q -b "$1" main
  sed "$2" "$R/.github/workflows/comment-check.yml" >"$R/wf.tmp"
  mv "$R/wf.tmp" "$R/.github/workflows/comment-check.yml"
  G add -A
  G commit -q -m "$1"
  G rev-parse HEAD
}
REFDIFF="$(variant refdiff "s#ref: $PIN#ref: $OTHER_PIN#")"
REFMOVING="$(variant refmoving "s#ref: $PIN#ref: main#")"
TRAVERSAL="$(variant traversal "s#uses: acme/.github/#uses: acme/../#")"
NOREF="$(variant noref '/ref: /d')"
QUOTEDREF="$(variant quotedref "s#ref: $PIN#ref: \"$OTHER_PIN\"#")"

G checkout -q main

reset() { rm -rf "$XDG_CACHE_HOME"; : >"$FAKE_CURL_LOG"; : >"$FAKE_GH_LOG"; }
run() {
  rc=0
  out="$(cd "$R" && env "$@" 2>&1)" || rc=$?
}
push() {
  local sha="$1"
  shift
  run PRE_COMMIT_TO_REF="$sha" "$@" bash "$HOOK"
}
PR_LABELLED='[{"labels":[{"name":"comments-ok"}]}]'
PR_PLAIN='[{"labels":[{"name":"other"}]}]'
PR_TWO='[{"labels":[{"name":"comments-ok"}]},{"labels":[{"name":"comments-ok"}]}]'

reset
push "$BAD" PRE_COMMIT_REMOTE_BRANCH=refs/heads/bad
is "narration comment: the push is blocked" "$rc" 1
has "the finding is printed as file:line: message" "$out" "bad.sh:2: comment not allowed"
lacks "the GitHub annotation syntax is not shown" "$out" "::error"
has "no open PR is said, so the finding stands" "$out" "no open PR"
is "the PR is looked up by the remote branch name" "$(cat "$FAKE_GH_LOG")" "pr list --head bad --state open --json labels"
is "the checker was fetched for the workflow's pin from its own repository" "$(awk '{ print $NF }' "$FAKE_CURL_LOG" | sort | tr '\n' ' ')" "$FETCH_URL/check-comments.sh $FETCH_URL/comment-scan.awk "
has "the fetch is time-bounded" "$(head -1 "$FAKE_CURL_LOG")" "--max-time"

reset
push "$CLEAN" FAKE_GH_FAIL=1
is "clean push: passes" "$rc" 0
has "clean push: the checker's verdict is shown" "$out" "No disallowed comments"
is "clean push: gh is never called" "$(count "$FAKE_GH_LOG")" 0
is "the first run fetches both checker files" "$(count "$FAKE_CURL_LOG")" 2
push "$CLEAN" FAKE_GH_FAIL=1
is "second run with the same pin passes" "$rc" 0
is "second run reads the cache, no fetch" "$(count "$FAKE_CURL_LOG")" 2

printf '%s\n' '# a comment in an untracked file' >"$R/dirty.sh"
push "$CLEAN"
is "a dirty working tree does not change the pushed sha's result" "$rc" 0
rm -f "$R/dirty.sh"

reset
push "$BAD" PRE_COMMIT_REMOTE_BRANCH=refs/heads/bad FAKE_PRS="$PR_LABELLED"
is "comments-ok on the one open PR overrides" "$rc" 0
has "the override is named" "$out" "'comments-ok' label on the PR for bad overrides the findings"
has "the findings are still shown" "$out" "bad.sh:2:"

push "$BAD" PRE_COMMIT_REMOTE_BRANCH=refs/heads/bad FAKE_PRS="$PR_PLAIN"
is "an open PR without the label blocks" "$rc" 1
has "the missing label is named" "$out" "has no 'comments-ok' label"
lacks "no override is claimed" "$out" "overrides"
push "$BAD" PRE_COMMIT_REMOTE_BRANCH=refs/heads/bad FAKE_PRS="$PR_TWO"
is "two open PRs for the branch block" "$rc" 1
has "two PRs are named" "$out" "more than one"
lacks "two labelled PRs claim no override" "$out" "overrides"
push "$BAD" PRE_COMMIT_REMOTE_BRANCH=refs/heads/bad FAKE_GH_FAIL=1
is "a gh failure blocks" "$rc" 1
has "the lookup failure is named after the findings" "$out" "cannot read the open PR for bad"
has "the gh error is shown" "$out" "HTTP 502"

mkdir -p "$TMP/nogh" "$TMP/nocurl"
for t in bash git jq sed awk grep cat tr mktemp mv rm mkdir dirname head tail sort uniq wc cut env; do
  ln -sf "$(type -P "$t")" "$TMP/nogh/$t"
  ln -sf "$(type -P "$t")" "$TMP/nocurl/$t"
done
ln -sf "$TMP/bin/curl" "$TMP/nogh/curl"
ln -sf "$TMP/bin/gh" "$TMP/nocurl/gh"
push "$BAD" PRE_COMMIT_REMOTE_BRANCH=refs/heads/bad PATH="$TMP/nogh"
is "no gh installed: a finding still blocks" "$rc" 1
has "no gh is named" "$out" "gh is not installed"
push "$CLEAN" PATH="$TMP/nogh"
is "no gh installed: a clean push passes" "$rc" 0

G checkout -q --detach main
push "$BAD"
is "no branch name (detached): a finding blocks" "$rc" 1
has "no branch is named" "$out" "no branch name"
G checkout -q main

leftovers() { find "$XDG_CACHE_HOME" \( -type f -o -name '.fetch.*' -o -name "$PIN" \) 2>/dev/null | wc -l | tr -d ' '; }

reset
push "$CLEAN" FAKE_CURL_FAIL=all
is "checker cannot be fetched: exit 2, never a pass" "$rc" 2
has "the failing URL is named" "$out" "$FETCH_URL/check-comments.sh"
has "curl's cause is shown" "$out" "returned error: 404"
is "no partial cache is left" "$(leftovers)" 0
push "$CLEAN"
is "the next run fetches again and passes" "$rc" 0

reset
push "$CLEAN" FAKE_CURL_FAIL=comment-scan.awk
is "the second file failing after the first arrived: exit 2" "$rc" 2
has "the failing URL is named" "$out" "$FETCH_URL/comment-scan.awk"
is "the half fetch leaves no cache, no pin directory and no temp directory" "$(leftovers)" 0
push "$CLEAN"
is "the next run completes the fetch and passes" "$rc" 0

reset
push "$CLEAN" FAKE_CURL_EMPTY=check-comments.sh
is "an empty download is an error" "$rc" 2
has "the empty file is named" "$out" "returned an empty file"
is "an empty download leaves no cache" "$(leftovers)" 0

reset
push "$CLEAN" PATH="$TMP/nocurl"
is "no curl installed: exit 2" "$rc" 2
has "no curl is named" "$out" "curl is not installed"

reset
run -u HOME -u XDG_CACHE_HOME PRE_COMMIT_TO_REF="$CLEAN" bash "$HOOK"
is "no HOME and no XDG_CACHE_HOME: exit 2" "$rc" 2
has "the missing cache location is named" "$out" "nowhere to be cached"
lacks "it stops there, with no second error from a made-up path" "$out" "cannot create"
is "nothing is fetched without a cache location" "$(count "$FAKE_CURL_LOG")" 0

reset
push "$UNPINNED"
is "a uses: pin that is not a 40-hex SHA is an error" "$rc" 2
has "the pin problem is named" "$out" "40-hex"
is "nothing is fetched for a moving ref" "$(count "$FAKE_CURL_LOG")" 0

reset
push "$REFMOVING"
is "a with: ref that is not a 40-hex SHA is an error" "$rc" 2
has "the ref problem is named" "$out" "40-hex"
is "nothing is fetched for a moving with: ref" "$(count "$FAKE_CURL_LOG")" 0

reset
push "$REFDIFF"
is "a with: ref that differs from the uses: pin passes" "$rc" 0
has "the checker is fetched at the with: ref, the commit CI loads the scripts from" "$(awk '{ print $NF }' "$FAKE_CURL_LOG")" "/acme/.github/$OTHER_PIN/scripts/check-comments.sh"
lacks "not at the uses: pin" "$(awk '{ print $NF }' "$FAKE_CURL_LOG")" "$PIN"

reset
push "$NOREF"
is "a workflow with no ref: input passes" "$rc" 0
has "the checker is fetched at the uses: SHA" "$(awk '{ print $NF }' "$FAKE_CURL_LOG")" "/acme/.github/$PIN/scripts/check-comments.sh"

reset
push "$QUOTEDREF"
is "a quoted ref: input passes" "$rc" 0
has "the quoted ref: is read without its quotes" "$(awk '{ print $NF }' "$FAKE_CURL_LOG")" "/acme/.github/$OTHER_PIN/scripts/check-comments.sh"

reset
push "$TRAVERSAL"
is "a checker repository of .. is an error" "$rc" 2
has "the repository is refused by name" "$out" "not a repository name"
is "nothing is fetched for it" "$(count "$FAKE_CURL_LOG")" 0
if [ -e "$XDG_CACHE_HOME/do-no-work/comment-check/$PIN" ]; then bad "a .. repository made a directory outside the repository's cache"; else pass "a .. repository made no directory outside the cache"; fi

reset
push "$NOFLOW"
is "no comment-check workflow: nothing to run" "$rc" 0
has "it says so" "$out" "nothing to run"
is "no workflow: nothing is fetched" "$(count "$FAKE_CURL_LOG")" 0

G checkout -q bad
reset
run bash "$HOOK" origin/main
is "by hand on a branch: the checked-out commit is checked against BASE" "$rc" 1
has "by hand: the finding is in the checked-out commit" "$out" "bad.sh:2:"
has "by hand: the branch's PR is looked up" "$(cat "$FAKE_GH_LOG")" "--head bad"
run bash "$HOOK" bad
is "by hand: BASE replaces origin/HEAD (the branch against itself is clean)" "$rc" 0
run bash "$HOOK" origin/nope
is "a BASE that does not exist is an error" "$rc" 2
has "the checker's message is shown" "$out" "base ref 'origin/nope' not found"
run bash "$HOOK" --help
is "--help exits 0" "$rc" 0
has "--help prints usage" "$out" "Usage: scripts/comment-check.sh"
G checkout -q main

reset
run PRE_COMMIT_TO_REF=0000000000000000000000000000000000000000 bash "$HOOK"
is "an all-zero sha is an error" "$rc" 2
G symbolic-ref --delete refs/remotes/origin/HEAD
push "$CLEAN"
is "no origin/HEAD is an error" "$rc" 2
has "origin/HEAD is named" "$out" "origin/HEAD"
G symbolic-ref refs/remotes/origin/HEAD refs/remotes/origin/main

cfg="$(cat "$REPO/.pre-commit-config.yaml")"
hook_block=""
case "$cfg" in *"id: comment-check"*) hook_block="${cfg#*id: comment-check}" ;; esac
hook_block="${hook_block%%- id:*}"
has "the pre-push hook entry exists" "$cfg" "id: comment-check"
has "it runs scripts/comment-check.sh" "$hook_block" "entry: scripts/comment-check.sh"
case "$hook_block" in *"stages: [pre-push]"*"always_run: true"*) pass "it runs at pre-push on every push" ;; *) bad "pre-push stage and always_run" ;; esac
has "it takes no filenames" "$hook_block" "pass_filenames: false"
if [ -x "$HOOK" ]; then pass "the script is executable"; else bad "the script is not executable"; fi

exit "$fail"

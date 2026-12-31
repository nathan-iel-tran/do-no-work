#!/bin/bash
# shellcheck disable=SC1091,SC2016,SC2034,SC2329 # the check strings are eval'd later and read $rc, $out and line_of
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PF="$REPO/bin/pr-preflight"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin" "$TMP/nobin"
export OPENSPEC_LOG="$TMP/openspec.log"
stub_install "$TMP/bin" openspec <<'FAKE'
#!/bin/bash
echo "$*" >>"$OPENSPEC_LOG"
[ "$1" = validate ] && [ "$3" = --strict ] || { echo "openspec: unexpected call: $*" >&2; exit 2; }
if [ -e "openspec/changes/$2/INVALID" ]; then echo "Change '$2' has 1 issue" >&2; exit 1; fi
echo "Change '$2' is valid"
FAKE
for t in bash git grep sed awk tr cat head sort uniq find ls dirname basename mktemp rm mkdir wc cut date uname env; do
  ln -s "$(command -v "$t")" "$TMP/nobin/$t"
done
mkdir -p "$TMP/home"
printf '[commit]\n\tgpgsign = true\n[gpg]\n\tprogram = false\n' >"$TMP/home/.gitconfig"
export PATH="$TMP/bin:$PATH" HOME="$TMP/home" GIT_CONFIG_GLOBAL=/dev/null GIT_CONFIG_SYSTEM=/dev/null

N=0
new_repo() {
  N=$((N + 1))
  R="$TMP/r$N"
  mkdir -p "$R/scripts" "$R/changelog.d" "$R/openspec/changes" "$R/bin"
  git -C "$R" init -q -b main
  git -C "$R" config user.email t@example.com
  git -C "$R" config user.name t
  cp "$REPO/scripts/changelog.sh" "$R/scripts/changelog.sh"
  printf '# changelog fragments\n' >"$R/changelog.d/README.md"
  printf 'schema: spec-driven\n' >"$R/openspec/config.yaml"
  printf '# repo\n`old-cmd` does things.\n' >"$R/README.md"
  : >"$R/bin/.keep"
  : >"$R/openspec/changes/.keep"
  git -C "$R" add -A
  git -C "$R" commit -q -m base
  git -C "$R" checkout -q -b feat
  : >"$OPENSPEC_LOG"
}
put() {
  mkdir -p "$(dirname "$R/$1")"
  printf '%s' "$2" >"$R/$1"
}
code_lines() {
  put src/code.txt "$(awk -v n="$1" 'BEGIN { for (i = 0; i < n; i++) print "line" }')"$'\n'
}
frag() { put "changelog.d/$1.md" $'a change\n'; }
commit() {
  git -C "$R" add -A
  git -C "$R" commit -q -m work
}
run() {
  rc=0
  out="$(bash "$PF" -C "$R" "$@" 2>&1)" || rc=$?
}
line_of() { printf '%s\n' "$out" | grep -E "^(ok|FAIL|skip) +$1" || true; }

new_repo
put docs/a.md $'one\ntwo\nthree\n'
frag feat-1
commit
run --base main
check "docs only: exit 0" '[ "$rc" = 0 ]'
check "docs only: no FAIL line" '! printf "%s\n" "$out" | grep -q "^FAIL"'
check "docs only: openspec check ok" 'line_of openspec | grep -q "^ok "'
check "docs only: changelog check ok" 'line_of changelog | grep -q "^ok "'
check "docs only: summary" 'printf "%s\n" "$out" | tail -n 1 | grep -qx "pr-preflight: 0 FAIL"'
check "docs only: validate never ran" '[ ! -s "$OPENSPEC_LOG" ]'

new_repo
code_lines 60
frag feat-1
commit
run --base main
check "60 code lines, no change folder: exit 1" '[ "$rc" = 1 ]'
check "60 code lines, no change folder: names the count" 'printf "%s\n" "$out" | grep -q "^FAIL .*no OpenSpec change for 60 code lines"'
check "60 code lines, no change folder: summary counts it" 'printf "%s\n" "$out" | tail -n 1 | grep -qx "pr-preflight: 1 FAIL"'

new_repo
code_lines 50
frag feat-1
commit
run --base main
check "exactly 50 code lines needs no change folder" '[ "$rc" = 0 ]'

for p in claude/agents/card.md claude/skills/s/SKILL.md claude/hooks/h.sh claude/rules.d/r.md claude/settings.example.json .github/workflows/w.yml; do
  new_repo
  put "$p" $'one\n'
  frag feat-1
  commit
  run --base main
  check "behaviour path $p, 1 line, no change folder: exit 1" '[ "$rc" = 1 ]'
  check "behaviour path $p: FAIL names the file" 'printf "%s\n" "$out" | grep -q "^FAIL .*no OpenSpec change for 1 code lines.*$p"'
done

new_repo
put claude/agents/card.md $'one\n'
frag feat-1
put openspec/changes/feat-1-x/proposal.md $'## Why\nx\n'
commit
run --base main
check "behaviour path with a change folder: exit 0" '[ "$rc" = 0 ]'

new_repo
code_lines 60
frag feat-1
put openspec/changes/feat-1-x/proposal.md $'## Why\nx\n'
commit
run --base main
check "change folder present: exit 0" '[ "$rc" = 0 ]'
check "change folder present: validated strictly" 'grep -qx "validate feat-1-x --strict" "$OPENSPEC_LOG"'
check "change folder present: validate line ok" 'line_of "openspec-validate" | grep -q "^ok .*feat-1-x"'

new_repo
code_lines 60
frag feat-1
put openspec/changes/feat-1-x/proposal.md $'## Why\nx\n'
put openspec/changes/feat-1-x/INVALID ''
commit
run --base main
check "invalid change: exit 1" '[ "$rc" = 1 ]'
check "invalid change: FAIL names the id" 'printf "%s\n" "$out" | grep -q "^FAIL .*openspec-validate.*feat-1-x"'
check "invalid change: shows openspec output" 'printf "%s\n" "$out" | grep -q "has 1 issue"'

new_repo
code_lines 60
frag feat-1
put openspec/changes/feat-1-x/proposal.md $'## Why\nx\n'
commit
rc=0
out="$(PATH="$TMP/nobin" bash "$PF" -C "$R" --base main 2>&1)" || rc=$?
check "no openspec binary: still exit 0 when all else passes" '[ "$rc" = 0 ]'
check "no openspec binary: validate line is skipped, not ok" 'line_of "openspec-validate" | grep -q "^skip .*not installed.*feat-1-x"'
check "no openspec binary: never printed ok for validate" '! printf "%s\n" "$out" | grep -q "^ok .*openspec-validate"'

new_repo
put openspec/changes/feat-0-old/proposal.md $'## Why\nx\n'
commit
git -C "$R" checkout -q main
git -C "$R" merge -q --ff-only feat
git -C "$R" checkout -q -b feat2
mkdir -p "$R/openspec/changes/archive"
git -C "$R" mv openspec/changes/feat-0-old openspec/changes/archive/2026-12-30-feat-0-old
code_lines 60
frag feat-2
commit
: >"$OPENSPEC_LOG"
run --base main
check "archive move counts as an OpenSpec change" 'line_of openspec | grep -q "^ok "'
check "archive move: exit 0" '[ "$rc" = 0 ]'
check "archive move: nothing is validated" '[ ! -s "$OPENSPEC_LOG" ]'

new_repo
put openspec/changes/feat-0-old/proposal.md $'## Why\nx\n'
put openspec/changes/archive/2026-01-01-feat-9-done/proposal.md $'## Why\nx\n'
commit
git -C "$R" checkout -q main
git -C "$R" merge -q --ff-only feat
git -C "$R" checkout -q -b feat3
git -C "$R" rm -q -r openspec/changes/feat-0-old
code_lines 60
frag feat-2
commit
: >"$OPENSPEC_LOG"
run --base main
check "deleted change folder is not an OpenSpec change: exit 1" '[ "$rc" = 1 ]'
check "deleted change folder: FAIL names the count" 'printf "%s\n" "$out" | grep -q "^FAIL .*no OpenSpec change for 60 code lines"'
check "deleted change folder: nothing is validated" '[ ! -s "$OPENSPEC_LOG" ]'
git -C "$R" checkout -q main
git -C "$R" checkout -q -b feat4
put openspec/changes/archive/2026-01-01-feat-9-done/proposal.md $'## Why\nedited\n'
code_lines 60
frag feat-2
commit
run --base main
check "edit to an archived change is not an OpenSpec change: exit 1" '[ "$rc" = 1 ]'
check "edit to an archived change: FAIL names the count" 'printf "%s\n" "$out" | grep -q "^FAIL .*no OpenSpec change for 60 code lines"'
put openspec/changes/feat-2-new/proposal.md $'## Why\nx\n'
commit
: >"$OPENSPEC_LOG"
run --base main
check "a live change beside the archived edit counts: exit 0" '[ "$rc" = 0 ]'
check "only the live change is validated" '[ "$(cat "$OPENSPEC_LOG")" = "validate feat-2-new --strict" ]'

check "the test never reads the real global git config" '[ "$(git config --global --get commit.gpgsign || true)" = "" ] && [ "$(GIT_CONFIG_GLOBAL="$HOME/.gitconfig" git config --global --get commit.gpgsign)" = true ]'
check "docs/scripts.md has the pr-preflight card" 'grep -qx "### \`pr-preflight\`" "$REPO/docs/scripts.md"'
check "docs/REFERENCE.md has the pr-preflight row" 'grep -qF "| [\`pr-preflight\`](scripts.md#pr-preflight) |" "$REPO/docs/REFERENCE.md"'

new_repo
code_lines 3
commit
run --base main
check "no fragment: exit 1" '[ "$rc" = 1 ]'
check "no fragment: FAIL names the missing fragment" 'printf "%s\n" "$out" | grep -q "^FAIL .*changelog.*no changelog.d/<type-N>.md fragment"'

new_repo
code_lines 3
frag feat-1
put changelog.d/oops.md $'bad name\n'
commit
run --base main
check "bad fragment name beside a valid one: exit 1" '[ "$rc" = 1 ]'
check "bad fragment name: FAIL says changelog.sh check fails" 'printf "%s\n" "$out" | grep -q "^FAIL  changelog: scripts/changelog.sh check fails"'
check "bad fragment name: changelog.sh output shown" 'printf "%s\n" "$out" | grep -q "^      .*oops.md"'
check "bad fragment name: the fragment itself was found" '! printf "%s\n" "$out" | grep -q "no changelog.d/<type-N>.md fragment added"'

new_repo
code_lines 3
frag feat-1
git -C "$R" rm -q -f scripts/changelog.sh
commit
run --base main
check "no changelog.sh: FAIL" 'printf "%s\n" "$out" | grep -q "^FAIL .*changelog.*scripts/changelog.sh"'

new_repo
code_lines 3
frag feat-1
put bin/newcmd $'#!/bin/bash\necho hi\n'
put README.md $'# repo\n`old-cmd` does things. `newcmd` too.\n'
commit
run --base main
check "non-executable new bin script: exit 1" '[ "$rc" = 1 ]'
check "non-executable new bin script: FAIL names the file" 'printf "%s\n" "$out" | grep -q "^FAIL .*bin/newcmd.*100644"'
git -C "$R" update-index --chmod=+x bin/newcmd
git -C "$R" commit -q -m exec
run --base main
check "executable in the index: exit 0" '[ "$rc" = 0 ]'
check "executable in the index: ok line" 'line_of exec | grep -q "^ok "'

new_repo
code_lines 3
frag feat-1
put bin/newcmd $'#!/bin/bash\necho hi\n'
git -C "$R" add -A
git -C "$R" update-index --chmod=+x bin/newcmd
git -C "$R" commit -q -m work
run --base main
check "bin command missing from README: exit 1" '[ "$rc" = 1 ]'
check "bin command missing from README: FAIL names it" 'printf "%s\n" "$out" | grep -q "^FAIL .*bin/newcmd.*README.md"'

new_repo
code_lines 3
frag feat-1
put bin/newcmd $'#!/bin/bash\necho hi\n'
put README.md $'# repo\nsee `newcmd-extra` only\n'
git -C "$R" add -A
git -C "$R" update-index --chmod=+x bin/newcmd
git -C "$R" commit -q -m work
run --base main
check "README naming a longer command does not count" 'printf "%s\n" "$out" | grep -q "^FAIL .*bin/newcmd.*README.md"'

new_repo
code_lines 3
frag feat-1
put scripts/lib.sh $'# sourced library\nX=1\n'
put scripts/data.json '{}'
put bin/helper.sh $'echo lib\n'
commit
run --base main
check "files with no shebang need no exec bit or README name" '[ "$rc" = 0 ]'

new_repo
code_lines 3
frag feat-1
put bin/gone $'#!/bin/bash\necho hi\n'
commit
git -C "$R" rm -q --cached bin/gone
run --base main
check "added file missing from the index: FAIL" 'printf "%s\n" "$out" | grep -q "^FAIL .*bin/gone.*not in the index"'

new_repo
git -C "$R" checkout -q main
put .github/pr-size.conf $'bogus 1\n'
commit
git -C "$R" checkout -q -b feat-conf
code_lines 3
frag feat-1
commit
run --base main
check "pr-size cannot count: FAIL names it" 'printf "%s\n" "$out" | grep -q "^FAIL .*openspec: cannot count code lines"'
check "pr-size cannot count: pr-size's reason is shown" 'printf "%s\n" "$out" | grep -q "unknown key .bogus."'
put openspec/changes/feat-1-x/proposal.md $'## Why\nx\n'
commit
run --base main
check "pr-size cannot count but a change folder exists: ok" '[ "$rc" = 0 ]'

new_repo
code_lines 3
frag feat-1
put scripts/tool.sh $'#!/bin/bash\necho hi\n'
commit
run --base main
check "non-executable new scripts/ script: FAIL" 'printf "%s\n" "$out" | grep -q "^FAIL .*scripts/tool.sh.*100644"'
check "scripts/ script needs no README name" '! printf "%s\n" "$out" | grep -q "README"'

new_repo
code_lines 3
frag feat-1
put "bin/odd name" $'#!/bin/bash\necho hi\n'
commit
run --base main
check "path with a space is reported whole" 'printf "%s\n" "$out" | grep -q "^FAIL .*bin/odd name.*100644"'

new_repo
rm -rf "$R/openspec"
git -C "$R" add -A
git -C "$R" commit -q -m "drop openspec"
git -C "$R" checkout -q -b feat-no-os
code_lines 60
frag feat-1
commit
run --base main
check "repo without openspec/config.yaml: exit 0" '[ "$rc" = 0 ]'
check "repo without openspec/config.yaml: both OpenSpec checks skipped" '[ "$(printf "%s\n" "$out" | grep -c "^skip .*openspec.*not an OpenSpec repo")" = 2 ]'

new_repo
code_lines 3
frag feat-1
commit
git -C "$R" update-ref refs/remotes/origin/main main
run
check "default base is origin/main" '[ "$rc" = 0 ] && printf "%s\n" "$out" | grep -q "^ok .*changelog"'

new_repo
run --base nope
check "unresolvable base: exit 2" '[ "$rc" = 2 ]'
check "unresolvable base: message" 'printf "%s\n" "$out" | grep -q "cannot resolve base nope"'

rc=0
out="$(bash "$PF" --bogus 2>&1)" || rc=$?
check "bad argument: exit 2 with usage" '[ "$rc" = 2 ] && printf "%s\n" "$out" | grep -q "^Usage: pr-preflight"'

new_repo
git -C "$R" checkout -q --orphan unrelated
git -C "$R" commit -q --allow-empty -m other
run --base main
check "no merge base: exit 2 with a message" '[ "$rc" = 2 ] && printf "%s\n" "$out" | grep -q "no merge base between main and HEAD"'

for flag in -C --base; do
  rc=0
  out="$(bash "$PF" "$flag" 2>&1)" || rc=$?
  check "$flag with no value: exit 2" '[ "$rc" = 2 ] && printf "%s\n" "$out" | grep -q "needs a"'
done

new_repo
code_lines 3
frag feat-1
put bin/newcmd $'#!/bin/bash\necho hi\n'
git -C "$R" rm -q -f README.md
git -C "$R" add -A
git -C "$R" update-index --chmod=+x bin/newcmd
git -C "$R" commit -q -m work
run --base main
check "no README.md at all: new command FAIL" 'printf "%s\n" "$out" | grep -q "^FAIL .*bin/newcmd.*README.md"'

rc=0
out="$(bash "$PF" --help 2>&1)" || rc=$?
check "--help: exit 0 with usage" '[ "$rc" = 0 ] && printf "%s\n" "$out" | grep -q "^Usage: pr-preflight"'

rc=0
out="$(bash "$PF" -C "$TMP" --base main 2>&1)" || rc=$?
check "not a git repo: exit 2" '[ "$rc" = 2 ]'

new_repo
code_lines 3
frag feat-1
commit
mkdir -p "$TMP/elsewhere"
rc=0
out="$(cd "$TMP/elsewhere" && bash "$PF" -C "$R" --base main 2>&1)" || rc=$?
check "-C runs against that repo from another directory" '[ "$rc" = 0 ]'

exit "$fail"

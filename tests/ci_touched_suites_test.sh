#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/scripts/ci-touched-suites.sh"
T="$(mktemp -d)"
trap 'rm -rf "$T"' EXIT
fail=0

ok() { echo "ok $1"; }
bad() { echo "FAIL $1" >&2; fail=1; }

put() {
  mkdir -p "$(dirname "$1/$2")"
  printf '%s\n' "$3" >"$1/$2"
}

SMOKE=portability_test.sh
FX="$T/fx"
mkdir -p "$FX"
git -C "$FX" init -q
put "$FX" tests/portability_test.sh 'echo smoke'
put "$FX" tests/foo_test.sh 'bash bin/foo'
put "$FX" tests/bar_test.sh 'bash claude/hooks/gate.sh'
put "$FX" tests/glob_test.sh 'for f in scripts/*.sh; do bash "$f"; done'
put "$FX" tests/docs_test.sh 'grep -q x docs/guide.md'
put "$FX" tests/cov_test.sh 'bash bin/cov'
put "$FX" tests/timed_test.sh 'bash bin/timed'
put "$FX" tests/helper_test.sh 'bash bin/uses-helper'
put "$FX" tests/test_isolation_test.sh 'echo shard 1'
put "$FX" tests/test_isolation_2_test.sh 'echo shard 2'
put "$FX" tests/guardlog_test.sh 'bash claude/hooks/guard-log.sh'
put "$FX" tests/shared_names_test.sh 'echo bin/team-lib.sh install.sh install.ps1 scripts/install-manifest.sh .github/workflows/ci.yml'
put "$FX" tests/shared_helper.sh 'echo helper'
put "$FX" tests/fixtures/data.json '{}'
put "$FX" tests/run-all.sh 'echo runner'
put "$FX" tests/isolation-suites.sh '#!/bin/bash
case "${1:-}" in
  "") echo tests/cov_test.sh; echo tests/timed_test.sh ;;
  --shard-count) echo 2 ;;
  --timed-shard) echo 2 ;;
  --shard) if [ "$2" = 1 ]; then echo tests/cov_test.sh; fi ;;
  --timed) echo tests/timed_test.sh ;;
  --shards) echo test_isolation_test.sh; echo test_isolation_2_test.sh ;;
esac'
put "$FX" bin/foo 'echo foo'
put "$FX" bin/orphan 'echo nobody tests me'
put "$FX" bin/cov 'echo cov'
put "$FX" bin/timed 'echo timed'
put "$FX" bin/team-lib.sh 'echo lib'
put "$FX" bin/sourced-helper 'echo sourced'
put "$FX" bin/uses-helper '#!/bin/bash
. "$(dirname "$0")/sourced-helper"'
put "$FX" claude/hooks/gate.sh 'python3 "$(dirname "$0")/helper.py"'
put "$FX" bin/helper.py 'print(1)'
put "$FX" bin/leaf.py 'print(2)'
put "$FX" claude/hooks/loaded.py 'print(4)'
put "$FX" tests/loaded_test.sh 'bash claude/hooks/loaded.py'
put "$FX" claude/skills/wanderlog/wl.py 'print(5)'
put "$FX" tests/wl_test.sh 'bash claude/skills/wanderlog/wl.py'
put "$FX" claude/hooks/guard-log.sh 'python3 leaf.py'
put "$FX" claude/hooks/user.sh '. "$(dirname "$0")/guard-log.sh"'
put "$FX" scripts/x.sh 'echo x'
put "$FX" docs/guide.md 'prose'
put "$FX" docs/other.md 'prose'
put "$FX" docs/libdoc.md 'prose'
put "$FX" README.md 'prose'
put "$FX" changelog.d/fix-1.md 'one line'
put "$FX" openspec/changes/c/proposal.md 'prose'
put "$FX" bin/deep.py 'print(3)'
put "$FX" claude/hooks/mid.sh 'python3 deep.py'
put "$FX" claude/hooks/top.sh 'bash mid.sh'
put "$FX" tests/top_test.sh 'bash claude/hooks/top.sh'
put "$FX" bin/data-named 'echo data'
put "$FX" claude/config.json '{"cmd": "bin/data-named"}'
put "$FX" tests/config_test.sh 'jq . claude/config.json'
put "$FX" tests/x_lib.sh 'bash bin/sharedtool; bash bin/helperonly; for f in hdir/*; do :; done; grep -q x docs/libdoc.md'
put "$FX" tests/x_test.sh '. "$(dirname "$0")/x_lib.sh"'
put "$FX" tests/x_2_test.sh '. "$(dirname "$0")/x_lib.sh"'
put "$FX" tests/other_test.sh 'bash bin/sharedtool'
put "$FX" bin/sharedtool 'echo sharedtool'
put "$FX" bin/helperonly 'echo helperonly'
put "$FX" hdir/a 'echo a'
put "$FX" tests/y_fixture.sh 'bash bin/fixtool'
put "$FX" tests/y_test.sh '. "$(dirname "$0")/y_fixture.sh"'
put "$FX" bin/fixtool 'echo fixtool'
put "$FX" tests/chain_base.sh 'bash bin/chainedtool'
put "$FX" tests/chain_top.sh '. "$(dirname "$0")/chain_base.sh"'
put "$FX" tests/chain_test.sh '. "$(dirname "$0")/chain_top.sh"'
put "$FX" bin/chainedtool 'echo chainedtool'
put "$FX" tests/fixtures/sub/setup.sh 'bash bin/subtool'
put "$FX" tests/sub_test.sh 'FIXT=tests/fixtures/sub/setup.sh; . "$FIXT"'
put "$FX" bin/subtool 'echo subtool'
put "$FX" tests/z_lib.sh 'cc tests/z_shim.c; cp tests/z_times.txt "$T"'
put "$FX" tests/z_shim.c 'int main(void){return system("bin/shimtool");}'
put "$FX" tests/z_times.txt 'bin/timedtool 3'
put "$FX" tests/z_test.sh '. "$(dirname "$0")/z_lib.sh"'
put "$FX" tests/loop_self.sh 'usage: loop_self.sh; bash bin/selftool'
put "$FX" tests/loop_a.sh 'source loop_b.sh; bash bin/pairtool'
put "$FX" tests/loop_b.sh 'source loop_a.sh'
put "$FX" tests/loop_self_test.sh '. "$(dirname "$0")/loop_self.sh"'
put "$FX" tests/loop_pair_test.sh '. "$(dirname "$0")/loop_a.sh"'
put "$FX" bin/selftool 'echo selftool'
put "$FX" bin/pairtool 'echo pairtool'
put "$FX" bin/shimtool 'echo shimtool'
put "$FX" bin/timedtool 'echo timedtool'
put "$FX" tests/ci_workflow_test.sh 'echo reads every workflow'
put "$FX" .github/workflows/other.yml 'name: other'
put "$FX" install.sh 'echo install'
put "$FX" .github/workflows/ci.yml 'name: ci'
put "$FX" claude/skills/tighten/HOOK-INSTALL.md 'wire the hook by hand'
put "$FX" claude/skills/tighten/scripts/tier.sh 'echo tier'
put "$FX" claude/skills/tighten/NOTES.md 'notes'
put "$FX" claude/skills/land/evals/one/graders/01-pinned.md 'the answer pins the head'
put "$FX" claude/skills/land/evals/one/graders/run.sh 'echo grade'
put "$FX" claude/skills/land/evals/one/case.yaml 'prompt: x'
put "$FX" claude/skills/land/evals/one/files/graders/seed.md 'seeded into the case repo'
put "$FX" claude/skills/land/evals/one/graders/deeper/02-x.md 'nested'
put "$FX" tests/suite-seconds.Linux.txt 'foo_test.sh 3'
put "$FX" tests/suite-seconds.txt 'foo_test.sh 4'
put "$FX" tests/parts_test.sh 'cat tests/suite-seconds.Linux.txt'
put "$FX" tests/fixtures/named.json '{}'
put "$FX" tests/fixtures/dirglob/a.json '{}'
put "$FX" tests/named_fx_test.sh 'jq . tests/fixtures/named.json'
put "$FX" tests/dirglob_test.sh 'for f in tests/fixtures/dirglob/*.json; do jq . "$f"; done'
put "$FX" tests/isolation_lib.sh 'echo isolation lib'
put "$FX" tests/iso_user_test.sh '. "$(dirname "$0")/isolation_lib.sh"'
put "$FX" scripts/review-eval/reval-main '#!/bin/bash
bash scripts/review-eval/lib/go.sh
for l in "$D"/lib/*.sh; do . "$l"; done'
put "$FX" scripts/review-eval/lib/go.sh '. "$(dirname "$0")/common.sh"'
put "$FX" scripts/review-eval/lib/common.sh 'echo common'
put "$FX" scripts/review-eval/lib/deep.sh '. "$(dirname "$0")/common.sh"'
put "$FX" scripts/review-eval/lib/report.sh '. "$(dirname "$0")/deep.sh"'
put "$FX" scripts/review-eval/other/data.jq '.x'
put "$FX" scripts/review-eval/other/orphan.sh 'echo nobody'
put "$FX" scripts/review-eval/lib/globbed.sh 'echo globbed'
put "$FX" scripts/review-eval/other/cfg.sh 'echo cfg'
put "$FX" tests/fixtures/qglob/q.json '{}'
put "$FX" tests/qglob_test.sh 'cp "$REPO/tests/fixtures/qglob/"* "$T/"'
put "$FX" tests/fixtures/qglob2/q.json '{}'
put "$FX" tests/qglob2_test.sh "cp '\$REPO/tests/fixtures/qglob2/'* x"
put "$FX" bin/sglob.sh 'echo s'
put "$FX" scripts/review-eval/other/viasrc.sh 'echo v'
put "$FX" bin/runs-viasrc.sh 'bash scripts/review-eval/other/viasrc.sh'
put "$FX" bin/sources-runs.sh '. bin/runs-viasrc.sh'
put "$FX" claude/tree-config.json '{"cmd": "scripts/review-eval/other/cfg.sh"}'
put "$FX" scripts/review-eval/other/outer.sh 'echo outer'
put "$FX" scripts/review-eval/other/leak.sh 'echo leak'
put "$FX" bin/leaks-in.sh '. "$HOME/scripts/review-eval/other/leak.sh"'
put "$FX" bin/review-eval-user '#!/bin/bash
bash scripts/review-eval/other/outer.sh'
put "$FX" tests/reval_test.sh 'bash scripts/review-eval/reval-main; bash scripts/review-eval/lib/report.sh'
put "$FX" tests/revalouter_test.sh 'bash bin/review-eval-user'
put "$FX" tests/revaldata_test.sh 'jq -f scripts/review-eval/other/data.jq x'
git -C "$FX" add -A

RC=0
OUT=""
ERR=""
scope() {
  local dir="$1"
  shift
  RC=0
  OUT="$(cd "$dir" && printf '%s\n' "$@" | "$SCRIPT" 2>"$T/err")" || RC=$?
  ERR="$(cat "$T/err")"
}

expect() {
  local name="$1" want="$2"
  shift 2
  scope "$FX" "$@"
  if [ "$RC" -eq 0 ] && [ "$OUT" = "$want" ]; then ok "$name"; else bad "$name: rc=$RC want '$want' got '$OUT' ($ERR)"; fi
}

expect "bin/team-lib.sh, a sourced library, is shared code" full bin/team-lib.sh
expect "bin/team-authority.sh, sourced by team-lib.sh, is shared code" full bin/team-authority.sh
expect "a test helper no suite names is unknown, so everything runs" full tests/shared_helper.sh
expect "the test runner is shared code" full tests/run-all.sh
expect "a test fixture no suite names is unknown, so everything runs" full tests/fixtures/data.json
expect "ci.yml is shared code" full .github/workflows/ci.yml
expect "install.sh is shared code" full install.sh
expect "install.ps1 is shared code" full install.ps1
expect "the install manifest is shared code" full scripts/install-manifest.sh
expect "a file another file sources is shared code" full bin/sourced-helper
expect "the tighten skill's HOOK-INSTALL.md is read by no suite, so it does not force full" "$SMOKE" claude/skills/tighten/HOOK-INSTALL.md
expect "a grader .md of the land evals is read by no suite, so it does not force full" "$SMOKE" claude/skills/land/evals/one/graders/01-pinned.md
expect "both together with a scoped script run that script's suite and the smoke suite" "foo_test.sh,$SMOKE" claude/skills/tighten/HOOK-INSTALL.md claude/skills/land/evals/one/graders/01-pinned.md bin/foo
expect "another .md file of the tighten skill still forces full" full claude/skills/tighten/NOTES.md
expect "a script of the tighten skill still forces full" full claude/skills/tighten/scripts/tier.sh
expect "a .md under graders/ of a case files/ directory, which a suite copies, still forces full" full claude/skills/land/evals/one/files/graders/seed.md
expect "a .md nested deeper under graders/ still forces full" full claude/skills/land/evals/one/graders/deeper/02-x.md
expect "a grader that is not a .md file still forces full" full claude/skills/land/evals/one/graders/run.sh
expect "a land eval file that is not a grader still forces full" full claude/skills/land/evals/one/case.yaml
expect "tests/suite-seconds.Linux.txt selects the suite that reads it, not everything" "parts_test.sh,$SMOKE" tests/suite-seconds.Linux.txt
expect "tests/suite-seconds.txt, named by no suite, is unknown, so everything runs" full tests/suite-seconds.txt
expect "a fixture a suite names selects that suite" "named_fx_test.sh,$SMOKE" tests/fixtures/named.json
expect "a fixture a suite reaches by its directory selects that suite" "dirglob_test.sh,$SMOKE" tests/fixtures/dirglob/a.json
expect "the isolation library is the runner's, so everything runs, though suites name it" full tests/isolation_lib.sh
expect "the isolation shard list is the runner's, so everything runs" full tests/isolation-suites.sh
expect "a library under scripts/review-eval/lib that only the tree sources selects the suites that name the tree's entry points" "$SMOKE,reval_test.sh" scripts/review-eval/lib/common.sh
expect "a library two sources away inside the tree selects the same suites" "$SMOKE,reval_test.sh" scripts/review-eval/lib/deep.sh
expect "a script in the tree that a suite names selects that suite" "$SMOKE,reval_test.sh" scripts/review-eval/lib/go.sh
expect "a data file of the tree that a suite names selects that suite" "$SMOKE,revaldata_test.sh" scripts/review-eval/other/data.jq
expect "a tree file only a script outside the tree names selects the suites of that script" "$SMOKE,revalouter_test.sh" scripts/review-eval/other/outer.sh
expect "a tree file a script outside the tree sources runs everything" full scripts/review-eval/other/leak.sh
expect "a library only the entry point loads through a lib/*.sh glob selects the suites that name the entry point" "$SMOKE,reval_test.sh" scripts/review-eval/lib/globbed.sh
expect "a fixture a suite copies with a quoted dir/\"* glob selects that suite" "$SMOKE,qglob_test.sh" tests/fixtures/qglob/q.json
expect "a fixture a suite copies with a single-quoted dir/'* glob selects that suite" "$SMOKE,qglob2_test.sh" tests/fixtures/qglob2/q.json
expect "a tree file only a script that other files source names runs everything" full scripts/review-eval/other/viasrc.sh
expect "a tree file only a data file outside the tree names runs everything" full scripts/review-eval/other/cfg.sh
expect "a tree file nothing names runs everything" full scripts/review-eval/other/orphan.sh
expect "one shared file in a list of touched suites runs everything" full tests/foo_test.sh bin/team-lib.sh docs/guide.md

expect "a suite's own file selects that suite" "foo_test.sh,$SMOKE" tests/foo_test.sh
expect "a code file a suite names selects that suite and no other" "foo_test.sh,$SMOKE" bin/foo
expect "a file in a directory a suite globs selects that suite" "glob_test.sh,$SMOKE" scripts/x.sh
expect "a file a hook names selects the suite that names the hook" "bar_test.sh,$SMOKE" claude/hooks/gate.sh
expect "a file named by a file a suite names selects that suite" "bar_test.sh,$SMOKE" bin/helper.py
expect "two touched files select the union, sorted" "bar_test.sh,foo_test.sh,$SMOKE" bin/helper.py bin/foo
expect "the same suite reached twice is listed once" "foo_test.sh,$SMOKE" bin/foo tests/foo_test.sh

expect "a code file no suite names is unknown, so everything runs" full bin/orphan
expect "one unknown file among known ones runs everything" full bin/foo bin/orphan
expect "a file named only by a script that other files source is unknown, so everything runs" full bin/leaf.py
expect "a file two scripts away from the one a suite names is unknown, so everything runs" full bin/deep.py
expect "a python module a hook loads by module name is shared code, even when a suite names it" full claude/hooks/loaded.py
expect "a skill with its own unit-test suite in run-all.sh is shared code, even when a suite names it" full claude/skills/wanderlog/wl.py
expect "a file named only by a config file a suite names is unknown, so everything runs" full bin/data-named
expect "a workflow other than ci.yml selects the suite that reads every workflow" "ci_workflow_test.sh,$SMOKE" .github/workflows/other.yml

expect "docs only runs the smoke suite" "$SMOKE" docs/other.md
expect "a docs change with its fragment, README and OpenSpec files runs the smoke suite" "$SMOKE" docs/other.md changelog.d/fix-1.md README.md openspec/changes/c/proposal.md
expect "a doc a suite names by path selects that suite and the smoke suite" "docs_test.sh,$SMOKE" docs/guide.md
expect "a deleted suite is not named" "$SMOKE" tests/gone_test.sh
expect "docs and a code file run the code file's suites and the smoke suite" "foo_test.sh,$SMOKE" docs/other.md bin/foo

expect "a covered suite is replaced by the isolation shard that runs it" "$SMOKE,test_isolation_test.sh" tests/cov_test.sh
expect "a covered suite in the timed shard is replaced by that shard" "$SMOKE,test_isolation_2_test.sh" tests/timed_test.sh
expect "a file a covered suite names selects its shard" "$SMOKE,test_isolation_test.sh" bin/cov
expect "a script that sources a library is selected by the suite that names it" "helper_test.sh,$SMOKE" bin/uses-helper

expect "a file a suite helper names selects the suites that source the helper too" "other_test.sh,$SMOKE,x_2_test.sh,x_test.sh" bin/sharedtool
expect "a file named only by a suite helper selects the suites that source it" "$SMOKE,x_2_test.sh,x_test.sh" bin/helperonly
expect "a file in a directory a suite helper globs selects the suites that source it" "$SMOKE,x_2_test.sh,x_test.sh" hdir/a
expect "a doc a suite helper names selects the suites that source it" "$SMOKE,x_2_test.sh,x_test.sh" docs/libdoc.md
expect "a suite helper selects the suites that source it" "$SMOKE,x_2_test.sh,x_test.sh" tests/x_lib.sh
expect "a helper not named _lib.sh selects the suites that source it" "$SMOKE,y_test.sh" bin/fixtool
expect "a helper sourced by another helper selects the suites that source the outer one" "chain_test.sh,$SMOKE" bin/chainedtool
expect "a helper under tests/fixtures selects the suites that name it" "$SMOKE,sub_test.sh" bin/subtool

expect "a file a non-shell helper names selects the suites that source its parent helper" "$SMOKE,z_test.sh" bin/shimtool
expect "a file a data file under tests names selects the suites that source its parent helper" "$SMOKE,z_test.sh" bin/timedtool
expect "a helper that names itself does not loop the walk" "loop_self_test.sh,$SMOKE" bin/selftool
expect "helpers that name each other do not loop the walk" "loop_pair_test.sh,$SMOKE" bin/pairtool
expect "a non-shell test helper selects the suites that source its parent helper" "$SMOKE,z_test.sh" tests/z_shim.c
expect "a test data file selects the suites that source its parent helper" "$SMOKE,z_test.sh" tests/z_times.txt

expect "empty input runs everything" full ""
expect "a path with a space runs everything" full "docs/a b.md"
expect "a path with a dollar sign runs everything" full 'docs/$x.md'
expect "a path with a backtick runs everything" full 'docs/`x`.md'
expect "a path with a quote runs everything" full 'docs/"x".md'
expect "a path with a semicolon runs everything" full 'docs/a;b.md'
expect "a git-quoted path runs everything" full '"docs/a\nb.md"'

scope "$FX" 'docs/::error::injected.md'
if [ "$OUT" = full ] && ! grep -q '::' <<<"$ERR"; then ok "an odd path is never echoed, so a file name cannot write a workflow command"; else bad "odd path echoed: $OUT / $ERR"; fi

scope "$FX" bin/team-lib.sh
if [ "$RC" -eq 0 ] && grep -q '^scope: full' <<<"$ERR" && grep -q 'bin/team-lib.sh' <<<"$ERR"; then ok "a full answer says why on stderr"; else bad "full reason: $ERR"; fi
scope "$FX" bin/foo
if [ "$RC" -eq 0 ] && grep -q '^scope: ' <<<"$ERR" && grep -q 'foo_test.sh' <<<"$ERR"; then ok "a narrow answer says which suites on stderr"; else bad "narrow reason: $ERR"; fi

scope "$FX" tests/foo_test.sh docs/other.md
if grep -q '^scope: tests/foo_test.sh -> foo_test.sh$' <<<"$ERR" && grep -q '^scope: docs/other.md -> no suite names it$' <<<"$ERR" && grep -q '^scope: run foo_test.sh,portability_test.sh$' <<<"$ERR"; then ok "stderr has a line for each path and a last line with the answer"; else bad "stderr lines: $ERR"; fi

scope "$FX" docs/later.md bin/team-lib.sh bin/foo
if grep -q '^scope: bin/foo -> foo_test.sh$' <<<"$ERR" && [ "$(tail -n 1 <<<"$ERR" | cut -c1-13)" = "scope: full (" ] && ! grep -q 'docs/later.md' <<<"$ERR"; then ok "the line that makes the answer full is the last and the paths after it get no line"; else bad "stderr after a full trigger: $ERR"; fi

FAKEGIT="$T/fakegit"
mkdir -p "$FAKEGIT"
printf '#!/bin/bash\nif [ "$1" = grep ]; then exit 128; fi\nexec %s "$@"\n' "$(command -v git)" >"$FAKEGIT/git"
chmod +x "$FAKEGIT/git"
RC=0
OUT="$(cd "$FX" && printf 'bin/foo\n' | PATH="$FAKEGIT:$PATH" "$SCRIPT" 2>"$T/err")" || RC=$?
if [ "$RC" -ne 0 ] && [ -z "$OUT" ] && grep -q 'git grep failed' "$T/err"; then ok "a git grep that errors (not just finds nothing) fails the script instead of reading as no match"; else bad "git grep failure: rc=$RC out='$OUT' $(cat "$T/err")"; fi

RC=0
OUT="$(cd "$FX/bin" && printf 'bin/foo\n' | "$SCRIPT" 2>/dev/null)" || RC=$?
if [ "$RC" -eq 0 ] && [ "$OUT" = "foo_test.sh,$SMOKE" ]; then ok "it works from a subdirectory of the checkout"; else bad "subdirectory: rc=$RC $OUT"; fi

RC=0
(cd "$T" && printf 'bin/foo\n' | "$SCRIPT" >/dev/null 2>&1) || RC=$?
if [ "$RC" -ne 0 ]; then ok "outside a checkout it fails and does not guess"; else bad "outside a checkout rc=$RC"; fi
RC=0
(cd "$FX" && "$SCRIPT" --bogus >/dev/null 2>&1 </dev/null) || RC=$?
if [ "$RC" -eq 2 ]; then ok "an unknown option exits 2"; else bad "unknown option rc=$RC"; fi

NOSHARD="$T/noshard"
mkdir -p "$NOSHARD"
git -C "$NOSHARD" init -q
put "$NOSHARD" tests/a_test.sh 'bash bin/a'
put "$NOSHARD" bin/a 'echo a'
git -C "$NOSHARD" add -A
scope "$NOSHARD" bin/a
if [ "$RC" -eq 0 ] && [ "$OUT" = "a_test.sh" ]; then ok "a checkout with no smoke suite and no isolation shards still gets a list"; else bad "no smoke: rc=$RC '$OUT'"; fi

scope "$NOSHARD" docs/x.md
if [ "$RC" -eq 0 ] && [ "$OUT" = full ]; then ok "a list that would be empty runs everything instead"; else bad "empty list: rc=$RC '$OUT'"; fi

listed="$("$REPO/tests/run-all.sh" --list)"
covered="$(cd "$REPO" && bash tests/isolation-suites.sh | sed 's#^tests/##')"
all_suites=()
for f in "$REPO"/tests/*_test.sh; do all_suites+=("tests/$(basename "$f")"); done
scope "$REPO" "${all_suites[@]}"
real_ok=1
if [ "$RC" -ne 0 ] || [ "$OUT" = full ] || [ -z "$OUT" ]; then
  echo "FAIL every real suite changed at once selects '$OUT' ($ERR)" >&2
  real_ok=0
fi
for f in "$REPO"/tests/*_test.sh; do
  n="$(basename "$f")"
  if grep -qx "$n" <<<"$covered"; then
    case ",$OUT," in *",$n,"*) echo "FAIL the covered suite $n is listed as well as its shard: $OUT" >&2; real_ok=0 ;; esac
  else
    case ",$OUT," in *",$n,"*) ;; *) echo "FAIL the suite $n is not in the list: $OUT" >&2; real_ok=0 ;; esac
  fi
done
for s in $(cd "$REPO" && bash tests/isolation-suites.sh --shards); do
  case ",$OUT," in *",$s,"*) ;; *) echo "FAIL the isolation shard $s is not in the list: $OUT" >&2; real_ok=0 ;; esac
done
IFS=, read -r -a names <<<"$OUT"
for s in "${names[@]}"; do
  grep -qx "$s" <<<"$listed" || { echo "FAIL the list names $s, which run-all.sh does not list" >&2; real_ok=0; }
done
if [ "$real_ok" -eq 1 ]; then ok "with every real suite changed, the list holds every suite not run by an isolation shard, every shard, and only names run-all.sh lists"; else bad "real suites"; fi

one_covered="$(head -n 1 <<<"$covered")"
scope "$REPO" "tests/$one_covered"
shards_in="$(tr ',' '\n' <<<"$OUT" | grep -c '^test_isolation.*_test\.sh$' || true)"
case ",$OUT," in
  *",$one_covered,"*) bad "a real covered suite ($one_covered) is listed itself: $OUT" ;;
  *) if [ "$shards_in" -eq 1 ]; then ok "a real covered suite is replaced by exactly one isolation shard"; else bad "real covered suite $one_covered: $OUT"; fi ;;
esac

scope "$REPO" bin/team-lib.sh
if [ "$OUT" = full ]; then ok "the real bin/team-lib.sh is shared code"; else bad "real team-lib: $OUT"; fi
scope "$REPO" changelog.d/fix-1.md docs/operations.md openspec/changes/x/tasks.md
case ",$OUT," in
  *",$SMOKE,"*) ok "the real prose paths select the smoke suite" ;;
  *) bad "real prose: $OUT" ;;
esac
scope "$REPO" tests/run-all.sh
if [ "$OUT" = full ]; then ok "the real test runner is shared code"; else bad "real runner: $OUT"; fi
scope "$REPO" .github/workflows/ci.yml
if [ "$OUT" = full ]; then ok "the real ci.yml is shared code"; else bad "real ci.yml: $OUT"; fi
scope "$REPO" tests/stub_lib.sh
if [ "$OUT" = full ]; then ok "the real tests/stub_lib.sh, which the runner sources, gives the full plan"; else bad "real stub_lib.sh: $OUT"; fi
scope "$REPO" tests/stub_shim.c
if [ "$OUT" = full ]; then ok "the real tests/stub_shim.c, which stub_lib.sh compiles, gives the full plan"; else bad "real stub_shim.c: $OUT"; fi
scope "$REPO" tests/fixtures/review-eval/build-repo.sh
case ",$OUT," in
  *",review_eval_run_test.sh,review_eval_test.sh,"*) ok "the real review-eval fixture builder selects the suites that name it" ;;
  *) bad "real build-repo.sh: $OUT" ;;
esac

runner_sourced="$(grep -oE '\. "\$REPO/tests/[A-Za-z0-9_.-]+"' "$REPO/tests/run-all.sh" | sed 's#.*tests/##; s#"$##')"
sourced_ok=1
[ -n "$runner_sourced" ] || sourced_ok=0
for f in $runner_sourced; do
  scope "$REPO" "tests/$f"
  if [ "$OUT" != full ]; then echo "FAIL run-all.sh sources tests/$f but it does not give full: $OUT" >&2; sourced_ok=0; fi
done
if [ "$sourced_ok" -eq 1 ]; then ok "every tests/ file run-all.sh sources gives the full plan"; else bad "runner-sourced files"; fi

extra_skills="$(grep -E '^  "[a-z-]+\|' "$REPO/tests/run-all.sh" | grep -oE 'claude/skills/[a-z-]+' | sort -u)"
skills_ok=1
[ "$(grep -c . <<<"$extra_skills")" -ge 3 ] || skills_ok=0
for d in $extra_skills; do
  scope "$REPO" "$d/anything.py"
  [ "$OUT" = full ] || { echo "FAIL $d, a skill run by an EXTRA suite of run-all.sh, selects '$OUT'" >&2; skills_ok=0; }
done
if [ "$skills_ok" -eq 1 ]; then ok "every skill that run-all.sh runs a unit-test suite for is shared code"; else bad "skills with a unit-test suite"; fi

exit "$fail"

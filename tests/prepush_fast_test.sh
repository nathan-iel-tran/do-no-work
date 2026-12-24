#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/scripts/prepush-fast.sh"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
SUITES="portability docs_links help_flags review_pin_bump ci_workflow"

mkroot() {
  local r="$TMP/$1" s
  mkdir -p "$r/scripts" "$r/tests" "$r/bin" "$r/claude/hooks"
  cp "$SCRIPT" "$r/scripts/prepush-fast.sh"
  for s in $SUITES; do
    printf '#!/bin/bash\necho "suite %s ran"\nexit 0\n' "$s" > "$r/tests/${s}_test.sh"
  done
  printf '#!/bin/bash\nexit 0\n' > "$r/scripts/changelog.sh"
  chmod +x "$r/scripts/changelog.sh"
  printf '#!/bin/bash\necho hi\n' > "$r/install.sh"
  printf '#!/bin/bash\necho hi\n' > "$r/bin/tool"
  printf '#!/bin/bash\necho hi\n' > "$r/claude/hooks/h.sh"
}
run() { (cd "$TMP" && env "${@:2}" bash "$TMP/$1/scripts/prepush-fast.sh") > "$TMP/out" 2>&1; }

mkroot good
rc=0; run good X=1 || rc=$?
check "all steps pass, exit 0" "[ $rc -eq 0 ]"
check "every suite reports ok" "[ \"\$(grep -c '^ok   ' '$TMP/out')\" -ge 7 ]"
check "prints the wall time" "grep -q 'prepush-fast: [0-9]*s' '$TMP/out'"

mkroot badsuite
printf '#!/bin/bash\necho "boom detail"\nexit 1\n' > "$TMP/badsuite/tests/help_flags_test.sh"
rc=0; run badsuite X=1 || rc=$?
check "a failing suite exits 1" "[ $rc -eq 1 ]"
check "the failing suite is named" "grep -q '^FAIL help_flags' '$TMP/out'"
check "its output is shown" "grep -q 'boom detail' '$TMP/out'"
check "the other suites still report" "grep -q '^ok   portability' '$TMP/out'"

mkroot syntax
printf '#!/bin/bash\nif then\n' > "$TMP/syntax/bin/broken"
rc=0; run syntax X=1 || rc=$?
check "a syntax error exits 1" "[ $rc -eq 1 ]"
check "the syntax step names the file" "grep -q 'bin/broken' '$TMP/out'"

mkroot nonbash
printf '#!/usr/bin/env python3\nthis is not shell (\n' > "$TMP/nonbash/bin/py"
rc=0; run nonbash X=1 || rc=$?
check "a non-bash script is not syntax-checked" "[ $rc -eq 0 ]"

mkroot missing
mv "$TMP/missing/tests/docs_links_test.sh" "$TMP/missing/tests/gone"
rc=0; run missing X=1 || rc=$?
check "a missing suite fails" "[ $rc -eq 1 ]"
check "the missing suite is named" "grep -q '^FAIL docs_links' '$TMP/out'"

mkroot changelog
printf '#!/bin/bash\necho "bad fragment"\nexit 1\n' > "$TMP/changelog/scripts/changelog.sh"
rc=0; run changelog X=1 || rc=$?
check "a changelog failure exits 1" "[ $rc -eq 1 ]"

mkroot gitenv
printf '#!/bin/bash\nfor v in GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE; do eval "x=\\${$v:-}"; [ -z "$x" ] || { echo "$v leaked"; exit 1; }; done\n' > "$TMP/gitenv/tests/ci_workflow_test.sh"
for v in GIT_DIR GIT_WORK_TREE GIT_INDEX_FILE; do
  rc=0; run gitenv "$v=/nonexistent" || rc=$?
  check "$v is cleared for the suites" "[ $rc -eq 0 ]"
done

for where in install.sh tests/extra_test.sh claude/hooks/bad.sh bin/bad; do
  d="syn_$(echo "$where" | tr '/.' '__')"
  mkroot "$d"
  printf '#!/bin/bash\nif then\n' > "$TMP/$d/$where"
  rc=0; run "$d" X=1 || rc=$?
  check "syntax error in $where fails" "[ $rc -eq 1 ] && grep -q '$where' '$TMP/out'"
done

mkroot clean
mkdir "$TMP/clean_tmp"
rc=0; (cd "$TMP" && TMPDIR="$TMP/clean_tmp" bash "$TMP/clean/scripts/prepush-fast.sh") > "$TMP/out" 2>&1 || rc=$?
check "temp dir is removed after a normal run" "[ $rc -eq 0 ] && [ -z \"\$(ls -A '$TMP/clean_tmp')\" ]"

RESET_SIGINT=()
if command -v perl >/dev/null 2>&1; then
  RESET_SIGINT=(perl -e '$SIG{INT} = "DEFAULT"; exec @ARGV')
fi
for sig in TERM INT; do
  if [ "$sig" = INT ] && [ "${#RESET_SIGINT[@]}" -eq 0 ]; then
    echo "ok   SIGINT case skipped: no perl to restore the default signal (a background start ignores it)"
    continue
  fi
  mkroot "sig$sig"
  mkdir "$TMP/sig${sig}_tmp"
  printf '#!/bin/bash\nsleep 4\n' > "$TMP/sig$sig/tests/help_flags_test.sh"
  (cd "$TMP" && TMPDIR="$TMP/sig${sig}_tmp" exec ${RESET_SIGINT[@]+"${RESET_SIGINT[@]}"} bash "$TMP/sig$sig/scripts/prepush-fast.sh") > "$TMP/out" 2>&1 &
  pid=$!
  n=0
  while [ -z "$(ls -A "$TMP/sig${sig}_tmp")" ] && [ "$n" -lt 50 ]; do sleep 0.1; n=$((n + 1)); done
  sleep 0.3
  kill -"$sig" "$pid"
  rc=0; wait "$pid" || rc=$?
  check "SIG$sig exits non-zero" "[ $rc -ne 0 ]"
  check "temp dir is removed after SIG$sig" "[ -z \"\$(ls -A '$TMP/sig${sig}_tmp')\" ]"
done

check "hook runs at pre-push beside pr-size" "grep -q 'entry: scripts/prepush-fast.sh' '$REPO/.pre-commit-config.yaml'"
hook_block="$(sed -n '/id: prepush-fast/,/always_run/p' "$REPO/.pre-commit-config.yaml")"
check "hook is pre-push, no filenames, always runs" "case \"\$hook_block\" in *'stages: [pre-push]'*'pass_filenames: false'*'always_run: true'*) true ;; *) false ;; esac"
for s in $SUITES; do
  check "listed suite $s exists in the repo" "[ -f '$REPO/tests/${s}_test.sh' ]"
done

exit $fail

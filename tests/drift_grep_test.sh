#!/bin/bash
# shellcheck disable=SC2016,SC2034 # the check strings are eval'd later and read $rc and $out
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DG="$REPO/bin/drift-grep"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

put() {
  mkdir -p "$(dirname "$R/$1")"
  printf '%s\n' "$2" >"$R/$1"
}

mkrepo() {
  R="$TMP/$1"
  mkdir -p "$R"
  git -C "$R" init -q -b main
  git -C "$R" config user.email t@example.com
  git -C "$R" config user.name t
}

commit_all() {
  git -C "$R" add -A
  git -C "$R" commit -q -m "$1"
}

feature() { git -C "$R" checkout -q -b feature; }

run() {
  rc=0
  out="$(cd "$R" && "$DG" "$@" 2>"$TMP/err")" || rc=$?
}

flags() { printf '%s\n' "$out" | grep -qF -- "$1"; }

mkrepo c24
put deploy/checkin.plist '<key>StartInterval</key><integer>60</integer>'
put openspec/specs/continuous-deploy/spec.md 'The daemon SHALL run auto-deploy.sh every 60 seconds.'
put docs/deploy.md 'Polls each 60 s.'
commit_all base
feature
put deploy/checkin.plist '<key>StartInterval</key><integer>120</integer>'
commit_all change
run main
check "case 24: exit 0" '[ "$rc" = 0 ]'
check "case 24: live spec line listed" 'flags "openspec/specs/continuous-deploy/spec.md:1:"'
check "case 24: doc line listed" 'flags "docs/deploy.md:1:"'

mkrepo c34
put ci.sh 'JOBS=${JOBS:-6}'
put openspec/changes/chore-213-x/specs/pr-tooling/spec.md 'The runner SHALL cap at JOBS=6.'
put openspec/changes/fix-62-y/specs/pr-tooling/spec.md 'The default is JOBS=60 on big hosts.'
commit_all base
feature
put ci.sh 'JOBS=${JOBS:-8}'
commit_all change
run main
check "case 34: pending delta listed" 'flags "openspec/changes/chore-213-x/specs/pr-tooling/spec.md:1:"'
check "case 34: JOBS=60 is not JOBS=6" '! flags "fix-62-y"'

mkrepo c46
put .github/workflows/factory-image.yml 'name: factory image'
put openspec/changes/chore-230-drop/proposal.md 'Archive order: remove .github/workflows/factory-image.yml first.'
put TODO.md '- [ ] check .github/workflows/factory-image.yml after merge'
commit_all base
feature
git -C "$R" rm -q .github/workflows/factory-image.yml
commit_all change
run main
check "case 46: proposal listed" 'flags "openspec/changes/chore-230-drop/proposal.md:1:"'
check "case 46: TODO listed" 'flags "TODO.md:1:"'

mkrepo c41
put .github/workflows/ci.yml 'runs-on: ${{ vars.MINI_RUNNER_LABEL }}'
put openspec/config.yaml 'CI: macOS leg is routed by MINI_RUNNER_LABEL to the self-hosted runner.'
commit_all base
feature
put .github/workflows/ci.yml 'runs-on: macos-latest'
commit_all change
run main
check "case 41: config.yaml listed" 'flags "openspec/config.yaml:1:"'

mkrepo c19
put .github/workflows/deploy.yml 'if: needs.detect.outputs.DEPLOY_INFRA_ONLY == 1'
put openspec/changes/feat-9-three-jobs/design.md 'The detect job sets DEPLOY_INFRA_ONLY for the other two jobs.'
commit_all base
feature
put .github/workflows/deploy.yml 'if: github.ref == refs/heads/main'
commit_all change
run main
check "case 19: pending design listed" 'flags "openspec/changes/feat-9-three-jobs/design.md:1:"'

mkrepo code
put a.sh 'run --verbose --other-flag RETRY_LIMIT=3'
put b.sh 'tool --verbose'
put docs/x.md 'Pass --verbose. Pass --other-flag. See RETRY_LIMIT.'
commit_all base
feature
put a.sh 'run --other-flag RETRY_LIMIT_NEW=3'
put c.sh 'export RETRY_LIMIT=3'
put b.sh 'tool --verbose'
commit_all change
run main
check "still in code: --verbose not listed" '! flags "--verbose"'
check "added back elsewhere in the diff: RETRY_LIMIT not listed" '! flags "RETRY_LIMIT ("'

mkrepo edge
put a.sh 'run --foo scripts/gone.sh 30s'
put docs/x.md 'Use --foo-bar here and scripts/gone.sh.bak and 300 seconds.'
put CHANGELOG.md 'old --foo scripts/gone.sh 30s'
put changelog.d/feat-1.md 'old --foo'
put openspec/changes/archive/2025-x/proposal.md 'old --foo scripts/gone.sh'
put README.md 'Waits 30 seconds.'
commit_all base
feature
put a.sh 'run'
put openspec/changes/new-one/proposal.md 'Remove --foo and scripts/gone.sh.'
commit_all change
run main
check "boundary: --foo-bar is not --foo" '! flags "docs/x.md"'
check "unit alias: 30s found as 30 seconds" 'flags "README.md:1:"'
check "30s does not match 300 seconds" '! flags "docs/x.md:1:Use"'
check "changelog is history" '! flags "CHANGELOG.md" && ! flags "changelog.d/"'
check "archive is history" '! flags "archive"'
check "a doc the diff adds is not searched" '! flags "new-one"'

mkrepo bare
put a.sh 'sleep 45'
put docs/x.md 'Count 45 items. Wait 45 seconds. Port 4500.'
commit_all base
feature
put a.sh 'sleep 90'
commit_all change
run main
check "bare number: unit form listed" 'flags "docs/x.md:1:"'
mkrepo bare2
put a.sh 'sleep 45'
put docs/x.md 'Count 45 items. Port 4500.'
commit_all base
feature
put a.sh 'sleep 90'
commit_all change
run main
check "bare number: no unit in doc, nothing listed" 'flags "no stale literals"'

mkrepo strict
put a.sh 'run --gone'
put docs/x.md 'Use --gone.'
commit_all base
feature
put a.sh 'run'
commit_all change
run main
check "advisory exit 0" '[ "$rc" = 0 ]'
run --strict main
check "--strict exits 1 on a finding" '[ "$rc" = 1 ]'
mkrepo clean
put a.sh 'run'
commit_all base
feature
put a.sh 'run again'
commit_all change
run --strict main
check "--strict exits 0 when clean" '[ "$rc" = 0 ] && flags "no stale literals"'

mkrepo origin
put a.sh 'run --gone'
put docs/x.md 'Use --gone.'
commit_all base
git -C "$R" update-ref refs/remotes/origin/main main
feature
put a.sh 'run'
run
check "default base origin/main" 'flags "docs/x.md:1:"'

run --strict nosuchbase
check "unresolvable base exits 2" '[ "$rc" = 2 ] && grep -q nosuchbase "$TMP/err"'
run --bogus
check "unknown option exits 2" '[ "$rc" = 2 ]'
rc=0
(cd "$TMP" && "$DG" main >/dev/null 2>"$TMP/err") || rc=$?
check "outside a repo exits 2" '[ "$rc" = 2 ]'

mkrepo bin
mkdir -p "$R/assets"
printf 'PNG\000\001\002' >"$R/assets/logo.png"
: >"$R/placeholder.sh"
put README.md 'See assets/logo.png and placeholder.sh.'
commit_all base
feature
git -C "$R" rm -q assets/logo.png placeholder.sh
commit_all change
run main
check "deleted binary file path listed" 'flags "assets/logo.png (removed from assets/logo.png)"'
check "deleted empty file path listed" 'flags "placeholder.sh (removed from placeholder.sh)"'

mkrepo cap
put a.sh 'run --gone'
put docs/x.md 'Use --gone one.
Use --gone two.
Use --gone three.
Use --gone four.
Use --gone five.
Use --gone six.'
commit_all base
feature
put a.sh 'run'
commit_all change
run main
check "hits capped at five" '[ "$(printf "%s\n" "$out" | grep -c "^  docs/x.md:")" = 5 ]'
check "cap line says how many more" 'flags "  ... 1 more"'

exit "$fail"

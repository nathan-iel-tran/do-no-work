#!/bin/bash
set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
UBUNTU_FOUR='{"os":"ubuntu-latest","part":1,"parts":4},{"os":"ubuntu-latest","part":2,"parts":4},{"os":"ubuntu-latest","part":3,"parts":4},{"os":"ubuntu-latest","part":4,"parts":4}'
UBUNTU_THREE='{"os":"ubuntu-latest","part":1,"parts":3},{"os":"ubuntu-latest","part":2,"parts":3},{"os":"ubuntu-latest","part":3,"parts":3}'
MACOS_FULL='{"os":"macos-latest","part":1,"parts":2},{"os":"macos-latest","part":2,"parts":2}'
MACOS_ONE='{"os":"macos-latest","part":1,"parts":1}'

usage() {
  cat <<'USAGE'
Usage: scripts/ci-plan.sh <pull_request|push> < changed-paths
       scripts/ci-plan.sh merge_group <base-sha>
Prints the shard plan of ci.yml as two lines for $GITHUB_OUTPUT: matrix=<json> and suites=<list>.
Three Ubuntu parts run beside the two macOS parts and four otherwise. For a pull request the changed
paths are read from stdin, one per line, from inside a git checkout of the change: no macOS part when every path is prose,
two macOS parts running everything when a CI file changed or scripts/ci-touched-suites.sh prints
"full", otherwise one macOS part running the suites it printed. A merge group takes the paths from
git diff <base-sha> HEAD (fetching the base when the checkout lacks it) and plans them the same way, so every
pull request in the group counts; a missing or malformed base, a failed fetch, a failed or empty diff and a
failing or empty scripts/ci-touched-suites.sh give the full plan. A push gets two macOS parts running
everything and reads no paths. The reason goes to stderr.
USAGE
}

note() { printf 'plan: %s\n' "$*" >&2; }

emit() {
  local rows="$UBUNTU_FOUR"
  if [ "$1" = "$MACOS_FULL" ]; then rows="$UBUNTU_THREE"; fi
  if [ -n "$1" ]; then rows="$rows,$1"; fi
  printf 'matrix={"include":[%s]}\n' "$rows"
  printf 'suites=%s\n' "$2"
}

is_prose() {
  case "$1" in
    docs/* | changelog.d/* | openspec/changes/*) return 0 ;;
    */*) return 1 ;;
    *.md | LICENSE) return 0 ;;
  esac
  return 1
}

is_ci_file() {
  case "$1" in
    .github/workflows/ci.yml) return 0 ;;
    .github/workflows/*.yml) return 1 ;;
    .github/* | scripts/ci-*.sh) return 0 ;;
    tests/*/*) return 1 ;;
    tests/*_test.sh) return 1 ;;
    tests/run-all.sh | tests/isolation*.sh) return 0 ;;
  esac
  return 1
}

plan_paths() {
  local changed p all_prose=1 suites
  changed="$(sed '/^$/d' | sort -u)"
  if [ -z "$changed" ]; then
    note "no changed files were given, so macOS runs everything"
    emit "$MACOS_FULL" full
    return 0
  fi
  while IFS= read -r p; do
    if is_ci_file "$p"; then
      note "$p is a CI file, so macOS runs everything"
      emit "$MACOS_FULL" full
      return 0
    fi
    if ! is_prose "$p"; then all_prose=0; fi
  done <<<"$changed"
  if [ "$all_prose" = 1 ]; then
    note "every changed path is prose, so no macOS part"
    emit "" ""
    return 0
  fi
  suites="$(printf '%s\n' "$changed" | "$HERE/ci-touched-suites.sh")" || { echo "ci-plan: ci-touched-suites.sh failed" >&2; return 1; }
  if [ -z "$suites" ]; then
    echo "ci-plan: ci-touched-suites.sh printed no suites" >&2
    return 1
  fi
  if [ "$suites" = full ]; then
    note "ci-touched-suites.sh says full, so macOS runs everything"
    emit "$MACOS_FULL" full
    return 0
  fi
  note "one macOS part runs $suites"
  emit "$MACOS_ONE" "$suites"
}

plan_full() {
  note "$1, so macOS runs everything"
  emit "$MACOS_FULL" full
}

plan_merge_group() {
  local base="${1:-}" changed plan
  if ! [[ "$base" =~ ^[0-9a-f]{40}$ ]]; then
    plan_full "no usable base sha was given"
    return 0
  fi
  if ! git cat-file -e "$base^{commit}" 2>/dev/null; then
    if ! git fetch --quiet --no-tags --depth=1 origin "$base" 2>/dev/null; then
      plan_full "the base sha cannot be fetched"
      return 0
    fi
  fi
  if ! changed="$(git diff --no-renames --name-only "$base" HEAD 2>/dev/null)"; then
    plan_full "the diff against the base failed"
    return 0
  fi
  if [ -z "$changed" ]; then
    plan_full "the diff against the base is empty"
    return 0
  fi
  if ! plan="$(printf '%s\n' "$changed" | plan_paths)"; then
    plan_full "the paths could not be planned"
    return 0
  fi
  printf '%s\n' "$plan"
}

main() {
  case "${1:-}" in
    pull_request) plan_paths ;;
    merge_group) plan_merge_group "${2:-}" ;;
    push) plan_full "a push runs the full suite on both macOS parts" ;;
    -h | --help) usage ;;
    *) usage >&2; return 2 ;;
  esac
}

main "$@"

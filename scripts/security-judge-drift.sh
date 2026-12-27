#!/bin/bash
set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
ROOT="$(cd "$HERE/.." && pwd)"
WORK=""

usage() {
  cat <<'USAGE'
Usage: scripts/security-judge-drift.sh [tree [baseline.json]]

Extracts the permission surface of <tree> (default: this checkout) with scripts/security-surface.sh and
compares it with the owner-approved baseline (default: <tree>/.github/security-judge/baseline.json). The
thresholds come from the "drift" object of this checkout's .github/security-judge/policy.json. Run it on the
default branch only: it trusts the tree.

Prints one "breach: ..." line per breach, or "security drift: none". It never edits the baseline.
Exit codes: 0 no breach, 1 breach, 2 error or usage.
USAGE
}

cleanup() {
  if [ -n "$WORK" ]; then rm -rf "$WORK"; fi
}

die() {
  echo "security-judge-drift: $*" >&2
  exit 2
}

main() {
  local tree baseline policy lines
  case "${1:-}" in
    -h | --help) usage; return 0 ;;
  esac
  [ "$#" -le 2 ] || { usage >&2; return 2; }
  tree="${1:-$ROOT}"
  baseline="${2:-$tree/.github/security-judge/baseline.json}"
  policy="$ROOT/.github/security-judge/policy.json"
  [ -d "$tree" ] || die "$tree: not a directory"
  [ -f "$baseline" ] || die "$baseline: baseline not found"
  [ -f "$policy" ] || die "$policy: policy not found"
  WORK="$(mktemp -d)"
  trap cleanup EXIT
  bash "$HERE/security-surface.sh" "$tree" >"$WORK/current.json" || die "cannot extract the surface of $tree"
  bash "$HERE/security-surface.sh" compare "$baseline" "$WORK/current.json" >"$WORK/compare.out" || die "cannot compare with $baseline"
  lines="$(sed -n 2p "$WORK/compare.out" | jq -r --slurpfile base "$baseline" --slurpfile pol "$policy" '
    . as $d
    | $pol[0].drift as $t
    | def names($a): $a | join(", ");
      [ ($t.no_growth[] as $s | select(($d.sets[$s].added | length) > 0) | "breach: \($s) added: \(names($d.sets[$s].added))"),
        ($t.no_write_growth[] as $s
         | ($d.sets[$s].added | map(select(test("write(-all)?$|[|]inherit$")))) as $w
         | select(($w | length) > 0) | "breach: \($s) write added: \(names($w))"),
        ($t.no_removal[] as $s | select(($d.sets[$s].removed | length) > 0) | "breach: \($s) removed: \(names($d.sets[$s].removed))"),
        (($d.sets.tools.added | length) as $n
         | ([$t.tools_max_added, (($base[0].tools | length) * $t.tools_max_added_percent / 100 | floor)] | min) as $lim
         | select($n > $lim) | "breach: tools grew by \($n), limit \($lim): \(names($d.sets.tools.added))")
      ] | .[]')" || die "cannot evaluate the thresholds"
  if [ -z "$lines" ]; then
    echo "security drift: none"
    return 0
  fi
  printf '%s\n' "$lines"
  return 1
}

main "$@"

#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"

policy_defaults() {
  jq -c '. + {policy_version: "builtin"}' "$CR_LIB_DIR/default-policy.json"
}

policy_load() {
  local rev="$1" path="$2" blob raw
  if ! git rev-parse --verify --quiet "$rev^{commit}" > /dev/null; then
    echo "base revision $rev not found"
    return 1
  fi
  blob=$(git ls-tree "$rev" -- "$path" | awk '{print $3}')
  if [ -z "$blob" ]; then
    policy_defaults
    return 0
  fi
  raw=$(git cat-file blob "$blob") || { echo "cannot read $path at $rev"; return 1; }
  jq -c --argjson user "$raw" --arg version "$blob" -f "$CR_LIB_DIR/policy-merge.jq" "$CR_LIB_DIR/default-policy.json" 2>&1 ||
    return 1
}

glob_match() {
  local p="$1" g="$2" g2
  g2="${g//\*\*/*}"
  # shellcheck disable=SC2254 # globs from the policy are patterns by design
  case "$p" in $g2) return 0 ;; esac
  case "$g" in
    '**/'*)
      g2="${g#\*\*/}"
      g2="${g2//\*\*/*}"
      # shellcheck disable=SC2254 # globs from the policy are patterns by design
      case "$p" in $g2) return 0 ;; esac
      ;;
  esac
  return 1
}

any_glob() {
  local p="$1" g
  shift
  for g in "$@"; do
    glob_match "$p" "$g" && return 0
  done
  return 1
}

policy_arrays() {
  local g r
  T2_G=()
  T0_G=()
  RC_G=()
  SK_R=()
  SK_G=()
  while IFS= read -r g; do T2_G+=("$g"); done < <(jq -r '.t2[]' "$1")
  while IFS= read -r g; do T0_G+=("$g"); done < <(jq -r '.t0[]' "$1")
  while IFS= read -r g; do RC_G+=("$g"); done < <(jq -r '.review_config[]' "$1")
  while IFS=' ' read -r r g; do
    SK_R+=("$r")
    SK_G+=("$g")
  done < <(jq -r '.skip | to_entries[] | .key as $k | .value[] | $k + " " + .' "$1")
}

classify_path() {
  local p="$1" bin="$2" i
  CP_TIER=T1
  CP_SKIP="-"
  CP_CFG=false
  if any_glob "$p" "${RC_G[@]}"; then
    CP_CFG=true
    CP_TIER=T2
  elif any_glob "$p" "${T2_G[@]}"; then
    CP_TIER=T2
  elif any_glob "$p" "${T0_G[@]}"; then
    CP_TIER=T0
  fi
  [ "$CP_TIER" = T2 ] && return 0
  if [ "$bin" = true ]; then
    CP_SKIP=binary
    return 0
  fi
  for ((i = 0; i < ${#SK_G[@]}; i++)); do
    if glob_match "$p" "${SK_G[$i]}"; then
      CP_SKIP="${SK_R[$i]}"
      return 0
    fi
  done
}

classify_files() {
  local dir path bin
  dir=$(mktemp -d)
  printf '%s' "$1" > "$dir/changed.json"
  printf '%s' "$2" > "$dir/policy.json"
  policy_arrays "$dir/policy.json"
  while IFS=$'\t' read -r path bin; do
    classify_path "$path" "$bin"
    printf '%s\t%s\t%s\t%s\n' "$CP_TIER" "$CP_SKIP" "$CP_CFG" "$path"
  done < <(jq -r '.[] | [.path, (.binary | tostring)] | @tsv' "$dir/changed.json") |
    jq -R -n --slurpfile changed "$dir/changed.json" '
      $changed[0] as $c
      | [inputs | split("\t")] as $rows
      | [range(0; $rows | length) as $i
         | $c[$i] + {
             tier: $rows[$i][0],
             skip_reason: (if $rows[$i][1] == "-" then null else $rows[$i][1] end),
             review_config: ($rows[$i][2] == "true"),
             lines_changed: ($c[$i].added + $c[$i].deleted)
           }]'
  rm -rf "$dir"
}

pr_tier_of() {
  jq -r '(map(.tier) | map(ltrimstr("T") | tonumber) | max // 0) | "T\(.)"'
}

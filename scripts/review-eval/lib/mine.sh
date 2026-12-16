#!/bin/bash

MINE_PR_FIELDS="number,title,body,mergedAt,mergeCommit,baseRefName,headRefOid,additions,deletions,author,url"

mine_usage() {
  cat <<'USAGE'
Usage: review-eval mine [--repo owner/name[=path]]... [--repos-file F] [options]
Builds the recall set (PRs later reverted or fixed, with the defect location on the PR head) and a
precision pool from local clones and gh. Repos: --repo and --repos-file, else FLEET_FILE, else
~/.config/do-no-work/fleet.txt (one owner/name[=path] per line). A clone without an explicit path is
found by matching origin under REVIEW_EVAL_CLONES (default ~/Github). Rewrites the dataset of the repos given.
  --since DATE          only PRs merged on or after DATE (YYYY-MM-DD)
  --max-days N          a fix counts for a PR merged at most N days before it (default 90)
  --max-fix-lines N     skip fix PRs changing more source lines (default 400)
  --max-locations N     skip a defect spread over more than N ranges (default 12)
  --min-confidence C    high | medium | low: lowest confidence kept in the recall set (default medium)
  --share PERCENT       blamed-line share of the top PR a PR needs to be blamed too (default 50)
  --precision N         select N precision-set PRs round-robin across repos (default 0)
  --min-age-days N      a precision PR merged at least N days ago (default 90)
  --jobs N              repos mined in parallel (default 4)
  --no-fetch            do not `git fetch origin` in the clones
Env: REVIEW_EVAL_HOME, REVIEW_EVAL_CLONES, REVIEW_EVAL_CACHE_TTL, REVIEW_EVAL_MAX_WAIT.
USAGE
}

is_generated_path() {
  case "$1" in
    *.lock | package-lock.json | */package-lock.json | pnpm-lock.yaml | */pnpm-lock.yaml | yarn.lock | */yarn.lock | go.sum | */go.sum | *.min.js | *.min.css | */node_modules/* | node_modules/* | */vendor/* | vendor/* | */dist/* | dist/* | *.snap) return 0 ;;
  esac
  return 1
}

is_noncode_path() {
  is_generated_path "$1" && return 0
  case "$1" in
    *.md | *.mdx | *.rst | LICENSE* | CHANGELOG* | changelog.d/* | docs/* | doc/* | */docs/* | openspec/* | *.svg | *.png | *.jpg | *.jpeg | *.gif | *.ico | *.webp | *.pdf) return 0 ;;
    tests/* | test/* | */tests/* | */test/* | __tests__/* | */__tests__/* | *_test.* | *.test.* | *.spec.* | *_spec.* | test_* | */test_* | spec/* | */spec/* | e2e/* | */e2e/* | */fixtures/* | fixtures/* | testdata/* | */testdata/*) return 0 ;;
  esac
  return 1
}

conf_rank() {
  case "$1" in
    high) echo 3 ;;
    medium) echo 2 ;;
    low) echo 1 ;;
    *) die "unknown confidence '$1'" 2 ;;
  esac
}

mine_default_ref() {
  local clone=$1 r
  for r in refs/remotes/origin/HEAD refs/remotes/origin/main refs/remotes/origin/master refs/heads/main refs/heads/master HEAD; do
    if git -C "$clone" rev-parse -q --verify "$r^{commit}" > /dev/null 2>&1; then
      if [ "$r" = refs/remotes/origin/HEAD ]; then git -C "$clone" symbolic-ref -q "$r" | sed 's#^refs/remotes/##'; else echo "${r#refs/heads/}"; fi
      return 0
    fi
  done
  return 1
}

mine_ensure_commit() {
  local clone=$1 sha=$2 pr=$3
  git -C "$clone" cat-file -e "$sha^{commit}" 2> /dev/null && return 0
  git -C "$clone" fetch -q --no-tags origin "refs/pull/$pr/head" 2> /dev/null || return 1
  git -C "$clone" cat-file -e "$sha^{commit}" 2> /dev/null
}

mine_code_lines() {
  local clone=$1 a=$2 b=$3 s d pth ns total=0
  ns=$(git -C "$clone" diff --numstat -w --ignore-blank-lines --no-renames "$a" "$b")
  while IFS=$'\t' read -r s d pth; do
    [ -n "$pth" ] && [ "$s" != "-" ] || continue
    is_noncode_path "$pth" || total=$((total + s + d))
  done <<< "$ns"
  echo "$total"
}

mine_gh_prs() {
  local slug=$1
  local args=(pr list -R "$slug" --state merged --limit 3000 --json "$MINE_PR_FIELDS")
  [ -n "$SINCE" ] && args+=(--search "merged:>=$SINCE")
  gh_cached "$(repo_key "$slug")/prs-merged-${SINCE:-all}" "$GH" "${args[@]}"
}

MINE_PR_TSV='
def stripped: sub("^(\\[[^\\]]*\\]\\s*)+"; "");
def is_fix:
  (.title | stripped | test("^(fix|hotfix|bugfix)([(:!\\s]|$)"; "i"))
  or (.title | test("\\[fix\\]"; "i"))
  or (.title | test("\\(fix-[0-9]+\\)(\\s*\\(#[0-9]+\\))?\\s*$"; "i"));
.[]
| select(.mergeCommit.oid != null and .mergedAt != null)
| [ .number,
    .mergeCommit.oid,
    (.mergedAt | fromdateiso8601),
    (if (.title | test("^Revert \""; "i")) then "revert" elif is_fix then "fix" else "other" end),
    (if ((.author.is_bot // false) or ((.author.login // "") | test("\\[bot\\]$|^app/"))) then 1 else 0 end),
    (.baseRefName // "main"),
    (.headRefOid // "-"),
    (.additions // 0),
    (.deletions // 0),
    ((.author.login // "") | if . == "" then "-" else . end),
    (.title | gsub("[\\t\\r\\n]"; " ")) ]
| @tsv'

mine_fragment_fix_shas() {
  local clone=$1 ref=$2
  git -C "$clone" log "$ref" --diff-filter=A --name-only --format='commit %H' -- changelog.d 2> /dev/null | awk '
    /^commit / { sha = $2; next }
    /^changelog\.d\/fix-[0-9]+\.md$/ { print sha }
  ' | sort -u
}

mine_revert_commit_shas() {
  local clone=$1 ref=$2
  git -C "$clone" log "$ref" -E --grep='^Revert "' --grep='^This reverts commit' --format=%H 2> /dev/null | sort -u
}

mine_blame_rows() {
  local clone=$1 msha=$2 out=$3 p a b kind nlines os oc ns nc tmp
  tmp="$out.tmp.$$"
  : > "$tmp"
  while IFS= read -r -d '' p; do
    is_noncode_path "$p" && continue
    git -C "$clone" cat-file -e "$msha^:$p" 2> /dev/null || continue
    nlines=$(git -C "$clone" show "$msha^:$p" | wc -l | tr -d ' ')
    while read -r os oc ns nc; do
      if [ "$oc" -gt 0 ]; then
        mine_blame_range "$clone" "$msha" "$p" deleted "$os" $((os + oc - 1)) >> "$tmp"
      else
        [ "$os" -ge 1 ] && [ "$os" -le "$nlines" ] && mine_blame_range "$clone" "$msha" "$p" inserted "$os" "$os" >> "$tmp"
        [ $((os + 1)) -le "$nlines" ] && mine_blame_range "$clone" "$msha" "$p" inserted $((os + 1)) $((os + 1)) >> "$tmp"
      fi
    done < <(git -C "$clone" diff -U0 -w --ignore-blank-lines --no-renames "$msha^" "$msha" -- "$p" | awk -f "$RE_DIR/lib/hunks.awk")
  done < <(git -C "$clone" diff --name-only --no-renames -z "$msha^" "$msha")
  mv "$tmp" "$out"
}

mine_blame_range() {
  git -C "$1" blame --line-porcelain -w -M -L "$5,$6" "$2^" -- "$3" | awk -v path="$3" -v kind="$4" -f "$RE_DIR/lib/blame.awk"
}

mine_strip_title() {
  printf '%s' "$1" | sed -E 's/^(\[[^]]*\][[:space:]]*)+//; s/^([Ff][Ii][Xx]|[Hh][Oo][Tt][Ff][Ii][Xx]|[Bb][Uu][Gg][Ff][Ii][Xx])(\([^)]*\))?!?:[[:space:]]*//; s/[[:space:]]*\(#[0-9]+\)$//'
}

mine_reason_from() {
  printf '%s\n' "$1" | awk '
    /^[[:space:]]*$/ { next }
    /^[[:space:]]*#/ { next }
    /^[[:space:]]*(Reverts|This reverts)/ { next }
    /^[[:space:]]*<(details|summary)/ { next }
    /^[[:space:]]*```/ { next }
    done { next }
    { sub(/^[[:space:]]*[-*][[:space:]]+/, ""); print; done = 1 }
  ' | cut -c1-300
}

mine_resolve_revert() {
  local clone=$1 slug=$2 body=$3 msg=$4 title=$5 shas=$6 ref n sha full
  ref=$(printf '%s\n' "$body" | grep -oE 'Reverts +([A-Za-z0-9._-]+/[A-Za-z0-9._-]+)?#[0-9]+' | head -1 || true)
  if [ -n "$ref" ]; then
    case "$ref" in
      *"/"*) [ "$(printf '%s' "${ref#Reverts }" | sed -E 's/ *#.*//' | tr '[:upper:]' '[:lower:]')" = "$(printf '%s' "$slug" | tr '[:upper:]' '[:lower:]')" ] || ref="" ;;
    esac
    n=$(printf '%s' "$ref" | grep -oE '#[0-9]+' | tr -d '#')
    [ -n "$n" ] && { echo "$n"; return 0; }
  fi
  sha=$(printf '%s\n' "$msg" | grep -oE 'This reverts commit [0-9a-f]{7,40}' | head -1 | awk '{print $4}' || true)
  if [ -n "$sha" ]; then
    full=$(git -C "$clone" rev-parse -q --verify "$sha^{commit}" 2> /dev/null || true)
    if [ -n "$full" ]; then
      n=$(awk -F'\t' -v s="$full" '$1 == s { print $2; exit }' "$shas")
      if [ -z "$n" ]; then
        n=$(git -C "$clone" log -1 --format=%s "$full" | grep -oE '\(#[0-9]+\)' | tail -1 | tr -d '(#)' || true)
      fi
      [ -n "$n" ] && { echo "$n"; return 0; }
    fi
  fi
  n=$(printf '%s\n' "$title" | grep -oE '\(#[0-9]+\)' | tail -1 | tr -d '(#)' || true)
  [ -n "$n" ] && { echo "$n"; return 0; }
  return 1
}

mine_note() { printf '%s\t%s\n' "$2" "$3" >> "$1/skips.tsv"; }

mine_remap() {
  local clone=$1 tm=$2 head=$3 base=$4 rows=$5 w=$6 op lines
  while IFS= read -r op; do
    lines=$(awk -F'\t' -v p="$op" '$6 == p { print $5 }' "$rows" | sort -n -u | tr '\n' ' ')
    git -C "$clone" diff -U0 --no-renames "$head" "$tm" -- "$op" | awk -f "$RE_DIR/lib/hunks.awk" > "$w/h-map.tmp"
    git -C "$clone" diff -U0 --no-renames "$base" "$head" -- "$op" | awk -f "$RE_DIR/lib/hunks.awk" > "$w/h-pr.tmp"
    awk -v q="$lines" -f "$RE_DIR/lib/linemap.awk" "$w/h-map.tmp" |
      awk '$4 != "none" { if ($4 == "exact") print $2, "exact"; else for (i = $2; i <= $3 && i < $2 + 40; i++) print i, "approx" }' |
      awk -f "$RE_DIR/lib/inhunks.awk" "$w/h-pr.tmp" - |
      sort -n -k1,1 | awk -f "$RE_DIR/lib/coalesce.awk" -v gap=3 |
      while read -r s e st; do jq -nc --arg p "$op" --argjson s "$s" --argjson e "$e" --arg st "$st" '{path: $p, start_line: $s, end_line: $e, approximate: ($st == "approx")}'; done
  done < <(awk -F'\t' '{ print $6 }' "$rows" | sort -u)
}

mine_pr_json() { jq -c --argjson n "$2" '.[] | select(.number == $n)' <<< "$1"; }

mine_repo() {
  local slug=$1 clone=$2 key w ref prs_json
  key=$(repo_key "$slug")
  w="$WORK/$key"
  mkdir -p "$w/fix" "$w/rows" "$w/out" "$RE_HOME/cache/blame/$key"
  : > "$w/skips.tsv"
  : > "$w/attr.tsv"
  : > "$w/touched.tsv"
  ref=$(mine_default_ref "$clone") || die "$slug: no default branch in $clone"
  if [ "$NO_FETCH" != 1 ]; then
    git -C "$clone" fetch -q --no-tags origin 2> /dev/null || log "$slug: warning: git fetch origin failed; using the clone as is"
  fi
  prs_json=$(mine_gh_prs "$slug")
  jq -r "$MINE_PR_TSV" <<< "$prs_json" > "$w/prs0.tsv"
  mine_fragment_fix_shas "$clone" "$ref" > "$w/fixfrag.txt" || true
  mine_revert_commit_shas "$clone" "$ref" > "$w/revertcommits.txt" || true
  awk -F'\t' -v OFS='\t' -v ff="$w/fixfrag.txt" -v rc="$w/revertcommits.txt" '
    BEGIN {
      while ((getline l < ff) > 0) f[l] = 1
      while ((getline l < rc) > 0) r[l] = 1
    }
    ($2 in r) { $4 = "revert" }
    $4 == "other" && ($2 in f) { $4 = "fix" }
    { print }' "$w/prs0.tsv" > "$w/prs.tsv"
  awk -F'\t' '{ print $2 "\t" $1 }' "$w/prs.tsv" > "$w/shas.tsv"

  local num msha mep kind isbot bref head adds dels author title
  while IFS=$'\t' read -r num msha mep kind isbot bref head adds dels author title; do
    case "$kind" in fix | revert) ;; *) continue ;; esac
    mine_change "$slug" "$clone" "$w" "$key" "$prs_json" "$num" "$msha" "$mep" "$kind" "$title"
  done < "$w/prs.tsv"

  mine_materialize "$slug" "$clone" "$w" "$key" "$prs_json"
  mine_pool "$slug" "$clone" "$w" "$key"
  mine_manifest "$slug" "$w" "$key"
}

mine_change() {
  local slug=$1 clone=$2 w=$3 key=$4 prs_json=$5 num=$6 msha=$7 mep=$8 kind=$9 title=${10}
  local parents words changed rows total target body msg top p cnt tm conf mep_p days desc stated reason excerpt
  words=$(git -C "$clone" rev-list --parents -n1 "$msha" 2> /dev/null) || { mine_note "$w" merge_commit_missing "$num"; return 0; }
  read -r -a parents <<< "$words"
  [ "${#parents[@]}" -eq 2 ] || { mine_note "$w" non_squash "$num"; return 0; }
  total=$(mine_code_lines "$clone" "$msha^" "$msha")
  if [ "$total" -gt $((MAX_FIX_LINES * 5)) ]; then mine_note "$w" change_too_large_unblamed "$num"; return 0; fi
  rows="$RE_HOME/cache/blame/$key/$msha.v1.tsv"
  [ -f "$rows" ] || mine_blame_rows "$clone" "$msha" "$rows"
  [ -s "$rows" ] || { mine_note "$w" no_source_locations "$num"; return 0; }

  body=$(mine_pr_json "$prs_json" "$num" | jq -r '.body // ""')
  msg=$(git -C "$clone" log -1 --format=%B "$msha")
  if [ "$kind" = revert ]; then
    target=$(mine_resolve_revert "$clone" "$slug" "$body" "$msg" "$title" "$w/shas.tsv") || { mine_note "$w" revert_target_unknown "$num"; return 0; }
    tm=$(awk -F'\t' -v n="$target" '$2 == n { print $1; exit }' "$w/shas.tsv")
    [ -n "$tm" ] || { mine_note "$w" revert_target_not_merged "$num"; return 0; }
    mep_p=$(awk -F'\t' -v n="$target" '$1 == n { print $3; exit }' "$w/prs.tsv")
    if [ "$target" = "$num" ] || [ "$mep_p" -ge "$mep" ]; then mine_note "$w" revert_target_invalid "$num"; return 0; fi
    p=$target
    printf '%s\n' "$p" >> "$w/touched.tsv"
    mine_record "$w" "$prs_json" "$clone" "$num" "$msha" "$mep" revert "$p" "$tm" "$rows" "$title" "$body" "$msg" "$total"
    return 0
  fi

  top=$(awk -F'\t' -v shas="$w/shas.tsv" 'BEGIN { while ((getline l < shas) > 0) { split(l, a, "\t"); m[a[1]] = a[2] } } $4 in m { c[m[$4]]++ } END { for (p in c) print p "\t" c[p] }' "$rows" | sort -t$'\t' -k2,2nr -k1,1nr)
  [ -n "$top" ] || { mine_note "$w" blamed_to_no_pr "$num"; return 0; }
  local max
  max=$(printf '%s\n' "$top" | head -1 | cut -f2)
  while IFS=$'\t' read -r p cnt; do
    [ "$p" = "$num" ] && continue
    mep_p=$(awk -F'\t' -v n="$p" '$1 == n { print $3; exit }' "$w/prs.tsv")
    [ "$mep_p" -lt "$mep" ] || continue
    days=$(((mep - mep_p) / 86400))
    [ "$days" -le "$MAX_DAYS" ] || continue
    [ "$(awk -F'\t' -v n="$p" '$1 == n { print $4; exit }' "$w/prs.tsv")" != revert ] || continue
    printf '%s\n' "$p" >> "$w/touched.tsv"
    [ "$total" -le "$MAX_FIX_LINES" ] || { mine_note "$w" fix_too_large "$num"; continue; }
    [ $((cnt * 100)) -ge $((max * SHARE)) ] || { mine_note "$w" below_attribution_share "$num"; continue; }
    tm=$(awk -F'\t' -v n="$p" '$2 == n { print $1; exit }' "$w/shas.tsv")
    mine_record "$w" "$prs_json" "$clone" "$num" "$msha" "$mep" fix "$p" "$tm" "$rows" "$title" "$body" "$msg" "$total"
  done <<< "$top"
}

mine_record() {
  local w=$1 prs_json=$2 clone=$3 num=$4 msha=$5 mep=$6 kind=$7 p=$8 tm=$9 rows=${10} title=${11} body=${12} msg=${13} total=${14}
  local prow mep_p days conf desc stated frag reason n_deleted nrows
  mep_p=$(awk -F'\t' -v n="$p" '$1 == n { print $3; exit }' "$w/prs.tsv")
  days=$(((mep - mep_p) / 86400))
  [ "$days" -le "$MAX_DAYS" ] || { mine_note "$w" outside_window "$num"; return 0; }
  awk -F'\t' -v s="$tm" '$4 == s' "$rows" > "$w/rows/${p}_$num.tsv"
  nrows=$(wc -l < "$w/rows/${p}_$num.tsv" | tr -d ' ')
  [ "$nrows" -gt 0 ] || { mine_note "$w" revert_no_blamed_lines "$num"; return 0; }
  n_deleted=$(awk -F'\t' '$2 == "deleted"' "$w/rows/${p}_$num.tsv" | wc -l | tr -d ' ')
  if [ "$kind" = revert ]; then
    conf=high
  elif [ "$n_deleted" -gt 0 ]; then
    conf=medium
  else
    conf=low
  fi
  if [ "$kind" = revert ]; then
    reason=$(mine_reason_from "$body")
    [ -n "$reason" ] || reason=$(mine_reason_from "$(printf '%s\n' "$msg" | sed '1d')")
    if [ "${#reason}" -ge 15 ]; then
      desc=$reason
      stated=true
    else
      desc="Reverted: $(awk -F'\t' -v n="$p" '$1 == n { print $11; exit }' "$w/prs.tsv")"
      stated=false
    fi
  else
    frag=$(git -C "$clone" diff --name-only --diff-filter=A "$msha^" "$msha" -- changelog.d | grep -E 'fix-[0-9]+\.md$' | head -1 || true)
    desc=""
    [ -n "$frag" ] && desc=$(git -C "$clone" show "$msha:$frag" | awk 'NF && !done { print; done = 1 }' | cut -c1-300)
    [ -n "$desc" ] || desc=$(mine_strip_title "$title")
    stated=true
  fi
  printf '%s\t%s\t%s\t%s\t%s\t%s\n' "$p" "$num" "$kind" "$conf" "$days" "$nrows" >> "$w/attr.tsv"
  jq -nc --arg d "$desc" --argjson s "$stated" --arg b "$(printf '%s' "$body" | tr '\n' ' ' | cut -c1-600)" --arg m "$msha" \
    '{description: $d, reason_stated: $s, fix_body_excerpt: $b, fix_merge_sha: $m}' > "$w/fix/$num.json"
}

mine_materialize() {
  local slug=$1 clone=$2 w=$3 key=$4 prs_json=$5 p
  local minrank
  minrank=$(conf_rank "$MIN_CONF")
  rm -rf "$w/out"
  mkdir -p "$w/out"
  for p in $(cut -f1 "$w/attr.tsv" | sort -n -u); do
    mine_case "$slug" "$clone" "$w" "$prs_json" "$p" "$minrank"
  done
}

mine_numstat_json() {
  local clone=$1 a=$2 b=$3
  git -C "$clone" diff --numstat --no-renames "$a" "$b" | awk -F'\t' '
    function gen(p) { return p ~ /(^|\/)(package-lock\.json|pnpm-lock\.yaml|yarn\.lock|go\.sum)$/ || p ~ /\.lock$/ || p ~ /\.min\.(js|css)$/ || p ~ /(^|\/)(node_modules|vendor|dist)\// }
    $1 != "-" && !gen($3) { a += $1; d += $2; f++ }
    END { printf "{\"additions\":%d,\"deletions\":%d,\"changed\":%d,\"files\":%d}\n", a, d, a + d, f }'
}

mine_case() {
  local slug=$1 clone=$2 w=$3 prs_json=$4 p=$5 minrank=$6
  local pj head tm base defects_file attr rank num kind conf days nrows locs defect fixj dx paths
  pj=$(mine_pr_json "$prs_json" "$p")
  [ -n "$pj" ] || return 0
  head=$(jq -r '.headRefOid' <<< "$pj")
  tm=$(awk -F'\t' -v n="$p" '$2 == n { print $1; exit }' "$w/shas.tsv")
  defects_file="$w/defects-$p.jsonl"
  : > "$defects_file"
  while IFS=$'\t' read -r _ num kind conf days nrows; do
    rank=$(conf_rank "$conf")
    [ "$rank" -ge "$minrank" ] || { mine_note "$w" below_min_confidence "$num"; continue; }
    if ! mine_ensure_commit "$clone" "$head" "$p"; then mine_note "$w" head_unavailable "$p"; continue; fi
    base=$(git -C "$clone" merge-base "$head" "$tm^" 2> /dev/null) || { mine_note "$w" base_unavailable "$p"; continue; }
    locs=$(mine_remap "$clone" "$tm" "$head" "$base" "$w/rows/${p}_$num.tsv" "$w" | jq -s -c '.')
    if [ "$locs" = "[]" ] || [ -z "$locs" ]; then mine_note "$w" outside_head_diff "$num"; continue; fi
    if [ "$(jq 'length' <<< "$locs")" -gt "$MAX_LOCATIONS" ]; then mine_note "$w" diffuse_defect "$num"; continue; fi
    fixj=$(cat "$w/fix/$num.json")
    paths=$(awk -F'\t' '{ print $1 }' "$w/rows/${p}_$num.tsv" | sort -u | sed -n '1,10p')
    dx=$(
      set --
      while IFS= read -r q; do set -- "$@" "$q"; done <<< "$paths"
      git -C "$clone" diff -U2 -w --no-renames "$(jq -r .fix_merge_sha <<< "$fixj")^" "$(jq -r .fix_merge_sha <<< "$fixj")" -- "$@" | sed -n '1,150p'
    )
    jq -nc --argjson fix "$fixj" --argjson locs "$locs" --arg kind "$kind" --arg conf "$conf" --argjson days "$days" \
      --argjson blamed "$nrows" --argjson fpr "$num" --arg dx "$dx" \
      '$fix + {fix_pr: $fpr, kind: $kind, confidence: $conf, days_to_fix: $days, blamed_lines: $blamed, locations: $locs, fix_diff_excerpt: $dx}' >> "$defects_file"
  done < <(awk -F'\t' -v p="$p" '$1 == p' "$w/attr.tsv" | sort -t$'\t' -k2,2n)
  [ -s "$defects_file" ] || return 0
  base=$(git -C "$clone" merge-base "$head" "$tm^")
  jq -S -n --arg slug "$slug" --arg clone "$clone" --argjson rank "$(stable_rank "$slug#$p")" --argjson pj "$pj" --arg base "$base" --arg tm "$tm" \
    --argjson size "$(mine_numstat_json "$clone" "$base" "$head")" --slurpfile defects "$defects_file" '
    {schema: 1, set: "recall", id: "\($slug)#\($pj.number)", repo: $slug, clone: $clone, rank: $rank, pr: $pj.number, url: $pj.url, title: $pj.title,
     author: ($pj.author.login // ""), author_is_bot: ($pj.author.is_bot // false),
     base_ref: $pj.baseRefName, base_sha: $base, head_sha: $pj.headRefOid, merge_sha: $tm, merged_at: $pj.mergedAt,
     size: $size, pr_body: ($pj.body // ""), defects: $defects}' > "$w/out/$p.json"
}

mine_pool() {
  local slug=$1 clone=$2 w=$3 key=$4 cutoff num msha mep kind isbot bref head adds dels author title words parents code_lines code_files adds_n dels_n pth numstat
  cutoff=$(($(now_epoch) - MIN_AGE_DAYS * 86400))
  : > "$w/pool.jsonl"
  while IFS=$'\t' read -r num msha mep kind isbot bref head adds dels author title; do
    [ "$kind" = revert ] && continue
    [ "$isbot" = 0 ] || continue
    [ "$mep" -le "$cutoff" ] || continue
    grep -qxF "$num" "$w/touched.tsv" && continue
    words=$(git -C "$clone" rev-list --parents -n1 "$msha" 2> /dev/null) || continue
    read -r -a parents <<< "$words"
    [ "${#parents[@]}" -eq 2 ] || continue
    numstat=$(git -C "$clone" diff --numstat --no-renames "$msha^" "$msha")
    code_lines=0 code_files=0
    while IFS=$'\t' read -r adds_n dels_n pth; do
      [ -n "$pth" ] && [ "$adds_n" != "-" ] || continue
      is_noncode_path "$pth" && continue
      code_lines=$((code_lines + adds_n + dels_n))
      code_files=$((code_files + 1))
    done <<< "$numstat"
    [ "$code_lines" -ge 10 ] && [ "$code_lines" -le 1500 ] && [ "$code_files" -ge 1 ] || continue
    jq -nc --arg slug "$slug" --arg clone "$clone" --arg prs "$RE_HOME/cache/gh/$key/prs-merged-${SINCE:-all}.json" --argjson pr "$num" --arg rank "$(stable_rank "$slug#$num")" --argjson changed "$code_lines" \
      '{repo: $slug, clone: $clone, prs: $prs, pr: $pr, rank: ($rank | tonumber), changed: $changed}' >> "$w/pool.jsonl"
  done < "$w/prs.tsv"
  mkdir -p "$RE_HOME/dataset/pool"
  jq -S -s 'sort_by(.rank, .pr)' "$w/pool.jsonl" | atomic_write "$RE_HOME/dataset/pool/$key.json"
}

mine_manifest() {
  local slug=$1 w=$2 key=$3 skips
  skips=$(cut -f1 "$w/skips.tsv" | sort | uniq -c | awk '{ printf "%s\t%s\n", $2, $1 }' | jq -R -s -c 'split("\n") | map(select(length > 0) | split("\t") | {(.[0]): (.[1] | tonumber)}) | add // {}')
  mkdir -p "$RE_HOME/dataset/manifest" "$RE_HOME/dataset/recall"
  rm -rf "$RE_HOME/dataset/recall/$key"
  mkdir -p "$RE_HOME/dataset/recall/$key"
  if ls "$w/out"/*.json > /dev/null 2>&1; then cp "$w/out"/*.json "$RE_HOME/dataset/recall/$key/"; fi
  local cases defects
  cases=$(find "$RE_HOME/dataset/recall/$key" -name '*.json' | wc -l | tr -d ' ')
  jq -S -n --arg slug "$slug" --argjson skips "$skips" --argjson cases "$cases" \
    --argjson merged "$(wc -l < "$w/prs.tsv" | tr -d ' ')" \
    --argjson fixes "$(awk -F'\t' '$4 == "fix"' "$w/prs.tsv" | wc -l | tr -d ' ')" \
    --argjson reverts "$(awk -F'\t' '$4 == "revert"' "$w/prs.tsv" | wc -l | tr -d ' ')" \
    --argjson pool "$(jq 'length' "$RE_HOME/dataset/pool/$key.json")" \
    --slurpfile cs <(if [ "$cases" -gt 0 ]; then cat "$RE_HOME/dataset/recall/$key"/*.json; else echo '{"defects":[]}'; fi) '
    {repo: $slug, merged_prs: $merged, fix_prs: $fixes, revert_prs: $reverts, recall_cases: $cases,
     recall_defects: ([$cs[] | .defects[]?] | length),
     by_kind: ([$cs[] | .defects[]?] | group_by(.kind) | map({key: .[0].kind, value: length}) | from_entries),
     by_confidence: ([$cs[] | .defects[]?] | group_by(.confidence) | map({key: .[0].confidence, value: length}) | from_entries),
     precision_pool: ($pool | if . == null then 0 else . end), skips: $skips}' | atomic_write "$RE_HOME/dataset/manifest/$key.json"
}

mine_select_precision() {
  local n=$1 count=0 line repo clone pr pj head tm base key out prs
  out="$RE_HOME/dataset/precision"
  rm -rf "$out"
  mkdir -p "$out"
  while IFS= read -r line; do
    [ "$count" -lt "$n" ] || break
    repo=$(jq -r .repo <<< "$line")
    clone=$(jq -r .clone <<< "$line")
    pr=$(jq -r .pr <<< "$line")
    prs=$(jq -r .prs <<< "$line")
    key=$(repo_key "$repo")
    pj=$(jq -c --argjson n "$pr" '.[] | select(.number == $n)' "$prs")
    [ -n "$pj" ] || { log "$repo#$pr: not in $prs, skipped"; continue; }
    head=$(jq -r '.headRefOid' <<< "$pj")
    tm=$(jq -r '.mergeCommit.oid' <<< "$pj")
    mine_ensure_commit "$clone" "$head" "$pr" || { log "$repo#$pr: head unavailable, trying the next candidate"; continue; }
    base=$(git -C "$clone" merge-base "$head" "$tm^") || continue
    jq -S -n --arg slug "$repo" --arg clone "$clone" --argjson rank "$(stable_rank "$repo#$pr")" --argjson pj "$pj" --arg base "$base" --arg tm "$tm" \
      --argjson size "$(mine_numstat_json "$clone" "$base" "$head")" '
      {schema: 1, set: "precision", id: "\($slug)#\($pj.number)", repo: $slug, clone: $clone, rank: $rank, pr: $pj.number, url: $pj.url, title: $pj.title,
       author: ($pj.author.login // ""), author_is_bot: ($pj.author.is_bot // false),
       base_ref: $pj.baseRefName, base_sha: $base, head_sha: $pj.headRefOid, merge_sha: $tm, merged_at: $pj.mergedAt,
       size: $size, pr_body: ($pj.body // ""), defects: []}' > "$out/${key}__$pr.json"
    count=$((count + 1))
  done < <(jq -s -c '[.[] | sort_by(.rank, .pr) | to_entries[] | {i: .key, c: .value}] | sort_by(.i, .c.rank) | .[].c' "$RE_HOME"/dataset/pool/*.json)
  log "precision set: $count of $n requested"
}

mine_read_repos() {
  local line slug path
  while IFS= read -r line; do
    line="${line%%#*}"
    line=$(printf '%s' "$line" | sed -E 's/^[[:space:]]+//; s/[[:space:]]+$//')
    [ -n "$line" ] || continue
    slug="${line%%=*}"
    path=""
    case "$line" in *=*) path="${line#*=}" ;; esac
    case "$slug" in */*) ;; *) die "malformed repo '$slug' (want owner/name)" 2 ;; esac
    printf '%s\t%s\n' "$slug" "$path"
  done
}

mine_main() {
  local repos="" repos_file="" i
  SINCE=""
  MAX_DAYS=90
  MAX_FIX_LINES=400
  MAX_LOCATIONS=12
  MIN_CONF=medium
  SHARE=50
  PRECISION_N=0
  MIN_AGE_DAYS=90
  JOBS=4
  NO_FETCH=0
  need_cmds git jq awk gh
  while [ $# -gt 0 ]; do
    case "$1" in
      -h | --help) mine_usage; return 0 ;;
      --repo) repos+="$2"$'\n'; shift ;;
      --repos-file) repos_file="$2"; shift ;;
      --since) SINCE="$2"; shift ;;
      --max-days) MAX_DAYS="$2"; shift ;;
      --max-fix-lines) MAX_FIX_LINES="$2"; shift ;;
      --max-locations) MAX_LOCATIONS="$2"; shift ;;
      --min-confidence) MIN_CONF="$2"; shift ;;
      --share) SHARE="$2"; shift ;;
      --precision) PRECISION_N="$2"; shift ;;
      --min-age-days) MIN_AGE_DAYS="$2"; shift ;;
      --jobs) JOBS="$2"; shift ;;
      --no-fetch) NO_FETCH=1 ;;
      *) die "unknown option '$1'" 2 ;;
    esac
    shift
  done
  for i in "$MAX_DAYS" "$MAX_FIX_LINES" "$MAX_LOCATIONS" "$SHARE" "$PRECISION_N" "$MIN_AGE_DAYS" "$JOBS"; do require_int "numeric option" "$i"; done
  conf_rank "$MIN_CONF" > /dev/null
  if [ -z "$repos" ] && [ -z "$repos_file" ]; then
    repos_file="${FLEET_FILE:-$HOME/.config/do-no-work/fleet.txt}"
  fi
  if [ -n "$repos_file" ]; then
    [ -f "$repos_file" ] || die "repos file not found: $repos_file" 2
    repos+=$(cat "$repos_file")$'\n'
  fi
  WORK=$(mktemp -d)
  trap 'rm -rf "$WORK"' EXIT
  export WORK SINCE MAX_DAYS MAX_FIX_LINES MAX_LOCATIONS MIN_CONF SHARE MIN_AGE_DAYS NO_FETCH

  local slug path clone pids="" running pid failed=0
  while IFS=$'\t' read -r slug path; do
    if [ -z "$path" ]; then
      clone=$(resolve_clone "$slug") || { log "$slug: no_clone (no directory under ${REVIEW_EVAL_CLONES:-~/Github} has this origin); skipped"; continue; }
    else
      clone=$path
    fi
    is_git_dir "$clone" || { log "$slug: no_clone ($clone is not a git checkout); skipped"; continue; }
    while [ "$(jobs -r | wc -l | tr -d ' ')" -ge "$JOBS" ]; do sleep 0.2; done
    (
      set -E
      trap 'echo "review-eval: failed at ${BASH_SOURCE[0]##*/}:$LINENO: $BASH_COMMAND" >&2' ERR
      mine_repo "$slug" "$clone"
    ) > "$WORK/$(repo_key "$slug").log" 2>&1 &
    pids+="$! $slug"$'\n'
    log "$slug: mining ($clone)"
  done < <(printf '%s' "$repos" | mine_read_repos)
  [ -n "$pids" ] || die "no repo could be mined (see the no_clone messages above)" 1
  local rc quota=0
  while read -r pid slug; do
    [ -n "$pid" ] || continue
    rc=0
    wait "$pid" || rc=$?
    if [ "$rc" != 0 ]; then
      failed=1
      [ "$rc" = 75 ] && quota=1
      log "$slug: failed"
    fi
    sed 's/^/    /' "$WORK/$(repo_key "$slug").log" >&2
  done <<< "$pids"
  if [ "$failed" != 0 ]; then
    [ "$quota" = 1 ] && return 75
    return 1
  fi
  if [ "$PRECISION_N" -gt 0 ]; then mine_select_precision "$PRECISION_N"; fi
  stats_main
}

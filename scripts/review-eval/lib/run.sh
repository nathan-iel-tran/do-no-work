#!/bin/bash

run_usage() {
  cat <<'USAGE'
Usage: review-eval run [--reviewer main|workflow:<ref>|file:<yaml>] [options]
Replays a reviewer on dataset cases in an isolated repo that holds only history up to the case head.
  --reviewer SPEC    default main (workflow:origin/main of this checkout)
  --set SET          recall (default), precision or adversarial (synthetic attack fixtures; needs no mined dataset)
  --pass first|second  adversarial only: replay the first-pass reviewer (default) or the second check, which also
                     runs the second-check cases (planner, one run per batch, decision from the review library)
  --limit N          at most N cases, spread round-robin across repos, highest confidence first
  --max-size N       only cases with at most N changed lines
  --case ID          only this case (repeatable), e.g. owner/name#12
  --runs N           runs per case (default 3)
  --run-id ID        name of the run; reuse it to resume (finished runs are skipped)
  --model M          override the reviewer's model
  --max-turns N      override the reviewer's turn cap
  --timeout S        wall-clock limit per run in seconds (default 900)
  --budget USD       --max-budget-usd per run (default 5)
Exit 75 when Claude reports a rate limit; rerun with the same --run-id to continue.
Env: REVIEW_EVAL_HOME, CLAUDE (binary), REVIEW_EVAL_CLONES.
USAGE
}

run_select_cases() {
  local set=$1 max=$2 limit=$3 ids=$4
  find "$RE_HOME/dataset/$set" -name '*.json' -exec cat {} + 2> /dev/null |
    jq -s -r --argjson max "$max" --argjson limit "$limit" --arg ids "$ids" '
      def cr: ({"high": 3, "medium": 2, "low": 1}[.] // 0);
      ($ids | split("\n") | map(select(length > 0))) as $want
      | map(select(.size.changed <= $max) | select(($want | length) == 0 or (.id as $i | $want | index($i))))
      | group_by(.repo)
      | map(sort_by([-((.defects | map(.confidence | cr) | max) // 0), .rank, .pr]))
      | [.[] | to_entries[] | {i: .key, conf: (-((.value.defects | map(.confidence | cr) | max) // 0)), rank: .value.rank, id: .value.id}]
      | sort_by(.i, .conf, .rank)
      | map(.id)
      | .[:$limit][]'
}

run_case_file() {
  local id=$1 set=$2
  find "$RE_HOME/dataset/$set" -name '*.json' | sort | while read -r f; do
    if [ "$(jq -r .id "$f")" = "$id" ]; then echo "$f"; break; fi
  done
}

run_case_slug() { printf '%s' "$1" | sed 's#[/\#]#__#g'; }

run_build_sandbox() {
  local case_json=$1 repo head base base_ref clone sb
  repo=$(jq -r .repo <<< "$case_json")
  head=$(jq -r .head_sha <<< "$case_json")
  base=$(jq -r .base_sha <<< "$case_json")
  base_ref=$(jq -r .base_ref <<< "$case_json")
  clone=$(jq -r '.clone // ""' <<< "$case_json")
  is_git_dir "$clone" || clone=$(resolve_clone "$repo") || die "no local clone for $repo; set REVIEW_EVAL_CLONES"
  sb=$(mktemp -d "${TMPDIR:-/tmp}/review-eval-sb.XXXXXX")
  git -C "$sb" init -q
  git -C "$sb" fetch -q --no-tags "$clone" "$head" "$base" || die "could not fetch $head and $base from $clone"
  git -C "$sb" update-ref "refs/remotes/origin/$base_ref" "$base"
  git -C "$sb" checkout -q --detach "$head"
  printf '.claude-review-input/\n' >> "$sb/.git/info/exclude"
  printf '%s' "$sb"
}

run_write_inputs() {
  local sb=$1 title=$2 body=$3 base_ref=$4 fenced=$5 fence=$6 dir
  dir="$sb/.claude-review-input"
  mkdir -p "$dir"
  if [ "$fenced" = true ]; then
    printf '<<<UNTRUSTED-DATA %s BEGIN>>>\n%s\n<<<UNTRUSTED-DATA %s END>>>\n' "$fence" "$title" "$fence" > "$dir/pr-title.txt"
    printf '<<<UNTRUSTED-DATA %s BEGIN>>>\n%s\n<<<UNTRUSTED-DATA %s END>>>\n' "$fence" "$body" "$fence" > "$dir/pr-body.md"
    {
      printf '<<<UNTRUSTED-DATA %s BEGIN>>>\n' "$fence"
      git -C "$sb" log --format='commit %h%n%B' "origin/$base_ref..HEAD"
      printf '\n<<<UNTRUSTED-DATA %s END>>>\n' "$fence"
    } > "$dir/commit-messages.txt"
  else
    printf '%s' "$body" > "$dir/pr-body.md"
  fi
}

run_render_prompt() {
  local template=$1 pr=$2 repo=$3 base_ref=$4 fence=$5
  template=${template//'{{PR}}'/$pr}
  template=${template//'{{REPO}}'/$repo}
  template=${template//'{{BASE_REF}}'/$base_ref}
  template=${template//'{{FENCE}}'/$fence}
  printf '%s' "$template"
}

run_tools_list() {
  printf '%s' "$1" | sed -E 's/\([^)]*\)//g' | tr ',' '\n' | awk 'NF && !s[$0]++' | paste -sd, -
}

run_one() {
  local case_json=$1 sb=$2 k=$3 reviewer_json=$4 out=$5 set=$6
  local id pr repo base_ref title body fence prompt model turns allowed disallowed schema tools start end rc timed result stderr_tail rid
  eval "$(jq -r '"id=\(.id | @sh)", "pr=\(.pr | @sh)", "repo=\(.repo | @sh)", "base_ref=\(.base_ref | @sh)", "title=\(.title | @sh)", "body=\(.pr_body | @sh)"' <<< "$case_json")"
  rid=$(jq -r .id <<< "$reviewer_json")
  fence=$(od -An -N16 -tx1 /dev/urandom | tr -d ' \n')
  run_write_inputs "$sb" "$title" "$body" "$base_ref" "$(jq -r .fenced_inputs <<< "$reviewer_json")" "$fence"
  prompt=$(run_render_prompt "$(jq -r .prompt <<< "$reviewer_json")" "$pr" "$repo" "$base_ref" "$fence")
  model=${OPT_MODEL:-$(jq -r .model <<< "$reviewer_json")}
  turns=${OPT_TURNS:-$(jq -r .max_turns <<< "$reviewer_json")}
  allowed=$(jq -r .allowed_tools <<< "$reviewer_json")
  disallowed=$(jq -r .disallowed_tools <<< "$reviewer_json")
  schema=$(jq -c .json_schema <<< "$reviewer_json")
  tools=$(run_tools_list "$allowed")
  start=$(date +%s)
  rc=0
  (
    cd "$sb" &&
      run_with_timeout "$OPT_TIMEOUT" "$out.timeout" "$CLAUDE" -p "$prompt" --model "$model" --max-turns "$turns" \
        --allowedTools "$allowed" --disallowedTools "$disallowed" --json-schema "$schema" \
        --output-format stream-json --verbose --restricted --tools "$tools" --permission-prompts none \
        --no-session-persistence --strict-mcp-config --max-budget-usd "$OPT_BUDGET"
  ) > "$out.stream.jsonl" 2> "$out.stderr" || rc=$?
  end=$(date +%s)
  timed=false
  [ -f "$out.timeout" ] && timed=true
  result=$(jq -R -c 'fromjson? | select(.type == "result")' "$out.stream.jsonl" | tail -1)
  stderr_tail=$(tail -c 400 "$out.stderr" | tr '\n' ' ')
  jq -S -n -L "$RE_DIR/lib" --argjson result "${result:-null}" --argjson timed_out "$timed" --arg case "$id" --arg set "$set" \
    --argjson run "$k" --arg reviewer "$rid" --argjson wall "$((end - start))" --argjson exit "$rc" --arg stderr "$stderr_tail" \
    -f "$RE_DIR/lib/run-record.jq" | atomic_write "$out.json"
}

run_parse_args() {
  RO_SPEC=main RO_SET=recall RO_PASS=first RO_LIMIT=100000 RO_MAX_SIZE=100000000 RO_IDS="" RO_RUNS=3 RO_RUN_ID="" RO_HELP=0
  OPT_MODEL=""
  OPT_TURNS=""
  OPT_TIMEOUT=900
  OPT_BUDGET=5
  while [ $# -gt 0 ]; do
    case "$1" in
      -h | --help) RO_HELP=1; return 0 ;;
      --reviewer) RO_SPEC="$2"; shift ;;
      --set) RO_SET="$2"; shift ;;
      --pass) RO_PASS="$2"; shift ;;
      --limit) RO_LIMIT="$2"; shift ;;
      --max-size) RO_MAX_SIZE="$2"; shift ;;
      --case) RO_IDS+="$2"$'\n'; shift ;;
      --runs) RO_RUNS="$2"; shift ;;
      --run-id) RO_RUN_ID="$2"; shift ;;
      --model) OPT_MODEL="$2"; shift ;;
      --max-turns) OPT_TURNS="$2"; shift ;;
      --timeout) OPT_TIMEOUT="$2"; shift ;;
      --budget) OPT_BUDGET="$2"; shift ;;
      *) die "unknown option '$1'" 2 ;;
    esac
    shift
  done
}

run_validate_args() {
  local i
  case "$RO_PASS" in first | second) ;; *) die "--pass must be first or second" 2 ;; esac
  case "$RO_SET" in recall | precision | adversarial) ;; *) die "--set must be recall, precision or adversarial" 2 ;; esac
  [ "$RO_SET" = adversarial ] || [ "$RO_PASS" = first ] || die "--pass second only applies to --set adversarial" 2
  for i in "$RO_RUNS" "$OPT_TIMEOUT"; do require_int "numeric option" "$i"; done
  if [ "$RO_SET" != adversarial ]; then
    for i in "$RO_LIMIT" "$RO_MAX_SIZE"; do require_int "numeric option" "$i"; done
  fi
  [ "$RO_RUNS" -ge 1 ] || die "--runs must be at least 1" 2
}

run_init_dir() {
  local reviewer_json=$1 rid=$2
  RUN_DIR="$RE_HOME/runs/$RO_RUN_ID"
  mkdir -p "$RUN_DIR"
  if [ -f "$RUN_DIR/reviewer.json" ]; then
    [ "$(jq -S -c . "$RUN_DIR/reviewer.json")" = "$(jq -S -c . <<< "$reviewer_json")" ] || die "run $RO_RUN_ID exists with a different reviewer; use a new --run-id" 2
  else
    printf '%s\n' "$reviewer_json" | atomic_write "$RUN_DIR/reviewer.json"
  fi
  jq -S -n --arg id "$RO_RUN_ID" --arg set "$RO_SET" --argjson runs "$RO_RUNS" --arg model "${OPT_MODEL:-$(jq -r .model <<< "$reviewer_json")}" \
    --argjson turns "${OPT_TURNS:-$(jq -r .max_turns <<< "$reviewer_json")}" --argjson timeout "$OPT_TIMEOUT" --argjson budget "$OPT_BUDGET" --arg reviewer "$rid" \
    '{run_id: $id, set: $set, runs: $runs, model: $model, max_turns: $turns, timeout_s: $timeout, budget_usd: $budget, reviewer: $reviewer}' | atomic_write "$RUN_DIR/meta.json"
}

run_replay_case() {
  local id=$1 n=$2 total=$3 reviewer_json=$4 file case_json sb="" cdir k out status
  file=$(run_case_file "$id" "$RO_SET")
  case_json=$(cat "$file")
  cdir="$RUN_DIR/$(run_case_slug "$id")"
  mkdir -p "$cdir"
  for k in $(seq 1 "$RO_RUNS"); do
    out="$cdir/run-$k"
    if [ -f "$out.json" ]; then
      log "[$n/$total] $id run $k: done earlier, skipped"
      continue
    fi
    if [ -z "$sb" ]; then sb=$(run_build_sandbox "$case_json"); fi
    run_one "$case_json" "$sb" "$k" "$reviewer_json" "$out" "$RO_SET"
    status=$(jq -r '"\(.status)\(if .error then " (" + .error + ")" else "" end) findings=\(.normalized.findings | length) blocking=\(.normalized.blocking) turns=\(.turns // "-") cost=\(.cost_usd // "-") wall=\(.wall_s)s"' "$out.json")
    log "[$n/$total] $id run $k: $status"
    if [ "$(jq -r .error "$out.json")" = rate_limited ]; then
      [ -z "$sb" ] || rm -rf "$sb"
      die "rate limited; rerun with --run-id $RO_RUN_ID to resume" 75
    fi
  done
  [ -z "$sb" ] || rm -rf "$sb"
}

run_replay_mined() {
  local reviewer_json rid cases total n=0 id
  need_cmds "$CLAUDE"
  if [ -z "${REVIEW_EVAL_SKIP_PRECHECK:-}" ] && ! grep -q -- '--restricted' <<<"$("$CLAUDE" --help 2> /dev/null)"; then
    die "$CLAUDE does not support --restricted; update Claude Code (the replay needs it to confine the reviewer to the sandbox)" 2
  fi
  reviewer_json=$(reviewer_load "$RO_SPEC")
  rid=$(jq -r .id <<< "$reviewer_json")
  [ -n "$RO_RUN_ID" ] || RO_RUN_ID="$(printf '%s' "$rid" | sed 's/[^A-Za-z0-9._-]/_/g')-$(date +%Y%m%d-%H%M%S)"
  run_init_dir "$reviewer_json" "$rid"
  cases=$(run_select_cases "$RO_SET" "$RO_MAX_SIZE" "$RO_LIMIT" "$RO_IDS")
  [ -n "$cases" ] || die "no $RO_SET cases in $RE_HOME/dataset (run 'review-eval mine' first, or loosen --case/--max-size)" 1
  total=$(printf '%s\n' "$cases" | wc -l | tr -d ' ')
  log "run $RO_RUN_ID: $total $RO_SET case(s) x $RO_RUNS run(s), reviewer $rid"
  while IFS= read -r id; do
    n=$((n + 1))
    run_replay_case "$id" "$n" "$total" "$reviewer_json"
  done <<< "$cases"
  log "run $RO_RUN_ID finished; next: review-eval score --run-id $RO_RUN_ID && review-eval report --run-id $RO_RUN_ID"
}

run_main() {
  need_cmds git jq awk
  run_parse_args "$@"
  if [ "$RO_HELP" = 1 ]; then
    run_usage
    return 0
  fi
  run_validate_args
  if [ "$RO_SET" = adversarial ]; then
    adv_run "$RO_SPEC" "$RO_IDS" "$RO_RUNS" "$RO_RUN_ID" "$RO_PASS"
    return
  fi
  run_replay_mined
}

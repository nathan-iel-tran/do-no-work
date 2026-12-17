#!/bin/bash

CR_LIB_DIR="${CR_LIB_DIR:-$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)}"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/ledger.sh"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/findings.sh"
# shellcheck source=/dev/null
. "$CR_LIB_DIR/second-plan.sh"

second_empty_plan() {
  jq -n -c --arg mode "$1" '{schema: 1, head_sha: "", mode: $mode, model: "", first_model: "", first_pass: {reasons: [], vouched: []}, targets: [], chunks: [], batches: []}'
}

second_plan_check() {
  jq -c --arg sha "$2" '
    def ids: type == "array" and all(.[]; type == "string" and test("^c[0-9]+$"));
    def bad_chunk: ((.id | type) != "string") or (.id | test("^c[0-9]+$") | not) or ((.path | type) != "string");
    def bad_batch: ((.id | type) != "string") or (.id | test("^b[0-9]+$") | not) or ((.chunks | ids) | not);
    if type != "object" then error("plan is not a JSON object")
    elif .schema != 1 then error("unsupported plan schema")
    elif .head_sha != $sha then error("plan is for another head commit")
    elif (.mode | IN("shadow", "enforce")) | not then error("plan mode is not shadow or enforce")
    elif ((.model | type) != "string") or (.model | test("^[A-Za-z0-9._-]+$") | not) then error("plan model is not a plain model id")
    elif (.first_model | type) != "string" then error("plan has no first model")
    elif ((.targets | type) != "array") or ((.chunks | type) != "array") or ((.batches | type) != "array") then error("plan has no targets, chunks or batches")
    elif any(.targets[]; ((.path | type) != "string") or ((.reasons | type) != "array")) then error("plan holds a malformed target")
    elif any(.chunks[]; bad_chunk) then error("plan holds a malformed chunk")
    elif any(.batches[]; bad_batch) then error("plan holds a malformed batch")
    elif (.first_pass.vouched | type) != "array" then error("plan has no first-pass vouched list")
    else . end' "$1" 2>&1
}

second_batch_path() { printf '%s/claude-review-second-batch-%s-%s' "$1" "$2" "$3"; }

second_batch_list() {
  jq -r '"\(.head_sha) \(.batches[].id)"' "$1"
}

second_merge_facts() {
  local plan="$1" dir="$2" sha id facts all=""
  while read -r sha id; do
    facts=$(exec_facts_load "$(second_batch_path "$dir" "$sha" "$id")/execution-facts.json")
    all="${all}${facts}"$'\n'
  done < <(second_batch_list "$plan")
  printf '%s' "$all" | jq -s -c '
    def merge_entries: reduce .[] as $e ({}; reduce ($e | to_entries[]) as $kv (.; .[$kv.key] = ((.[$kv.key] // []) + $kv.value)));
    def states: map(.state);
    {state: (if length == 0 or (states | index("missing")) != null then "missing"
             elif (states | index("unparseable")) != null then "unparseable"
             elif (states | index("unfinished")) != null then "unfinished"
             else "ok" end),
     reads: (map(.reads) | add // []),
     greps: (map(.greps) | add // [] | unique),
     shown: (map(.shown) | merge_entries | map_values(unique)),
     headers: (map(.headers) | add // [] | unique)}'
}

second_findings_problem() {
  jq -n -c --arg p "$1" '{summary: "", findings: [], problems: ($p | split("\n") | map(select(length > 0)))}'
}

second_batch_findings() {
  local out="$1/structured-output.json" id="$2" problems
  if [ ! -s "$out" ]; then
    second_findings_problem "batch $id output missing or empty"
    return 0
  fi
  if ! jq -e . "$out" > /dev/null 2>&1; then
    second_findings_problem "batch $id output is not valid JSON"
    return 0
  fi
  problems=$(findings_validate "$out" | sed "s/^/batch $id malformed output: /")
  if [ -n "$problems" ]; then
    second_findings_problem "$problems"
    return 0
  fi
  jq -c '{summary, findings, problems: []}' "$out"
}

second_merge_findings() {
  local plan="$1" dir="$2" sha id all=""
  while read -r sha id; do
    all="${all}$(second_batch_findings "$(second_batch_path "$dir" "$sha" "$id")" "$id")"$'\n'
  done < <(second_batch_list "$plan")
  printf '%s' "$all" | jq -s -c '
    {summary: (map(.summary) | map(select(length > 0)) | join("\n")),
     findings: (map(.findings) | add // []),
     problems: (map(.problems) | add // [])}'
}

second_floor_paths() {
  jq -c '[.[] | select(.human_floor != false) | .path]' "$1"
}

second_target_files() {
  jq -c --slurpfile plan "$1" '
    . as $files
    | ($plan[0].targets | map(.path)) as $want
    | ($files | map(.path)) as $have
    | if all($want[]; . as $p | $have | index($p)) | not
      then error("a plan target is not a changed file")
      else [$files[] | select(.path as $p | $want | index($p)) | . + {skip_reason: null}] end' "$2"
}

second_ledger_extend() {
  jq -c --slurpfile plan "$1" --slurpfile floor "$2" --argjson ready "$3" --arg digest "$4" '
    $plan[0] as $p
    | . as $l
    | . + {
        pipeline_version: "second-check",
        second_check: {
          mode: $p.mode, model: $p.model, first_model: $p.first_model, plan_digest: $digest,
          batches: ($p.batches | length), chunks: ($p.chunks | length),
          targets: [$p.targets[] | . as $t
                    | {path, reasons,
                       status: (([$l.files[] | select(.path == $t.path) | .status] | first) // "unseen"),
                       chunk_ids: [$p.chunks[] | select(.path == $t.path) | .id]}],
          vouched: $p.first_pass.vouched, floor_paths: $floor[0], audit_ready: $ready, dm: "not_needed"
        }
      }'
}

second_outcome() {
  jq -c -f "$CR_LIB_DIR/second-outcome.jq"
}

second_render() {
  jq -r -L "$CR_LIB_DIR" --arg view "$1" -f "$CR_LIB_DIR/render-second.jq"
}

second_audit_line() {
  jq -c --arg ts "$1" --arg url "$2" '
    .second_check as $s
    | {ts: $ts, repo, pr, head_sha, mode: $s.mode, decision: .outcome.decision, model: $s.model, first_model: $s.first_model,
       files_read: [$s.targets[] | select(.status == "read" or .status == "diff_seen") | .path],
       chunks: $s.chunks, batches: $s.batches, plan_digest: $s.plan_digest, run_url: $url, dm: $s.dm}
    + (if $s.note then {note: $s.note} else {} end)'
}

second_dm_text() {
  jq -r -L "$CR_LIB_DIR" --arg url "$1" '
    include "redact";
    .second_check as $s
    | [$s.targets[] | select(.status == "read" or .status == "diff_seen") | .path] as $read
    | (if $s.mode == "shadow" then "[shadow] claude-review second check would approve" else "claude-review second check applied REVIEWED to" end) as $head
    | "\($head) \(.repo)#\(.pr) at \(.head_sha[0:7]) with \($s.model): read \($read | length) file(s) in \($s.chunks) chunk(s): "
      + ($read[:10] | map(redact) | join(", "))
      + (if ($read | length) > 10 then " and \(($read | length) - 10) more" else "" end)
      + ". " + $url
    | gsub("[`\\x00-\\x1f\\x7f]"; "")
    | .[0:1800]'
}

second_send_dm() {
  local text="$1" tmp rc=0
  tmp=$(mktemp -d "${RUNNER_TEMP:-${TMPDIR:-/tmp}}/claude-review-notify.XXXXXX") || return 1
  if ! (umask 077 && printf 'DISCORD_BOT_TOKEN=%q\nDISCORD_OWNER_ID=%q\n' "$DM_BOT" "$DM_OWNER" > "$tmp/env"); then
    rm -rf "$tmp"
    return 1
  fi
  chmod 600 "$tmp/env"
  CLAUDE_NOTIFY_ENV="$tmp/env" CLAUDE_NOTIFY_STATE="$tmp/state" "$NOTIFY" --message "$text" > /dev/null 2>&1 || rc=$?
  rm -rf "$tmp"
  return "$rc"
}

#!/bin/bash
# shellcheck disable=SC2016 # jq programs: the dollar variables belong to jq
# shellcheck disable=SC2034,SC2153 # sourced by team-dispatch, which owns STATE and FAIL_REASON

recovery_engine_sha() {
  local file="${XDG_STATE_HOME:-$HOME/.local/state}/do-no-work/applied" sha
  [ -r "$file" ] || return 0
  sha="$(head -n 1 "$file")" || return 1
  case "$sha" in *[!0-9a-f]*) sha="" ;; esac
  printf '%s\n' "$sha"
}

recovery_cost_of() {
  local log="$1" started="$2" seg_start
  if [ -r "$log" ]; then
    seg_start="$(awk '/^== [^ ]+ start/ { t = $2 } END { print t }' "$log")" || return 1
  else
    seg_start=""
  fi
  if [ -z "$seg_start" ] || [[ "$seg_start" < "$started" ]]; then
    echo "0 0 0"
    return 0
  fi
  awk '/^== [^ ]+ start/ { buf = ""; next } { buf = buf $0 "\n" } END { printf "%s", buf }' "$log" |
    jq -cR 'fromjson? | select(type == "object" and has("total_cost_usd"))' |
    jq -rs 'last // {} | [.total_cost_usd // 0, .num_turns // 0, .duration_ms // 0] as $v
      | if all($v[]; type == "number" and . >= 0) then $v | join(" ")
        else error("total_cost_usd, num_turns and duration_ms are not a non-negative number") end' || {
    err "$log: the result line carries a cost field that is not a non-negative number"
    return 1
  }
}

recovery_attempt() {
  local key="$1" file="$RUNS/$1.json" run fresh cost turns millis
  [ -f "$file" ] || return 0
  jq -e '.attempt_open == true' "$file" >/dev/null || return 0
  run="$(jq -r '.runs // 0' "$file")" || return 1
  fresh="$(jq -r --argjson r "$run" '((.attempts // []) | any(.run == $r)) | not' "$file")" || return 1
  cost="$(recovery_cost_of "$RUNS/$key.log" "$(jq -r '.started // ""' "$file")")" || return 1
  read -r cost turns millis <<<"$cost"
  team_record "$key" '.attempt_open = false | .attempts = (((.attempts // []) | map(select(.run != $run)))
      + [{run: $run, status: (.status // ""), reason: ((.reason // "")[0:300]), engine_sha: (.engine_sha // ""),
          started: (.started // ""), ended: (.ended // ""), cost_usd: $c, turns: $t, duration_ms: $d}])' \
    --argjson run "$run" --argjson c "$cost" --argjson t "$turns" --argjson d "$millis" || return 1
  [ "$fresh" = true ] || return 0
  jq -nc --arg day "$(team_today)" --arg key "$key" --argjson run "$run" --argjson c "$cost" --argjson t "$turns" --argjson d "$millis" \
    --arg status "$(jq -r '.status // ""' "$file")" --arg sha "$(jq -r '.engine_sha // ""' "$file")" \
    '{day: $day, key: $key, run: $run, status: $status, cost_usd: $c, turns: $t, duration_ms: $d, engine_sha: $sha}' >>"$STATE/ledger.ndjson"
}

recovery_budget_ok() {
  local cap day spent=0
  cap="$(team_cfg .daily_budget_usd)" || return 1
  jq -ne --argjson c "$cap" '$c > 0' >/dev/null || return 0
  day="$(team_today)" || return 1
  if [ -f "$STATE/ledger.ndjson" ]; then
    spent="$(jq -s --arg d "$day" '[.[] | select(.day == $d) | .cost_usd] | add // 0 | (. * 10000 | round) / 10000' "$STATE/ledger.ndjson")" || {
      err "cannot read the cost ledger"
      return 1
    }
  fi
  jq -ne --argjson s "$spent" --argjson c "$cap" '$c > 0 and $s >= $c' >/dev/null || return 0
  team_log "daily budget reached: $spent of $cap USD on $day, no new claims"
  return 1
}

recovery_write_lessons() {
  local io="$1" repo="$2" dir="$SCRATCH/lessons"
  mkdir -p "$dir" || { FAIL_REASON="cannot create the lessons directory"; return 1; }
  chief_src_lessons "$repo" "$dir" || { FAIL_REASON="cannot select the lessons"; return 1; }
  fence_into "$dir/lessons.txt" "$io/lessons.md" lessons
}

recovery_requeue_list() {
  [ -d "$RUNS" ] || return 0
  find "$RUNS" -maxdepth 1 -name '*.json' -exec cat {} + |
    jq -rs --arg cur "$1" --arg r "$ONCE_REPO" --arg n "$ONCE_N" '
      map(select(.status == "failed" and (.engine_sha // "") != "" and .engine_sha != $cur
          and ((.requeues // []) | length) < 2 and ((.requeues // []) | all(.sha != $cur))
          and ($r == "" or .repo == $r) and ($n == "" or (.issue | tostring) == $n)))
      | .[] | [.repo, (.issue | tostring), (.ended // "")] | @tsv'
}

recovery_person_spoke() {
  local repo="$1" n="$2" ended="$3" actors
  if ! gh_run api "repos/$repo/issues/$n/comments" --paginate; then
    err "$repo#$n: cannot read the issue comments: $GH_ERR"
    return 2
  fi
  actors="$(team_cfg '.label_actors | map(ascii_downcase) | tojson')" || return 2
  jq -s -e --arg ended "$ended" --argjson actors "$actors" '
    [.[][]? | select(.created_at >= $ended and ((.user.login // "" | ascii_downcase) as $l | $actors | index($l) != null)
      and ((.body // "") | startswith("Team dispatcher: run ") | not))] | length > 0' <<<"$GH_OUT" >/dev/null
}

recovery_resolve_login() {
  RECOVERY_LOGIN=""
  if ! gh_run api user; then
    err "cannot read the dispatcher's gh login, so no failed run is requeued: $GH_ERR"
    return 1
  fi
  RECOVERY_LOGIN="$(jq -er '.login | select(type == "string" and length > 0)' <<<"$GH_OUT")" || {
    err "the gh login answer has no login, so no failed run is requeued"
    return 1
  }
}

recovery_dispatcher_trusted() {
  local actors
  actors="$(team_cfg '.label_actors | map(ascii_downcase) | tojson')" || return 1
  jq -ne --arg l "$RECOVERY_LOGIN" --argjson a "$actors" '$a | index($l | ascii_downcase) != null' >/dev/null
}

recovery_requeue_one() {
  local repo="$1" n="$2" ended="$3" cur="$4" key rc=0
  repo_gate "$repo" || return 0
  if ! gh_run issue view "$n" -R "$repo" --json state,labels; then
    err "$repo#$n: cannot read the issue for a requeue: $GH_ERR"
    return 0
  fi
  jq -e '.state == "OPEN" and ([.labels[].name] | (index("needs-human") != null and index("ready") == null and index("claimed:eng") == null))' <<<"$GH_OUT" >/dev/null || return 0
  recovery_person_spoke "$repo" "$n" "$ended" || rc=$?
  case "$rc" in
    0) skip "$repo#$n: not requeued, a person commented after the failure"; return 0 ;;
    1) ;;
    *) return 0 ;;
  esac
  recovery_dispatcher_trusted || {
    err "$repo#$n: not requeued, the dispatcher's gh login \"$(clean "$RECOVERY_LOGIN" 60)\" is not in label_actors, so the claim would reject its ready label"
    return 1
  }
  key="$(team_key "$repo" "$n")" || return 0
  check_stored_text "$repo" "$n" "$key" requeue || return 0
  if [ -n "$STORED_REASON" ]; then
    skip "$repo#$n: not requeued, $STORED_REASON"
    return 0
  fi
  team_record "$key" '.requeues = ((.requeues // []) + [{sha: $s, at: $a}])' --arg s "$cur" --arg a "$(now)" || {
    err "$key: cannot record the requeue"
    return 0
  }
  ensure_label "$repo" ready || true
  if ! gh_run issue edit "$n" -R "$repo" --add-label ready --remove-label needs-human; then
    err "$repo#$n: cannot requeue: $GH_ERR"
    return 0
  fi
  team_log "$repo#$n: requeued, the engine changed to $cur since the failure"
}

recovery_requeue_pass() {
  local cur repo n ended
  [ "$DRY" -eq 0 ] || return 0
  cur="$(recovery_engine_sha)" || { err "cannot read the applied engine sha"; return 0; }
  [ -n "$cur" ] || return 0
  recovery_requeue_list "$cur" >"$SCRATCH/requeue.tsv" || { err "cannot list the failed runs"; return 0; }
  [ -s "$SCRATCH/requeue.tsv" ] || return 0
  recovery_resolve_login || return 0
  while IFS=$'\t' read -r repo n ended; do
    recovery_requeue_one "$repo" "$n" "$ended" "$cur" || continue
  done <"$SCRATCH/requeue.tsv"
}

recovery_reopened_after() {
  local repo="$1" n="$2" merged="$3" rc=0
  gh_run api "repos/$repo/issues/$n/events" --paginate || return 2
  jq -s -e --arg m "$merged" '[.[][]? | select((.event == "reopened" or (.event == "labeled" and .label.name == "ready")) and .created_at >= $m)]
    | length == 0' <<<"$GH_OUT" >/dev/null || rc=$?
  case "$rc" in
    0) return 0 ;;
    1) return 1 ;;
    *)
      GH_ERR="cannot parse the events"
      return 2
      ;;
  esac
}

recovery_finalize_done() {
  local key="$1" repo="$2" url n state created merged purl issue_created issue_state pr_json
  url="$(jq -r '(.pr // "") | if type == "string" then . else "" end' "$(io_dir "$key")/result.json")"
  if ! pr_url_ok "$repo" "$url"; then
    conclude "$key" failed "pr url is not a pull request of $repo"
    return
  fi
  n="$(rec_get "$key" '.issue')" || return 1
  if ! gh_run pr view "$url" --json state,createdAt,mergedAt,url,closingIssuesReferences; then
    conclude "$key" failed "cannot read PR: $(clean "$GH_ERR" 200)"
    return
  fi
  pr_json="$GH_OUT"
  IFS=$'\t' read -r state created purl <<<"$(jq -r '[.state // "", .createdAt // "", .url // ""] | @tsv' <<<"$GH_OUT")"
  merged="$(jq -r '.mergedAt // ""' <<<"$GH_OUT")"
  if [ "$state" != MERGED ]; then
    conclude "$key" failed "the PR is not merged (state ${state:-unknown})"
    return
  fi
  if ! pr_url_ok "$repo" "$purl"; then
    conclude "$key" failed "pr url is not a pull request of $repo"
    return
  fi
  if [ -z "$merged" ]; then
    conclude "$key" failed "the PR has no merge time"
    return
  fi
  if ! gh_run issue view "$n" -R "$repo" --json createdAt,state; then
    conclude "$key" failed "cannot read the issue: $(clean "$GH_ERR" 200)"
    return
  fi
  IFS=$'\t' read -r issue_created issue_state <<<"$(jq -r '[.createdAt // "", .state // ""] | @tsv' <<<"$GH_OUT")"
  if [ -z "$created" ] || [ -z "$issue_created" ] || ! [[ "$created" > "$issue_created" ]]; then
    conclude "$key" failed "the PR was created before the issue"
    return
  fi
  if ! jq -e --arg want "https://github.com/$repo/issues/$n" \
    '[(.closingIssuesReferences // [])[] | (.url // "") | ascii_downcase] | index($want | ascii_downcase) != null' <<<"$pr_json" >/dev/null; then
    conclude "$key" failed "the PR does not close this issue"
    return
  fi
  if [ "$issue_state" = OPEN ]; then
    recovery_reopened_after "$repo" "$n" "$merged"
    case "$?" in
      0) ;;
      1)
        conclude "$key" failed "the issue was reopened or labelled ready after the PR was merged, so a person must look"
        return
        ;;
      *)
        conclude "$key" failed "cannot read the issue events: $(clean "$GH_ERR" 200)"
        return
        ;;
    esac
  fi
  if ! gh_run issue comment "$n" -R "$repo" --body "Team dispatcher: run done: $url is merged and closes this issue, so there is nothing left to do."; then
    conclude "$key" failed "cannot comment: $(clean "$GH_ERR" 200)"
    return
  fi
  if [ "$issue_state" = OPEN ] && ! gh_run issue close "$n" -R "$repo" --reason completed; then
    conclude "$key" failed "cannot close the issue: $(clean "$GH_ERR" 200)"
    return
  fi
  gh_run issue edit "$n" -R "$repo" --remove-label claimed:eng || err "$repo#$n: cannot drop claimed:eng: $GH_ERR"
  conclude "$key" "done" "" "$url"
}

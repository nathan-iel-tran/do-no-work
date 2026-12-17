#!/bin/bash

REVIEWER_WORKFLOW_PATH=".github/workflows/claude-review.yml"
REVIEWER_POLICY_PATH="scripts/claude-review-lib/default-policy.json"

reviewer_usage() {
  cat <<'USAGE'
Usage: review-eval reviewer <main|workflow:<git-ref>|file:<path>> [--pass first|second]
Prints the reviewer snapshot (prompt template, model, tools, schema) of a claude-review workflow as JSON.
main is workflow:origin/main of this checkout. The prompt keeps {{PR}}, {{REPO}}, {{BASE_REF}} and {{FENCE}}.
--pass first (default) reads the claude-code-action step with id claude, --pass second the one with id second-claude.
The second pass takes its model from second_check.model in scripts/claude-review-lib/default-policy.json at the same
git ref (the checkout's working tree for file:) and keeps {{MAX_TURNS}} and {{RUNNER_TEMP}} for the replay to fill.
USAGE
}

reviewer_expand() {
  local text=$1 turns=$2 model=$3 pass=${4:-first} second_model=${5:-}
  text=$(printf '%s\n' "$text" | sed -E 's/\$\{\{[[:space:]]*([^}]*[^}[:space:]])[[:space:]]*\}\}/{{EXPR:\1}}/g')
  text=${text//'{{EXPR:github.event.pull_request.number}}'/'{{PR}}'}
  text=${text//'{{EXPR:github.repository}}'/'{{REPO}}'}
  text=${text//'{{EXPR:github.base_ref}}'/'{{BASE_REF}}'}
  text=${text//'{{EXPR:github.event.pull_request.head.sha}}'/'{{HEAD_SHA}}'}
  text=${text//'{{EXPR:steps.inputs.outputs.fence}}'/'{{FENCE}}'}
  text=${text//'{{EXPR:inputs.model}}'/$model}
  text=${text//'{{EXPR:inputs.max-turns}}'/$turns}
  if [ "$pass" = second ]; then
    text=${text//'{{EXPR:needs.review.outputs.second_model}}'/$second_model}
    text=${text//'{{EXPR:matrix.batch.max_turns}}'/'{{MAX_TURNS}}'}
    text=${text//'{{EXPR:runner.temp}}'/'{{RUNNER_TEMP}}'}
  fi
  local left
  left=$(printf '%s' "$text" | grep -oE '\{\{EXPR:[^}]*\}\}' | head -1 || true)
  [ -z "$left" ] || die "unsupported expression in the workflow: \${{ ${left#\{\{EXPR:} " 2
  printf '%s' "$text"
}

reviewer_flag() {
  printf '%s\n' "$1" | sed -n -E "s/^$2[[:space:]]+//p" | awk '!done { print; done = 1 }' | sed -E 's/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'"'"'(.*)'"'"'$/\1/'
}

reviewer_step_id() {
  case "$1" in
    first) printf 'claude' ;;
    second) printf 'second-claude' ;;
    *) die "unknown pass '$1': expected first or second" 2 ;;
  esac
}

reviewer_second_model() {
  local commit=$1 label=$2 policy model
  if [ -n "$commit" ]; then
    policy=$(git -C "$RE_DIR" show "$commit:$REVIEWER_POLICY_PATH") || die "$label has no $REVIEWER_POLICY_PATH" 2
  else
    [ -f "$RE_DIR/../../$REVIEWER_POLICY_PATH" ] || die "the checkout this tool runs from has no $REVIEWER_POLICY_PATH" 2
    policy=$(cat "$RE_DIR/../../$REVIEWER_POLICY_PATH")
  fi
  model=$(printf '%s' "$policy" | jq -r '.second_check.model | strings' 2> /dev/null) || die "$REVIEWER_POLICY_PATH of $label is not readable JSON with an object second_check" 2
  [ -n "$model" ] || die "no second_check.model in $REVIEWER_POLICY_PATH of $label" 2
  case "$model" in
    *[!A-Za-z0-9._-]*) die "second_check.model '$model' in $REVIEWER_POLICY_PATH of $label may only use A-Za-z0-9._-" 2 ;;
  esac
  printf '%s' "$model"
}

reviewer_load() {
  local spec=$1 pass=${2:-first} step_id yaml label ref commit blob src second_model=""
  step_id=$(reviewer_step_id "$pass")
  case "$spec" in
    main) spec="workflow:origin/main" ;;
  esac
  case "$spec" in
    workflow:*)
      ref="${spec#workflow:}"
      commit=$(git -C "$RE_DIR" rev-parse -q --verify "$ref^{commit}") || die "unknown git ref '$ref'" 2
      yaml=$(git -C "$RE_DIR" show "$commit:$REVIEWER_WORKFLOW_PATH") || die "$ref has no $REVIEWER_WORKFLOW_PATH" 2
      blob=$(git -C "$RE_DIR" rev-parse "$commit:$REVIEWER_WORKFLOW_PATH")
      label="$ref"
      ;;
    file:*)
      src="${spec#file:}"
      [ -f "$src" ] || die "no such workflow file: $src" 2
      yaml=$(cat "$src")
      blob=$(git hash-object "$src")
      commit=""
      label=$(basename "$src")
      ;;
    *) die "reviewer spec must be main, workflow:<git-ref> or file:<path>, got '$spec'" 2 ;;
  esac

  local model turns prompt args allowed disallowed schema_raw fenced settings permission_mode setting_sources step_env sanitize
  [ -n "$(printf '%s\n' "$yaml" | awk -v id="$step_id" -v key=uses -f "$RE_DIR/lib/extract-scalar.awk")" ] ||
    die "no claude-code-action step with id '$step_id' in $label (--pass $pass)" 2
  [ "$pass" = first ] || second_model=$(reviewer_second_model "$commit" "$label")
  model=$(printf '%s\n' "$yaml" | awk -v name=model -f "$RE_DIR/lib/input-default.awk")
  turns=$(printf '%s\n' "$yaml" | awk -v name=max-turns -f "$RE_DIR/lib/input-default.awk")
  prompt=$(printf '%s\n' "$yaml" | awk -v id="$step_id" -v key=prompt -f "$RE_DIR/lib/extract-block.awk")
  args=$(printf '%s\n' "$yaml" | awk -v id="$step_id" -v key=claude_args -f "$RE_DIR/lib/extract-block.awk")
  [ -n "$prompt" ] || die "no prompt block in the claude-code-action step '$step_id' of $label" 2
  [ -n "$args" ] || die "no claude_args block in the claude-code-action step '$step_id' of $label" 2
  prompt=$(reviewer_expand "$prompt" "${turns:-20}" "${model:-claude-sonnet-5-5}" "$pass" "$second_model")
  args=$(reviewer_expand "$args" "${turns:-20}" "${model:-claude-sonnet-5-5}" "$pass" "$second_model")
  allowed=$(reviewer_flag "$args" '--allowedTools')
  disallowed=$(reviewer_flag "$args" '--disallowedTools')
  schema_raw=$(reviewer_flag "$args" '--json-schema')
  [ -n "$schema_raw" ] || die "no --json-schema in claude_args of $label" 2
  printf '%s' "$schema_raw" | jq -e 'type == "object"' > /dev/null 2>&1 || die "the --json-schema of $label is not a JSON object" 2
  model=$(reviewer_flag "$args" '--model')
  turns=$(reviewer_flag "$args" '--max-turns')
  [ -n "$model" ] && [ -n "$turns" ] || die "claude_args of $label need --model and --max-turns" 2
  case "$turns" in
    '' | *[!0-9]*) [ "$turns" = '{{MAX_TURNS}}' ] || die "--max-turns of the step '$step_id' in $label must be a number, got '$turns'" 2 ;;
  esac
  settings=$(printf '%s\n' "$yaml" | awk -v id="$step_id" -v key=settings -f "$RE_DIR/lib/extract-scalar.awk")
  permission_mode=$(reviewer_flag "$args" '--permission-mode')
  setting_sources=$(reviewer_flag "$args" '--setting-sources')
  step_env=$(printf '%s\n' "$yaml" | awk -v id="$step_id" -f "$RE_DIR/lib/step-env.awk")
  step_env=$(reviewer_expand "$step_env" "$turns" "$model" "$pass" "$second_model")
  sanitize=$(printf '%s\n' "$yaml" | awk -v id="$step_id" -f "$RE_DIR/lib/step-run.awk")
  fenced=false
  case "$prompt" in *UNTRUSTED-DATA*) fenced=true ;; esac
  jq -S -n --arg source "$spec" --arg label "$label" --arg pass "$pass" --arg commit "$commit" --arg blob "$blob" --arg prompt "$prompt" \
    --arg model "$model" --arg turns "$turns" --arg allowed "$allowed" --arg disallowed "$disallowed" \
    --arg schema "$schema_raw" --argjson fenced "$fenced" --arg settings "$settings" --arg permission_mode "$permission_mode" \
    --arg setting_sources "$setting_sources" --arg step_env "$step_env" --arg sanitize "$sanitize" \
    '{source: $source, pass: $pass, id: (($label + (if $pass == "second" then ".second" else "" end)) | gsub("[^A-Za-z0-9._-]"; "_")) + "@" + $blob[0:7], ref_commit: $commit, workflow_blob: $blob,
      prompt: $prompt, model: $model, max_turns: (if $turns == "{{MAX_TURNS}}" then $turns else ($turns | tonumber) end), allowed_tools: $allowed, disallowed_tools: $disallowed,
      json_schema: ($schema | fromjson), fenced_inputs: $fenced,
      settings: $settings, permission_mode: $permission_mode, setting_sources: $setting_sources,
      step_env: ($step_env | split("\n") | map(select(length > 0) | capture("^(?<k>[^=]+)=(?<v>.*)$") | {(.k): .v}) | add // {}),
      sanitize_script: $sanitize}'
}

reviewer_main() {
  need_cmds git jq awk
  local spec="" pass=first
  while [ $# -gt 0 ]; do
    case "$1" in
      -h | --help) reviewer_usage; return 0 ;;
      --pass)
        [ $# -ge 2 ] || die "--pass needs first or second" 2
        pass=$2
        shift
        ;;
      "") die "empty reviewer spec" 2 ;;
      *)
        [ -z "$spec" ] || die "one reviewer spec only, got '$spec' and '$1'" 2
        spec=$1
        ;;
    esac
    shift
  done
  [ -n "$spec" ] || { reviewer_usage >&2; return 2; }
  reviewer_load "$spec" "$pass"
}

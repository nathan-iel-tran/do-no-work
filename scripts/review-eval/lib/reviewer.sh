#!/bin/bash

REVIEWER_WORKFLOW_PATH=".github/workflows/claude-review.yml"

reviewer_usage() {
  cat <<'USAGE'
Usage: review-eval reviewer <main|workflow:<git-ref>|file:<path>>
Prints the reviewer snapshot (prompt template, model, tools, schema) of a claude-review workflow as JSON.
main is workflow:origin/main of this checkout. The prompt keeps {{PR}}, {{REPO}}, {{BASE_REF}} and {{FENCE}}.
USAGE
}

reviewer_expand() {
  local text=$1 turns=$2 model=$3
  text=$(printf '%s\n' "$text" | sed -E 's/\$\{\{[[:space:]]*([^}]*[^}[:space:]])[[:space:]]*\}\}/{{EXPR:\1}}/g')
  text=${text//'{{EXPR:github.event.pull_request.number}}'/'{{PR}}'}
  text=${text//'{{EXPR:github.repository}}'/'{{REPO}}'}
  text=${text//'{{EXPR:github.base_ref}}'/'{{BASE_REF}}'}
  text=${text//'{{EXPR:github.event.pull_request.head.sha}}'/'{{HEAD_SHA}}'}
  text=${text//'{{EXPR:steps.inputs.outputs.fence}}'/'{{FENCE}}'}
  text=${text//'{{EXPR:inputs.model}}'/$model}
  text=${text//'{{EXPR:inputs.max-turns}}'/$turns}
  local left
  left=$(printf '%s' "$text" | grep -oE '\{\{EXPR:[^}]*\}\}' | head -1 || true)
  [ -z "$left" ] || die "unsupported expression in the workflow: \${{ ${left#\{\{EXPR:} " 2
  printf '%s' "$text"
}

reviewer_flag() {
  printf '%s\n' "$1" | sed -n -E "s/^$2[[:space:]]+//p" | awk '!done { print; done = 1 }' | sed -E 's/[[:space:]]+$//; s/^"(.*)"$/\1/; s/^'"'"'(.*)'"'"'$/\1/'
}

reviewer_load() {
  local spec=$1 yaml label ref commit blob src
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
  model=$(printf '%s\n' "$yaml" | awk -v name=model -f "$RE_DIR/lib/input-default.awk")
  turns=$(printf '%s\n' "$yaml" | awk -v name=max-turns -f "$RE_DIR/lib/input-default.awk")
  prompt=$(printf '%s\n' "$yaml" | awk -v key=prompt -f "$RE_DIR/lib/extract-block.awk")
  args=$(printf '%s\n' "$yaml" | awk -v key=claude_args -f "$RE_DIR/lib/extract-block.awk")
  [ -n "$prompt" ] || die "no prompt block in the claude-code-action step of $label" 2
  [ -n "$args" ] || die "no claude_args block in the claude-code-action step of $label" 2
  prompt=$(reviewer_expand "$prompt" "${turns:-20}" "${model:-claude-sonnet-5-5}")
  args=$(reviewer_expand "$args" "${turns:-20}" "${model:-claude-sonnet-5-5}")
  allowed=$(reviewer_flag "$args" '--allowedTools')
  disallowed=$(reviewer_flag "$args" '--disallowedTools')
  schema_raw=$(reviewer_flag "$args" '--json-schema')
  [ -n "$schema_raw" ] || die "no --json-schema in claude_args of $label" 2
  printf '%s' "$schema_raw" | jq -e 'type == "object"' > /dev/null 2>&1 || die "the --json-schema of $label is not a JSON object" 2
  model=$(reviewer_flag "$args" '--model')
  turns=$(reviewer_flag "$args" '--max-turns')
  [ -n "$model" ] && [ -n "$turns" ] || die "claude_args of $label need --model and --max-turns" 2
  settings=$(printf '%s\n' "$yaml" | awk -v key=settings -f "$RE_DIR/lib/extract-scalar.awk")
  permission_mode=$(reviewer_flag "$args" '--permission-mode')
  setting_sources=$(reviewer_flag "$args" '--setting-sources')
  step_env=$(printf '%s\n' "$yaml" | awk -f "$RE_DIR/lib/step-env.awk")
  step_env=$(reviewer_expand "$step_env" "$turns" "$model")
  sanitize=$(printf '%s\n' "$yaml" | awk -f "$RE_DIR/lib/step-run.awk")
  fenced=false
  case "$prompt" in *UNTRUSTED-DATA*) fenced=true ;; esac
  jq -S -n --arg source "$spec" --arg label "$label" --arg commit "$commit" --arg blob "$blob" --arg prompt "$prompt" \
    --arg model "$model" --argjson turns "$turns" --arg allowed "$allowed" --arg disallowed "$disallowed" \
    --arg schema "$schema_raw" --argjson fenced "$fenced" --arg settings "$settings" --arg permission_mode "$permission_mode" \
    --arg setting_sources "$setting_sources" --arg step_env "$step_env" --arg sanitize "$sanitize" \
    '{source: $source, id: ($label | gsub("[^A-Za-z0-9._-]"; "_")) + "@" + $blob[0:7], ref_commit: $commit, workflow_blob: $blob,
      prompt: $prompt, model: $model, max_turns: $turns, allowed_tools: $allowed, disallowed_tools: $disallowed,
      json_schema: ($schema | fromjson), fenced_inputs: $fenced,
      settings: $settings, permission_mode: $permission_mode, setting_sources: $setting_sources,
      step_env: ($step_env | split("\n") | map(select(length > 0) | capture("^(?<k>[^=]+)=(?<v>.*)$") | {(.k): .v}) | add // {}),
      sanitize_script: $sanitize}'
}

reviewer_main() {
  need_cmds git jq awk
  case "${1:-}" in
    "" ) reviewer_usage >&2; return 2 ;;
    -h | --help) reviewer_usage; return 0 ;;
  esac
  reviewer_load "$1"
}

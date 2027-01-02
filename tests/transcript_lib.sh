#!/bin/bash

tr_deliver() {
  local projects="$1" id="$2" file="$3" dir t
  [[ "$id" =~ ^[A-Za-z0-9_-]{6,64}$ ]] || return 0
  dir="$projects/-proj/sess/subagents"
  t="toolu_$RANDOM$RANDOM"
  mkdir -p "$dir"
  if [ ! -e "$dir/agent-$id.meta.json" ]; then
    printf '{"agentType":"reviewer","model":"claude-opus-5-5","finished":true}\n' >"$dir/agent-$id.meta.json"
    jq -cn '{type:"user",message:{role:"user",content:"review"}}' >"$dir/agent-$id.jsonl"
  fi
  jq -cn --arg t "$t" --rawfile x "$file" \
    '{type:"assistant",message:{model:"claude-opus-5-5",content:[{type:"tool_use",id:$t,name:"SubagentHandback",input:{message:$x}}]}}' >>"$dir/agent-$id.jsonl"
  jq -cn --arg t "$t" \
    '{type:"user",message:{role:"user",content:[{type:"tool_result",tool_use_id:$t,content:[{type:"text",text:"{\"success\":true}"}]}]}}' >>"$dir/agent-$id.jsonl"
}

tr_deliver_args() {
  local projects="$1" id="${!#}" a
  shift
  for a in "$@"; do
    [ -f "$a" ] && tr_deliver "$projects" "$id" "$a"
  done
  return 0
}

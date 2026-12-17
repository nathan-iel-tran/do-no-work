#!/bin/bash

cr_exec() {
  jq -n --arg ws "$2" --argjson reads "$3" --arg diff "$4" --arg sub "${5:-success}" --arg cmd "${6:-.claude-review-tools/scripts/claude-review-show.sh diff}" '
    def use($id; $name; $input): {type: "assistant", message: {content: [{type: "tool_use", id: $id, name: $name, input: $input}]}};
    def res($id; $text): {type: "user", message: {content: [{type: "tool_result", tool_use_id: $id, content: $text}]}};
    def read_input: if type == "string" then {file_path: ($ws + "/" + .)} else {file_path: ($ws + "/" + .path)} + del(.path) end;
    [{type: "system", subtype: "init", cwd: $ws}]
    + [$reads | to_entries[] | use("r\(.key)"; "Read"; (.value | read_input)), res("r\(.key)"; "file text")]
    + (if $diff == "" then [] else [use("d1"; "Bash"; {command: $cmd}), res("d1"; $diff)] end)
    + [{type: "result", subtype: $sub, is_error: ($sub != "success")}]
  ' > "$1"
}

cr_exec_calls() {
  jq -n --arg ws "$2" --argjson calls "$3" --arg sub "${4:-success}" '
    [{type: "system", subtype: "init", cwd: $ws}]
    + [$calls | to_entries[] | .key as $k | .value as $c
       | ({type: "assistant", message: {content: [{type: "tool_use", id: "b\($k)", name: "Bash", input: {command: $c.command}}]}},
          {type: "user", message: {content: [{type: "tool_result", tool_use_id: "b\($k)", content: $c.text, is_error: ($c.error // false)}]}})]
    + [{type: "result", subtype: $sub, is_error: ($sub != "success")}]
  ' > "$1"
}

cr_header() { printf 'diff --git a/%s b/%s\nindex 111..222 100644\n--- a/%s\n+++ b/%s\n@@ -1 +1 @@\n-old\n+new\n' "$1" "$1" "$1" "$1"; }

cr_repo() {
  mkdir -p "$1"
  (
    cd "$1" || exit 1
    git init -q -b main .
    git config user.email t@example.invalid
    git config user.name t
    mkdir -p src/auth docs .github secure
    seq 1 10 | sed 's/^/line /' > src/app.ts
    seq 1 10 | sed 's/^/line /' > src/util.ts
    echo "guide" > docs/guide.md
    echo "{}" > package-lock.json
    echo "login" > src/auth/login.ts
    mkdir -p legacy
    seq 1 10 | sed 's/^/old /' > legacy/old.ts
    echo 'legacy/** -diff' > .gitattributes
    printf '{"max_changed_lines": 20, "t2": ["secure/**"]}' > .github/review-policy.json
    git add .
    git commit -qm base
  )
}

cr_branch() {
  local dir="$1" br="$2" f
  shift 2
  (
    cd "$dir" || exit 1
    git checkout -q -B "$br" main
    for f in "$@"; do
      mkdir -p "$(dirname "$f")"
      echo "changed on $br" >> "$f"
    done
    git add -A
    git commit -qm "$br"
    git checkout -q main
  )
}

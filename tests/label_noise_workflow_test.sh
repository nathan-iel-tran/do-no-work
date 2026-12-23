#!/bin/bash
set -uo pipefail

cd "$(dirname "$0")/.." || exit 1
failures=0

ok() {
  if "${@:2}"; then
    echo "ok   - $1"
  else
    echo "FAIL - $1"
    failures=$((failures + 1))
  fi
}

EVAL_PY='
import json, re, sys

class S(str):
    def __eq__(self, o): return str.lower(self) == str.lower(str(o))
    def __ne__(self, o): return not self.__eq__(o)
    __hash__ = str.__hash__

class Ctx:
    def __init__(self, d): self._d = d
    def __getattr__(self, k):
        v = self._d.get(k, {})
        return Ctx(v) if isinstance(v, dict) else S(v)

def contains(hay, needle):
    return any(S(x) == needle for x in hay)

text, action, label, number = sys.argv[1:5]
event = {"action": action, "pull_request": {"number": number}}
if label:
    event["label"] = {"name": label}
env = {"github": Ctx({"event": event}), "contains": contains,
       "fromJSON": lambda s: json.loads(s), "__builtins__": {}}

def run(expr):
    expr = re.sub(r"\x27([^\x27]*)\x27", lambda m: "S(%r)" % m.group(1), expr)
    expr = re.sub(r"!(?!=)", " not ", expr).replace("&&", " and ").replace("||", " or ")
    env["S"] = S
    out = eval(expr, env)
    return str(out) if out != "" else ""

print(re.sub(r"\$\{\{\s*(.*?)\s*\}\}", lambda m: run(m.group(1)), text))
'

job_if() { awk '/^  [a-z-]+:$/ { on = 1 } on && /^    if: / { sub(/^    if: /, ""); print; exit }' "$1"; }
group_of() { sed -n 's/^  group: //p' "$1" | head -1; }
eval_at() { python3 -I -c "$EVAL_PY" "$1" "$2" "$3" 7; }
runs() { [ "$(eval_at "$1" "$2" "$3" 2>/dev/null)" = "True" ]; }
skips() { [ "$(eval_at "$1" "$2" "$3" 2>/dev/null)" = "False" ]; }

check_workflow() {
  local wf="$1" override="$2" name="$3" cond label action
  cond="$(job_if "$wf")"
  ok "$name: the job has an if condition" test -n "$cond"
  for action in labeled unlabeled; do
    for label in REVIEWED needs-human ready claimed:eng ""; do
      ok "$name: $action '$label' skips the job" skips "$cond" "$action" "$label"
    done
    ok "$name: $action $override runs the job" runs "$cond" "$action" "$override"
  done
  ok "$name: the override label matches in any case" runs "$cond" labeled "$(tr "[:lower:]" "[:upper:]" <<< "$override")"
  for action in opened synchronize reopened edited; do
    ok "$name: $action runs the job" runs "$cond" "$action" ""
  done
}

echo "-- pr-size"
check_workflow .github/workflows/pr-size.yml large-pr pr-size

echo "-- comment-check"
check_workflow .github/workflows/comment-check.yml comments-ok comment-check

echo "-- pr-size concurrency"
GROUP="$(group_of .github/workflows/pr-size.yml)"
ok "the group is set" test -n "$GROUP"
sync_group="$(eval_at "$GROUP" synchronize "")"
ok "a non-override label event is in a different group from a push" test "$(eval_at "$GROUP" labeled REVIEWED)" != "$sync_group"
ok "an unlabel of a non-override label is in a different group from a push" test "$(eval_at "$GROUP" unlabeled needs-human)" != "$sync_group"
ok "the override label shares the push group" test "$(eval_at "$GROUP" labeled large-pr)" = "$sync_group"
ok "the group is per PR" test "$(python3 -I -c "$EVAL_PY" "$GROUP" synchronize "" 8)" != "$sync_group"

echo "-- review.yml"
ok "review.yml does not trigger on label events" test -z "$(grep -E '^    types:.*labeled' .github/workflows/review.yml)"

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all label noise workflow checks passed"

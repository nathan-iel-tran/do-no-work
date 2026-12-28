#!/bin/bash
. "$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)/stub_lib.sh"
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

first_job() { awk '/^jobs:/ { on = 1; next } on && /^  [a-z][a-z-]*:$/ { sub(/^  /, ""); sub(/:$/, ""); print; exit }' "$1"; }
uses_of() { sed -n 's/^    uses: //p' "$1" | head -1; }

real_check_name() {
  local wf="$1" caller uses called
  caller="$(first_job "$wf")"
  uses="$(uses_of "$wf")"
  case "$uses" in
    ./*) called="$(first_job "${uses#./}")" ;;
    "") printf '%s' "$caller"; return ;;
    *) called="check" ;;
  esac
  printf '%s / %s' "$caller" "$called"
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
mkdir -p "$TMP/bin"
stub_install "$TMP/bin" gh <<'FAKE'
#!/bin/bash
case "$1 $2" in
  "pr view") cat "$FAKE_ROLLUP" ;;
  *) exit 1 ;;
esac
FAKE

gate_decision() {
  local real="$1" skipped="$2"
  jq -nc --arg real "$real" --arg skipped "$skipped" '{labels: [{name: "REVIEWED"}], headRefOid: "0000000000000000000000000000000000000000", statusCheckRollup: [
    {name: $real, conclusion: "FAILURE", status: "COMPLETED", startedAt: "2026-12-23T09:12:26Z", workflowName: "w", detailsUrl: "https://github.com/o/r/actions/runs/1/job/1"},
    {name: $skipped, conclusion: "SKIPPED", status: "COMPLETED", startedAt: "2026-12-23T09:24:33Z", workflowName: "w", detailsUrl: "https://github.com/o/r/actions/runs/2/job/2"}]}' > "$TMP/rollup.json"
  jq -nc '{tool_input: {command: "gh pr merge 5 -R o/r"}, cwd: "/tmp"}' |
    PATH="$TMP/bin:$PATH" FAKE_ROLLUP="$TMP/rollup.json" CLAUDE_GUARD_LOG=/dev/null bash claude/hooks/gate-self-merge.sh |
    jq -r '.hookSpecificOutput.permissionDecision // "none"'
}

echo "-- a skipped label event cannot replace a failing result"
for wf in pr-size comment-check; do
  file=".github/workflows/$wf.yml"
  real="$(real_check_name "$file")"
  skipped="$(first_job "$file")"
  ok "$wf: the real check ($real) is not named like the skippable job ($skipped)" test "$real" != "$skipped"
  ok "$wf: a failing $real followed by a skipped $skipped still blocks the merge gate" test "$(gate_decision "$real" "$skipped")" = ask
done

echo "-- review.yml"
ok "review.yml does not trigger on label events" test -z "$(grep -E '^    types:.*labeled' .github/workflows/review.yml)"

if [ "$failures" -ne 0 ]; then
  echo "$failures check(s) failed"
  exit 1
fi
echo "all label noise workflow checks passed"

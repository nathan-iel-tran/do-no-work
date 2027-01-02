#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
SCRIPT="$REPO/bin/pstack-budget-statusline"
fail=0
tmp="$(mktemp -d)"
trap 'rm -rf "$tmp"' EXIT
export HOME="$tmp/home"
mkdir -p "$HOME"
export PSTACK_RULE="$tmp/rules/pstack-models.md"

check() {
  if [ "$2" = "$3" ]; then echo "ok   $1"; else echo "FAIL $1 (got '$2', want '$3')"; fail=1; fi
}

expected() {
  printf '%s\n' \
    '# pstack model configuration. Written by pstack-budget-statusline from plan usage; hand edits are overwritten.' \
    '# `inherit-parent` or `auto` as a value: the role runs on the parent chat model (omit Agent `model`). Alias entries in a panel list still count toward its fan-out.' \
    '# defaults: 2' \
    "# budget: $4" \
    "feature, refactoring: sonnet $1" \
    "bug-fix: sonnet $1" \
    "perf-issue: sonnet $1" \
    "hillclimb: sonnet $1" \
    "judgment and prose: opus $1" \
    "arena runners: opus $2, inherit-parent" \
    "arena cross-judge pool: opus $2, inherit-parent" \
    "swarm workers: sonnet $2" \
    "interrogate reviewers: opus $2, inherit-parent"
}

render() { printf '%s' "$1" | "$SCRIPT"; }

rule_is() {
  expected "$3" "$4" "$5" "$6" > "$tmp/want"
  if cmp -s "$tmp/want" "$PSTACK_RULE"; then echo "ok   $1"; else echo "FAIL $1 (rule bytes differ)"; fail=1; fi
}

reset() { rm -rf "$tmp/rules"; }

reset
check "large line" "$(render '{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":10},"seven_day":{"used_percentage":20}}}')" "Opus | 5h 10% | 7d 20% | pstack large"
rule_is "large rule bytes" large xhigh high medium "large (xhigh)"

reset
check "medium line, higher of two wins" "$(render '{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":10},"seven_day":{"used_percentage":50}}}')" "Opus | 5h 10% | 7d 50% | pstack medium"
rule_is "medium rule bytes" medium high medium low "medium (high)"

reset
check "small line" "$(render '{"model":{"display_name":"Opus"},"rate_limits":{"five_hour":{"used_percentage":80},"seven_day":{"used_percentage":5}}}')" "Opus | 5h 80% | 7d 5% | pstack small"
rule_is "small rule bytes" small medium low low "small (medium)"

reset
check "fractions floored, 49.9 is large" "$(render '{"model":{"display_name":"M"},"rate_limits":{"five_hour":{"used_percentage":49.9},"seven_day":{"used_percentage":0.5}}}')" "M | 5h 49% | 7d 0% | pstack large"
check "fractions floored, 79.9 is medium" "$(render '{"model":{"display_name":"M"},"rate_limits":{"five_hour":{"used_percentage":79.9},"seven_day":{"used_percentage":1}}}')" "M | 5h 79% | 7d 1% | pstack medium"

check "only five_hour" "$(render '{"model":{"display_name":"M"},"rate_limits":{"five_hour":{"used_percentage":60}}}')" "M | 5h 60% | 7d ?% | pstack medium"
check "only seven_day" "$(render '{"model":{"display_name":"M"},"rate_limits":{"seven_day":{"used_percentage":85}}}')" "M | 5h ?% | 7d 85% | pstack small"

reset
check "no usage" "$(render '{"model":{"display_name":"M"}}')" "M | usage n/a"
check "no usage writes no rule" "$([ -e "$PSTACK_RULE" ] && echo exists || echo absent)" "absent"
check "empty rate_limits" "$(render '{"model":{"display_name":"M"},"rate_limits":{}}')" "M | usage n/a"

check "missing model" "$(render '{"rate_limits":{"five_hour":{"used_percentage":1}}}')" "? | 5h 1% | 7d ?% | pstack large"
check "multi-line model name" "$(render '{"model":{"display_name":"A\nb[$(touch '"$tmp"'/pwned)]"},"rate_limits":{"five_hour":{"used_percentage":10}}}')" "$(printf 'A\nb[$(touch %s/pwned)] | 5h 10%% | 7d ?%% | pstack large' "$tmp")"
check "model name injection not run" "$([ -e "$tmp/pwned" ] && echo ran || echo clean)" "clean"
check "empty stdin" "$(render '')" " | usage n/a"
check "missing model, no usage" "$(render '{}')" "? | usage n/a"

reset
render '{"rate_limits":{"five_hour":{"used_percentage":1}}}' > /dev/null
before="$(ls -i "$PSTACK_RULE")"
render '{"rate_limits":{"five_hour":{"used_percentage":2}}}' > /dev/null
check "matching rule left untouched" "$(ls -i "$PSTACK_RULE")" "$before"

printf 'hand edited\n' > "$PSTACK_RULE"
render '{"rate_limits":{"five_hour":{"used_percentage":1}}}' > /dev/null
rule_is "hand-edited rule overwritten" large xhigh high medium "large (xhigh)"
check "no temp files left" "$(ls "$tmp/rules" | wc -l | tr -d ' ')" "1"

render '{"rate_limits":{"five_hour":{"used_percentage":90}}}' > /dev/null
rule_is "tier change rewrites rule" small medium low low "small (medium)"

for pct in 0 49 50 79 80 100; do
  reset
  render "{\"rate_limits\":{\"five_hour\":{\"used_percentage\":$pct}}}" > /dev/null
  check "no fable seat at $pct%" "$(grep -ci fable "$PSTACK_RULE" || true)" "0"
  widest=$(awk -F: '/^[a-z].*:/ { n = split($2, a, ","); if (n > m) m = n } END { print m }' "$PSTACK_RULE")
  check "defaults header matches widest panel at $pct%" "$(sed -n 's/^# defaults: //p' "$PSTACK_RULE")" "$widest"
done

rc=0
printf 'not json' | "$SCRIPT" > /dev/null 2>&1 || rc=$?
check "non-JSON input fails non-zero" "$([ "$rc" -ne 0 ] && echo nonzero || echo zero)" "nonzero"

exit "$fail"

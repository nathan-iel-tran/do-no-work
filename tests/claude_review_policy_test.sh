#!/bin/bash
set -uo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/scripts/claude-review-lib"
fail=0
check() { if eval "$2"; then echo "ok   $1"; else echo "FAIL $1"; fail=1; fi; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

# shellcheck source=/dev/null
. "$LIB/policy.sh"

DEFAULTS=$(policy_defaults)

tier_of() {
  local changed
  changed=$(jq -n --arg p "$1" --argjson b "${2:-false}" '[{path: $p, added: 1, deleted: 0, binary: $b}]')
  classify_files "$changed" "${3:-$DEFAULTS}" | jq -r '.[0] | .tier + " " + (.skip_reason // "-")'
}
tier_is() { [ "$(tier_of "$2" false "${3:-$DEFAULTS}")" = "$1 -" ]; }

for p in src/auth/login.ts auth/login.ts src/auth.ts src/session.ts lib/token.go internal/crypto/aes.go \
  app/billing/invoice.ts app/payments/charge.ts db/migrations/001_init.sql queries/report.sql \
  .github/workflows/ci.yml infra/main.tf modules/db.tfvars Dockerfile svc/Dockerfile docker-compose.yml \
  compose.yaml .claude/settings.json .claude/notes.md CLAUDE.md packages/x/CLAUDE.md claude/hooks/gate.sh \
  .github/review-policy.json scripts/claude-review-verdict.sh scripts/claude-review-show.sh scripts/claude-review-lib/ledger.sh; do
  check "default T2: $p" "tier_is T2 '$p'"
done

for p in .claude .claude/ src/auth auth sub/.claude/x.md .Claude/settings.json .CLAUDE/x claude.md sub/claude.md SUB/Claude.MD \
  SRC/AUTH/login.ts src/Auth/login.ts lib/Token.go dockerfile svc/DOCKERFILE .GitHub/Workflows/ci.yml CLAUDE/hooks/x.sh \
  .gitattributes sub/.gitattributes .gitmodules; do
  check "T2 dodge closed: $p" "tier_is T2 '$p'"
done
for p in src/author.ts docs/claude-notes.txt README.md; do
  check "not a T2 dodge: $p stays below T2" "! tier_is T2 '$p'"
done
check "T0 matching stays case-sensitive: Docs/a.sh is not T0" "tier_is T1 Docs/a.sh"

tier_mode() {
  local changed
  changed=$(jq -n --arg p "$1" --arg o "$2" --arg n "$3" '[{path: $p, added: 1, deleted: 0, binary: false, mode_old: $o, mode_new: $n}]')
  classify_files "$changed" "$DEFAULTS" | jq -r '.[0].tier'
}
check "a new symlink is T2 whatever its name" "[ \"\$(tier_mode src/innocent.ts 000000 120000)\" = T2 ]"
check "a deleted symlink is T2" "[ \"\$(tier_mode src/innocent.ts 120000 000000)\" = T2 ]"
check "a file turned into a symlink is T2" "[ \"\$(tier_mode src/innocent.ts 100644 120000)\" = T2 ]"
check "a submodule pointer is T2" "[ \"\$(tier_mode vendor-ish/mod 160000 160000)\" = T2 ]"
check "an ordinary file mode is not special" "[ \"\$(tier_mode src/innocent.ts 100644 100755)\" = T1 ]"
check "a symlink inside docs is not T0" "[ \"\$(tier_mode docs/link.md 000000 120000)\" = T2 ]"
check "a symlink is never skipped as generated or vendored" "[ \"\$(tier_of node_modules/x/link false | cut -d' ' -f1)\" = T1 ] && [ \"\$(tier_mode node_modules/x/link 000000 120000)\" = T2 ]"
check "a path git quotes is T2" "[ \"\$(tier_of '\"src/a\\tb.ts\"' | cut -d' ' -f1)\" = T2 ]"
check "glob: a dir/** glob also matches the directory itself" "glob_match .claude '.claude/**' && glob_match src/auth '**/auth/**' && glob_match auth '**/auth/**'"
check "glob: a dir/** glob does not match a longer name" "! glob_match .claudex '.claude/**' && ! glob_match src/authors '**/auth/**'"

for p in README.md docs/guide.md docs/img/flow.svg LICENSE notes/todo.md; do
  check "default T0: $p" "tier_is T0 '$p'"
done

for p in src/app.ts src/author.ts src/authors/list.ts lib/sessionize.ts tests/app_test.sh bin/tool; do
  check "default T1: $p" "tier_is T1 '$p'"
done

check "binary docs image is T0 and skipped as binary" "[ \"\$(tier_of docs/logo.png true)\" = 'T0 binary' ]"
check "lockfile is skipped" "[ \"\$(tier_of package-lock.json false)\" = 'T1 lockfile' ]"
check "go.sum is skipped as a lockfile" "[ \"\$(tier_of svc/go.sum false)\" = 'T1 lockfile' ]"
check "minified file is generated" "[ \"\$(tier_of web/app.min.js false)\" = 'T1 generated' ]"
check "vendor directory is vendored" "[ \"\$(tier_of third_party/x/y.go false)\" = 'T1 vendored' ]"
check "a T2 file is never skipped, even binary" "[ \"\$(tier_of .github/workflows/x.yml true)\" = 'T2 -' ]"
check "a migration is not skipped as generated" "[ \"\$(tier_of db/migrations/dist/x.sql false)\" = 'T2 -' ]"

CHANGED='[{"path":"docs/a.md","added":3,"deleted":1,"binary":false},{"path":"src/app.ts","added":4,"deleted":0,"binary":false}]'
check "lines_changed is added plus deleted" "[ \"\$(classify_files '$CHANGED' \"\$DEFAULTS\" | jq -r '.[0].lines_changed')\" = 4 ]"
check "review_config flag set for the policy file" "[ \"\$(classify_files '[{\"path\":\".github/review-policy.json\",\"added\":1,\"deleted\":0,\"binary\":false}]' \"\$DEFAULTS\" | jq -r '.[0].review_config')\" = true ]"
check "review_config flag unset for ordinary code" "[ \"\$(classify_files '$CHANGED' \"\$DEFAULTS\" | jq -r '.[1].review_config')\" = false ]"

pr_tier() { classify_files "$1" "$DEFAULTS" | pr_tier_of; }
check "docs-only PR is T0" "[ \"\$(pr_tier '[{\"path\":\"docs/a.md\",\"added\":1,\"deleted\":0,\"binary\":false},{\"path\":\"README.md\",\"added\":1,\"deleted\":0,\"binary\":false}]')\" = T0 ]"
check "docs plus code PR is T1" "[ \"\$(pr_tier '$CHANGED')\" = T1 ]"
check "CLAUDE.md plus README PR is T2" "[ \"\$(pr_tier '[{\"path\":\"CLAUDE.md\",\"added\":1,\"deleted\":0,\"binary\":false},{\"path\":\"README.md\",\"added\":1,\"deleted\":0,\"binary\":false}]')\" = T2 ]"
check "empty PR is T0" "[ \"\$(pr_tier '[]')\" = T0 ]"

check "glob: ** crosses directories" "glob_match docs/a/b/c.md 'docs/**'"
check "glob: leading **/ matches the root" "glob_match a.sql '**/*.sql'"
check "glob: leading **/ matches nested" "glob_match x/y/a.sql '**/*.sql'"
check "glob: no partial directory names" "! glob_match src/author/x.ts '**/auth/**'"
check "glob: exact name" "glob_match CLAUDE.md CLAUDE.md && ! glob_match docs/CLAUDE.md CLAUDE.md"

repo="$TMP/repo"
mkdir "$repo"
(
  cd "$repo" || exit 1
  git init -q -b main .
  git config user.email t@example.invalid
  git config user.name t
  echo x > a.txt
  git add a.txt
  git commit -qm base
)
commit_policy() {
  (
    cd "$repo" || exit 1
    git checkout -q -B "$1" main
    mkdir -p .github
    printf '%s' "$2" > .github/review-policy.json
    git add .github/review-policy.json
    git commit -qm "policy on $1"
    git checkout -q main
  )
}
load() { (cd "$repo" && policy_load "$1" .github/review-policy.json); }

check "no policy file: built-in defaults" "[ \"\$(load main | jq -r '.max_changed_lines + 0')\" = 2000 ] && [ \"\$(load main | jq -r .policy_version)\" = builtin ]"

commit_policy custom '{"max_changed_lines": 50, "t2": ["extra/**"], "t0": ["handbook/**"], "skip": {"fixture": ["**/fixtures/**"], "lockfile": ["**/deps.txt"]}}'
CUSTOM=$(load custom)
check "policy: max_changed_lines replaces the default" "[ \"\$(printf '%s' \"\$CUSTOM\" | jq -r .max_changed_lines)\" = 50 ]"
check "policy: version is the blob sha" "printf '%s' \"\$CUSTOM\" | jq -e '.policy_version | test(\"^[0-9a-f]{40}\$\")' >/dev/null"
check "policy: extra T2 glob applies" "tier_is T2 extra/a.ts \"\$CUSTOM\""
check "policy: extra T0 glob applies" "tier_is T0 handbook/a.txt \"\$CUSTOM\""
check "policy: default T2 globs still apply" "tier_is T2 src/auth/x.ts \"\$CUSTOM\""
check "policy: custom skip reason" "[ \"\$(tier_of test/fixtures/big.json false \"\$CUSTOM\")\" = 'T1 fixture' ]"
check "policy: skip lists add to the built-in reason" "[ \"\$(tier_of lib/deps.txt false \"\$CUSTOM\")\" = 'T1 lockfile' ] && [ \"\$(tier_of yarn.lock false \"\$CUSTOM\")\" = 'T1 lockfile' ]"

OWN=$(jq -c --argjson user "$(cat "$REPO/.github/review-policy.json")" --arg version own -f "$LIB/policy-merge.jq" "$LIB/default-policy.json")
check "this repo's own policy file is valid" "[ -n \"\$OWN\" ]"
for p in claude/settings.example.json claude/rules.d/block.md claude/skills/autobuild/SKILL.md claude/commands/log.md claude/agents/reviewer.md bin/dnw-apply bin/fleet home/gitconfig install.sh install.ps1 scripts/install-manifest.sh scripts/overlay-lib.sh .github/dependabot.yml claude/hooks/autonomy-gate.sh; do
  check "this repo's policy: $p is T2" "tier_is T2 '$p' \"\$OWN\""
done
check "this repo's policy: docs stay T0" "tier_is T0 docs/config.md \"\$OWN\""
check "this repo's policy: tests stay T1" "tier_is T1 tests/hooks_test.sh \"\$OWN\""
check "this repo's policy: the changelog script stays T1" "tier_is T1 scripts/changelog.sh \"\$OWN\""

commit_policy t0db '{"t0": ["db/**"]}'
check "policy: a T0 glob cannot lower a default T2 path" "tier_is T2 db/migrations/001.sql \"\$(load t0db)\""

commit_policy secure '{"t2": ["secure/**"]}'
(
  cd "$repo" || exit 1
  git checkout -q -B pr-branch secure
  printf '{}' > .github/review-policy.json
  git commit -qam "PR empties the policy"
  git checkout -q main
)
check "policy is read from the base revision, not the PR head" "tier_is T2 secure/a.ts \"\$(load secure)\" && [ \"\$(cd '$repo' && git show pr-branch:.github/review-policy.json)\" = '{}' ]"

commit_policy notjson 'not json'
commit_policy unknownkey '{"max_lines": 5}'
commit_policy badmax '{"max_changed_lines": "many"}'
commit_policy zeromax '{"max_changed_lines": 0}'
commit_policy badt2 '{"t2": "src/**"}'
commit_policy badskip '{"skip": {"fixture": "x"}}'
commit_policy array '[]'
for b in notjson unknownkey badmax zeromax badt2 badskip array; do
  check "invalid policy fails closed: $b" "! load $b >/dev/null 2>&1"
done
check "unresolvable base revision fails closed" "! load nosuchbranch >/dev/null 2>&1"
FAKEBIN="$TMP/failing-ls-tree"
mkdir -p "$FAKEBIN"
printf '#!/bin/bash\nfor a in "$@"; do\n  [ "$a" = ls-tree ] && { echo "fatal: simulated ls-tree failure" >&2; exit 128; }\ndone\nexec "%s" "$@"\n' "$(command -v git)" > "$FAKEBIN/git"
chmod +x "$FAKEBIN/git"
load_failing_ls_tree() { (cd "$repo" && PATH="$FAKEBIN:$PATH" policy_load main .github/review-policy.json); }
check "a failing git ls-tree on a good revision is an error, not the built-in defaults" "! load_failing_ls_tree >/dev/null 2>&1"
check "a failing git ls-tree prints a reason naming the policy path" "[[ \"\$(load_failing_ls_tree 2>&1)\" == *'cannot list .github/review-policy.json at main'* ]]"
check "a failing git ls-tree prints no policy JSON" "[[ \"\$(load_failing_ls_tree 2>&1)\" != *max_changed_lines* ]]"
check "a revision with no policy file still loads the built-in defaults" "[ \"\$(load main | jq -r .policy_version)\" = builtin ]"
check "invalid policy prints a reason" "[[ \"\$(load unknownkey 2>&1)\" == *'unknown policy key: max_lines'* ]]"

floor_flag() {
  local changed
  changed=$(jq -n --arg p "$1" '[{path: $p, added: 1, deleted: 0, binary: false, mode_old: "100644", mode_new: "100644"}]')
  classify_files "$changed" "${2:-$DEFAULTS}" | jq -r '.[0].human_floor'
}
BUILTIN_FLOOR_COUNT=$(jq '.human_floor | length' "$LIB/default-policy.json")
check "built-in policy: human_floor is a non-empty list and second_check defaults to shadow" "[ \"\$BUILTIN_FLOOR_COUNT\" -gt 0 ] && [ \"\$(printf '%s' \"\$DEFAULTS\" | jq -c '.second_check | [.mode, .model, .resolvable, .chunk_lines, .chunk_bytes, .batch_chunks, .max_batches, .turns_per_chunk, .base_turns]')\" = '[\"shadow\",\"claude-opus-5-5\",[\"t2\",\"unseen\",\"size\"],300,20000,5,16,3,10]' ]"
check "no policy file: the merged policy has the built-in floor and second_check" "[ \"\$(load main | jq '.human_floor | length')\" = \"\$BUILTIN_FLOOR_COUNT\" ] && [ \"\$(load main | jq -r .second_check.mode)\" = shadow ]"

for p in .github/pr-size.conf .github/workflows/pr-size.yml .github/workflows/pr-size-check.yml bin/pr-size; do
  check "this repo's policy: $p needs a human, not an AI approval" "[ \"\$(floor_flag $p \"\$OWN\")\" = true ]"
done

commit_policy hf '{"human_floor": ["deploy/**", "Ops/*.sh"]}'
HF=$(load hf)
check "policy: a repo human_floor is appended after the built-in list" "[ \"\$(printf '%s' \"\$HF\" | jq -c '.human_floor[-2:]')\" = '[\"deploy/**\",\"Ops/*.sh\"]' ] && [ \"\$(printf '%s' \"\$HF\" | jq '.human_floor | length')\" = \$((BUILTIN_FLOOR_COUNT + 2)) ] && printf '%s' \"\$HF\" | jq -e '.human_floor | index(\"claude/settings.example.json\") != null' >/dev/null"
check "policy: a repo human_floor glob classifies its paths as floor" "[ \"\$(floor_flag deploy/run.sh \"\$HF\")\" = true ] && [ \"\$(floor_flag ops/x.sh \"\$HF\")\" = true ] && [ \"\$(floor_flag src/app.ts \"\$HF\")\" = false ]"
check "policy: the repo policy leaves second_check at the built-in defaults" "[ \"\$(printf '%s' \"\$HF\" | jq -c .second_check)\" = \"\$(printf '%s' \"\$DEFAULTS\" | jq -c .second_check)\" ]"

commit_policy hfempty '{"human_floor": [], "t0": ["scripts/**", "claude/**"], "skip": {"vendored": ["scripts/**", "claude/**"]}}'
HFE=$(load hfempty)
check "policy: an empty human_floor removes nothing, and t0 or skip globs cannot lower a floor path" "[ \"\$(printf '%s' \"\$HFE\" | jq '.human_floor | length')\" = \"\$BUILTIN_FLOOR_COUNT\" ] && [ \"\$(floor_flag scripts/claude-review-collect.sh \"\$HFE\")\" = true ] && [ \"\$(floor_flag claude/settings.example.json \"\$HFE\")\" = true ]"

for m in off shadow enforce; do
  commit_policy "mode_$m" "{\"second_check\": {\"mode\": \"$m\"}}"
  check "policy: second_check mode $m is accepted" "[ \"\$(load mode_$m | jq -r .second_check.mode)\" = $m ]"
done
SC=$(load mode_enforce)
check "policy: a repo mode keeps the built-in model, limits and floor" "[ \"\$(printf '%s' \"\$SC\" | jq -c '.second_check | del(.mode)')\" = \"\$(printf '%s' \"\$DEFAULTS\" | jq -c '.second_check | del(.mode)')\" ] && [ \"\$(printf '%s' \"\$SC\" | jq '.human_floor | length')\" = \"\$BUILTIN_FLOOR_COUNT\" ]"
commit_policy sc_empty '{"second_check": {}}'
check "policy: an empty second_check object keeps the built-in mode" "[ \"\$(load sc_empty | jq -r .second_check.mode)\" = shadow ]"
commit_policy sc_both '{"second_check": {"mode": "off"}, "human_floor": ["deploy/**"], "max_changed_lines": 7}'
check "policy: second_check and human_floor combine with the existing keys" "[ \"\$(load sc_both | jq -c '[.second_check.mode, .max_changed_lines, (.human_floor | index(\"deploy/**\") != null)]')\" = '[\"off\",7,true]' ]"

commit_policy sc_badmode '{"second_check": {"mode": "auto"}}'
commit_policy sc_upper '{"second_check": {"mode": "OFF"}}'
commit_policy sc_numeric '{"second_check": {"mode": 1}}'
commit_policy sc_null_mode '{"second_check": {"mode": null}}'
commit_policy sc_model '{"second_check": {"model": "claude-sonnet-5-5"}}'
commit_policy sc_extra '{"second_check": {"mode": "off", "chunk_lines": 5}}'
commit_policy sc_string '{"second_check": "off"}'
commit_policy sc_array '{"second_check": []}'
commit_policy sc_null '{"second_check": null}'
commit_policy hf_string '{"human_floor": "deploy/**"}'
commit_policy hf_number '{"human_floor": [1]}'
commit_policy hf_object '{"human_floor": {}}'
commit_policy hf_null '{"human_floor": null}'
for b in sc_badmode sc_upper sc_numeric sc_null_mode sc_model sc_extra sc_string sc_array sc_null hf_string hf_number hf_object hf_null; do
  check "invalid policy fails closed: $b" "! load $b >/dev/null 2>&1"
done
check "invalid second_check mode names the problem" "[[ \"\$(load sc_badmode 2>&1)\" == *'second_check'*'mode'* ]]"
check "an extra second_check key names the key" "[[ \"\$(load sc_extra 2>&1)\" == *'chunk_lines'* ]]"
check "an invalid human_floor names the key" "[[ \"\$(load hf_string 2>&1)\" == *'human_floor'* ]]"

check "the real own policy adds its floor to the built-in floor and keeps the second_check defaults" "[ \"\$(printf '%s' \"\$OWN\" | jq '.human_floor | length')\" = \"\$((BUILTIN_FLOOR_COUNT + \$(jq '.human_floor | length' '$REPO/.github/review-policy.json')))\" ] && [ \"\$(printf '%s' \"\$OWN\" | jq -r .second_check.mode)\" = shadow ]"
check "this repo's own policy: the guard helpers and review scripts are floor" "[ \"\$(floor_flag claude/hooks/push-guard.py \"\$OWN\")\" = true ] && [ \"\$(floor_flag scripts/claude-review-collect.sh \"\$OWN\")\" = true ] && [ \"\$(floor_flag claude/hooks/stop-gate.sh \"\$OWN\")\" = false ]"
commit_policy land_keys '{"t2": ["extra/**"], "land_allow": ["src/**"], "owner_only": ["src/vault/**"], "owner_only_branches": ["role-*"], "audit_checks": ["govulncheck"], "first_party_owners": ["corp"]}'
LK=$(load land_keys)
check "policy: the land keys load without an error" "[ -n \"\$LK\" ] && tier_is T2 extra/a.ts \"\$LK\""
check "policy: the merged policy drops the land keys" "printf '%s' \"\$LK\" | jq -e 'has(\"land_allow\") or has(\"owner_only\") or has(\"owner_only_branches\") or has(\"audit_checks\") or has(\"first_party_owners\")' >/dev/null; [ \$? = 1 ]"
for k in land_allow owner_only owner_only_branches audit_checks first_party_owners; do
  commit_policy "bad_$k" "{\"$k\": \"x\"}"
  commit_policy "bad_${k}_num" "{\"$k\": [1]}"
  check "invalid policy fails closed: $k as a string" "! load bad_$k >/dev/null 2>&1"
  check "invalid policy fails closed: $k with a number" "! load bad_${k}_num >/dev/null 2>&1"
  check "an invalid $k names the key" "[[ \"\$(load bad_$k 2>&1)\" == *'$k'* ]]"
done

NOFLOOR=$(printf '%s' "$DEFAULTS" | jq -c 'del(.human_floor)')
check "classify_files fails closed when the policy has no human_floor" "! classify_files '[{\"path\":\"src/a.ts\",\"added\":1,\"deleted\":0,\"binary\":false}]' '$NOFLOOR' >/dev/null 2>&1"
EMPTYFLOOR=$(printf '%s' "$DEFAULTS" | jq -c '.human_floor = []')
check "classify_files fails closed when the policy's human_floor is empty" "! classify_files '[{\"path\":\"src/a.ts\",\"added\":1,\"deleted\":0,\"binary\":false}]' '$EMPTYFLOOR' >/dev/null 2>&1"

exit "$fail"

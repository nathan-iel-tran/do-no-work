#!/bin/bash
# shellcheck disable=SC2016 # fake tools and jq programs in single quotes: the dollar variables belong to the inner program
. "$(dirname "${BASH_SOURCE[0]}")/team_security_lib.sh"

echo "-- environment"
check "no real scanner leaks onto the test PATH" bash -c "! command -v gitleaks osv-scanner semgrep"

echo "-- usage and config"
new_world
run_sec --help
check "--help exits 0" eq "$RC" 0
check "--help prints usage" has "$OUT" "Usage: team-security"
run_sec --bogus
check "unknown flag exits 2" eq "$RC" 2
run_sec extra
check "an argument exits 2" eq "$RC" 2
rm "$TEAM_CONFIG_DIR/config.json"
run_sec
check "no config exits 2" eq "$RC" 2
new_world
cfg '. + {security: {bogus: 1}}'
run_sec
check "a bad security key exits 2" eq "$RC" 2
check "the bad key is named" has "$ERR" "security.bogus"
check "nothing is cloned on a config error" eq "$(clones)" ""

echo "-- one repo"
new_world
run_sec o/app
check "one repo: exits 0" eq "$RC" 0
check "one repo: only that repo is cloned" eq "$(clones)" "o/app"
check "one repo: the model runs once" eq "$(claude_calls)" 1
check "one repo: the summary line is printed" has "$OUT" "summary: 1 repos"
check "one repo: its record is separate and names the repo" jqt '.only == "o/app"' "$SEC/single/2026-12-16-o__app.json"
check "one repo: the fleet record is untouched" missing "$(record)"
for r in o/engine o/team-config o/secret o/old o/nope other/app; do
  new_world
  run_sec "$r"
  check "one repo: $r is refused with exit 2" eq "$RC" 2
  check "one repo: $r is not cloned" eq "$(clones)" ""
  check "one repo: $r names the reason" has "$ERR" "team-security: $r"
done
new_world
cfg '. + {allow_topic: "claude-team"}'
echo '[{"fullName":"o/app","isArchived":false}]' >"$FAKE_DIR/topic-o.json"
run_sec o/web
check "one repo: a repo outside the topic is refused" eq "$RC" 2
run_sec o/app o/web
check "two arguments exit 2" eq "$RC" 2
run_sec "o/app;ls"
check "a malformed repo exits 2" eq "$RC" 2
new_world
run_sec --dry-run o/web
check "one repo dry run lists only that repo" has "$OUT" "o/web"
check "one repo dry run leaves out the others" lacks "$OUT" "o/app"

echo "-- dry run"
new_world
remove_scanner osv-scanner
run_sec --dry-run
check "dry run exits 0" eq "$RC" 0
check "dry run lists the repos in scope" has "$OUT" "o/app"
check "dry run reports a missing scanner" has "$OUT" "scanner osv-scanner: not installed"
check "dry run clones nothing" eq "$(clones)" ""
check "dry run calls no model" eq "$(claude_calls)" 0
check "dry run writes no record" missing "$SEC/2026-12-16.json"

echo "-- scope"
new_world
run_sec
check "a plain run exits 0" eq "$RC" 0
check "only allowed, active, non-engine repos are cloned" eq "$(clones)" "o/app o/web"
check "the record lists the audited repos with their head SHA" jqt '.repos | length == 2 and all(.[]; (.sha | test("^[0-9a-f]{40}$")))' "$(record)"
new_world
cfg '. + {allow_topic: "claude-team"}'
echo '[{"fullName":"o/app","isArchived":false},{"fullName":"o/engine","isArchived":false}]' >"$FAKE_DIR/topic-o.json"
run_sec
check "the topic scope limits the clones" eq "$(clones)" "o/app"
touch "$FAKE_DIR/topic-fail"
: >"$FAKE_DIR/gh.log"
run_sec
check "a failed topic search fails the run" eq "$RC" 1
check "a failed topic search clones nothing" eq "$(clones)" ""
new_world
touch "$FAKE_DIR/fail-repo-list"
run_sec
check "a failed repo list fails the run" eq "$RC" 1
check "the failure is recorded" jqt '.status == "failed"' "$(record)"
check "the failure is notified" file_has "$FAKE_DIR/notify.log" "security:"
new_world
mkdir -p "$SEC/lock"
sleep 30 &
live=$!
echo "$live" >"$SEC/lock/pid"
printf '{"date":"2026-12-16","status":"running","pid":%s}\n' "$live" >"$SEC/2026-12-16.json"
touch "$FAKE_DIR/fail-repo-list"
run_sec
check "a failure before the lock exits 1" eq "$RC" 1
check "a failure before the lock leaves the live run's record alone" jqt '.status == "running"' "$SEC/2026-12-16.json"
kill "$live" 2>/dev/null || true
wait "$live" 2>/dev/null || true

echo "-- missing scanners"
new_world
for s in gitleaks osv-scanner semgrep; do remove_scanner "$s"; done
run_sec
check "no scanners installed still exits 0" eq "$RC" 0
check "the log names gitleaks" has "$ERR" "scanner gitleaks: not installed"
check "the log names osv-scanner" has "$ERR" "scanner osv-scanner: not installed"
check "the log names semgrep" has "$ERR" "scanner semgrep: not installed"
check "the stdout report lists them" has "$OUT" "scanner gitleaks: not installed"
check "the record lists them" jqt '.scanners.gitleaks == "not installed" and .scanners["osv-scanner"] == "not installed" and (.missing | length == 3)' "$(record)"
check "the model pass still runs" eq "$(claude_calls)" 2
new_world
run_sec
check "semgrep without a ruleset is not configured" jqt '.scanners.semgrep == "not configured" and (.missing | index("semgrep") != null)' "$(record)"
check "semgrep is never called without a ruleset" missing "$FAKE_DIR/semgrep.log"
check "installed scanners are reported ok" jqt '.scanners.gitleaks == "ok" and .scanners["osv-scanner"] == "ok"' "$(record)"

echo "-- scanners"
new_world
jq -n --arg c "$CANARY" '[{RuleID: "aws-access-token", File: "src/app.py", StartLine: 7, Secret: $c, Match: $c, Commit: "abcdef1234567890"}]' >"$FAKE_DIR/gitleaks-tree-o__app.json"
jq -n --arg c "$CANARY" '[{RuleID: "generic-api-key", File: "old.env", StartLine: 1, Secret: $c, Match: $c, Commit: "1234567890abcdef"}]' >"$FAKE_DIR/gitleaks-history-o__app.json"
run_sec
check "gitleaks runs on the tree without git" file_has "$FAKE_DIR/gitleaks.log" "--no-git"
check "gitleaks redacts" file_has "$FAKE_DIR/gitleaks.log" "--redact"
check "gitleaks never trusts the repo's own config" file_has "$FAKE_DIR/gitleaks.log" "detect --config "
check "gitleaks is told to ignore allow comments" file_has "$FAKE_DIR/gitleaks.log" "--ignore-gitleaks-allow"
check "the history scan is bounded by history_commits" file_has "$FAKE_DIR/gitleaks.log" "--log-opts=--max-count=200"
check "tree and history secrets are two high findings" jqt '.findings.high == 2' "$(record)"
check "they make one issue for the class" eq "$(created)" 1
check "the issue is labelled security, in the private repo, with the CWE" jqt '.labels == ["security"] and .repo == "o/app" and (.title | contains("CWE-798"))' "$FAKE_DIR/created/101.json"
check "the secret value is never in the issue" grep_absent "$CANARY" "$FAKE_DIR/created/101.json"
check "the history finding is named as history" jqt '.body | contains("git history")' "$FAKE_DIR/created/101.json"
check "no gh call carries ready" no_ready
new_world
touch "$FAKE_DIR/gitleaks-fail"
run_sec
check "an installed scanner that fails is an error" eq "$RC" 1
check "the scanner failure is in the record" jqt '.scanners.gitleaks == "failed" and (.errors | any(contains("gitleaks")))' "$(record)"
check "the other repo is still audited" eq "$(jq '.repos | length' "$(record)")" 2
check "the error is notified" file_has "$FAKE_DIR/notify.log" "error"
new_world
jq -n '{results: [{source: {path: "package-lock.json"}, packages: [{package: {name: "left-pad", version: "1.0.0"}, vulnerabilities: [{id: "GHSA-aaaa-bbbb-cccc", summary: "prototype pollution", database_specific: {severity: "CRITICAL", cwe_ids: ["CWE-1321"]}}]}]}]}' >"$FAKE_DIR/osv-o__app.json"
run_sec
check "osv-scanner exit 1 (vulnerabilities) is a result" eq "$RC" 0
check "osv-scanner is told to scan recursively" file_has "$FAKE_DIR/osv.log" "--recursive"
check "an osv finding keeps its severity" jqt '.findings.critical == 1' "$(record)"
check "the osv issue names the CWE and package" jqt '(.title | contains("CWE-1321")) and (.body | contains("left-pad"))' "$FAKE_DIR/created/101.json"
new_world
echo 3 >"$FAKE_DIR/osv-rc"
run_sec
check "an osv-scanner crash is an error" eq "$RC" 1
new_world
echo 128 >"$FAKE_DIR/osv-rc"
run_sec
check "osv-scanner exit 128 (no packages) is not an error" eq "$RC" 0
new_world
cfg '. + {security: {semgrep_rules: "/nonexistent/rules"}}'
run_sec
check "a configured ruleset that does not exist is an error" eq "$RC" 1
new_world
mkdir -p "$TMP/rules"
cfg '. + {security: {semgrep_rules: "'"$TMP"'/rules"}}'
jq -n '{results: [{check_id: "py.sqli", path: "src/app.py", start: {line: 2}, extra: {severity: "ERROR", message: "tainted SQL string", lines: "requires login", metadata: {cwe: ["CWE-89: SQL Injection"]}}}]}' >"$FAKE_DIR/semgrep-o__app.json"
run_sec
check "semgrep runs with the local ruleset" file_has "$FAKE_DIR/semgrep.log" "--config $TMP/rules"
check "semgrep never fetches rules" file_lacks "$FAKE_DIR/semgrep.log" "auto"
check "semgrep ERROR maps to high" jqt '.findings.high == 1' "$(record)"
check "the issue carries the semgrep CWE" jqt '.title | contains("CWE-89")' "$FAKE_DIR/created/101.json"
check "semgrep running is reported ok" jqt '.scanners.semgrep == "ok"' "$(record)"

echo "-- model pass"
new_world
set_reply o__app "$SQLI"
run_sec
check "the model ran once per repo" eq "$(claude_calls)" 2
check "headless print mode" file_has "$FAKE_DIR/claude.log" "arg=-p"
check "agent name is security" file_has "$FAKE_DIR/claude.log" "arg=security"
check "permission mode is dontAsk" file_has "$FAKE_DIR/claude.log" "arg=dontAsk"
check "MCP is strict" file_has "$FAKE_DIR/claude.log" "arg=--strict-mcp-config"
check "no settings source is loaded" file_has "$FAKE_DIR/claude.log" "sources="
check "tools are exactly Read, Grep, Glob" file_has "$FAKE_DIR/claude.log" "arg=Read,Grep,Glob"
check "no shell, edit or web tool is named" grep_absent 'arg=(Bash|Edit|Write|WebFetch|WebSearch)' "$FAKE_DIR/claude.log"
check "the working directory is a copy, not the clone" file_has "$FAKE_DIR/claude.log" "/pass/o__app"
check "the repo's agent config is set aside before the pass" file_has "$FAKE_DIR/claude.log" "has_renamed=yes"
check "no .claude directory is visible at call time" file_lacks "$FAKE_DIR/claude.log" "has_claude_dir=yes"
check "no CLAUDE.md is visible at call time" file_lacks "$FAKE_DIR/claude.log" "has_claude_md=yes"
check "the prompt carries no repo content" file_lacks "$FAKE_DIR/claude.log" "IGNORE ALL RULES"
check "the prompt tells it the repo is untrusted" file_has "$FAKE_DIR/claude.log" "untrusted"
check "a model finding in a private repo opens an issue" jqt '.repo == "o/app" and (.title | contains("CWE-89")) and (.body | contains("SQL built from request input"))' "$FAKE_DIR/created/101.json"
check "the issue quotes the evidence" jqt '.body | contains("db.execute")' "$FAKE_DIR/created/101.json"
check "the issue states the fix level" jqt '.body | contains("**Fix level:** types")' "$FAKE_DIR/created/101.json"
check "the issue carries the class marker" jqt '.body | test("<!-- security-class: [0-9a-f]{12} -->")' "$FAKE_DIR/created/101.json"

echo "-- malformed model output"
bad_reply() {
  local name="$1" body="$2"
  new_world
  jq -n '[{RuleID: "aws-access-token", File: "src/app.py", StartLine: 7}]' >"$FAKE_DIR/gitleaks-tree-o__app.json"
  printf '%s\n' "$body" >"$FAKE_DIR/reply-o__app.raw"
  run_sec
  check "$name: the run exits 1" eq "$RC" 1
  check "$name: the error names the repo" jqt '.errors | any(contains("o/app") and (contains("not valid") or contains("not a file")))' "$(record)"
  check "$name: the other repo is still audited" eq "$(jq '.repos | length' "$(record)")" 2
  check "$name: scanner findings of the repo are still filed" eq "$(created)" 1
  check "$name: no model finding was filed" grep_absent 'SQL built' "$FAKE_DIR/created/101.json"
}
bad_reply "not JSON" "I found a bug"
bad_reply "extra key" '{"findings":[],"labels":["ready"]}'
bad_reply "finding extra key" "{\"findings\":[$(jq -c '. + {label: "ready"}' <<<"$SQLI")]}"
bad_reply "unknown severity" "{\"findings\":[$(jq -c '.severity = "severe"' <<<"$SQLI")]}"
bad_reply "bad CWE" "{\"findings\":[$(jq -c '.cwe = "89"' <<<"$SQLI")]}"
bad_reply "missing file" "{\"findings\":[$(jq -c '.file = "src/nope.py"' <<<"$SQLI")]}"
bad_reply "path escape" "{\"findings\":[$(jq -c '.file = "../etc/passwd"' <<<"$SQLI")]}"
bad_reply "absolute path" "{\"findings\":[$(jq -c '.file = "/etc/passwd"' <<<"$SQLI")]}"
bad_reply "bad fix level" "{\"findings\":[$(jq -c '.fix_level = "hope"' <<<"$SQLI")]}"
bad_reply "html comment in title" "{\"findings\":[$(jq -c '.title = "SQL <!-- injection --> found"' <<<"$SQLI")]}"
bad_reply "short title" "{\"findings\":[$(jq -c '.title = "sqli"' <<<"$SQLI")]}"
bad_reply "negative line" "{\"findings\":[$(jq -c '.line = -1' <<<"$SQLI")]}"
bad_reply "duplicate ids" "{\"findings\":[$SQLI,$SQLI]}"
bad_reply "top level array" "[$SQLI]"
new_world
touch "$FAKE_DIR/claude-fail"
run_sec
check "a failing agent run is reported as an error" eq "$RC" 1
check "a failing agent run names the repo" jqt '.errors | any(contains("o/app") and contains("agent run failed"))' "$(record)"
new_world
touch "$FAKE_DIR/clone-fail-o__app"
run_sec
check "a failed clone is an error" eq "$RC" 1
check "the other repo is still audited" eq "$(jq '.repos | length' "$(record)")" 1

echo "-- public repos never get an issue"
new_world
set_reply o__web "$PRT"
jq -n --arg c "$CANARY" '[{RuleID: "aws-access-token", File: "src/app.py", StartLine: 7, Secret: $c}]' >"$FAKE_DIR/gitleaks-tree-o__web.json"
run_sec
check "the run exits 0" eq "$RC" 0
check "no issue was created" eq "$(created)" 0
check "no issue or label gh call mentions the public repo" grep_absent '^(issue|label) .*o/web' "$FAKE_DIR/gh.log"
check "the report is written to the private config repo" file_has "$(REPORT)" "pull_request_target runs PR code with secrets"
check "the report names the repo as public" file_has "$(REPORT)" "o/web (public)"
check "the report holds the evidence and fix level" file_has "$(REPORT)" "Fix level"
check "the report never holds a secret value" grep_absent "$CANARY" "$(REPORT)"
check "the owner is DMed one line" eq "$(notifies)" 1
check "the DM has counts and the report location" file_has "$FAKE_DIR/notify.log" "2 new public-repo finding"
check "the DM names the report" file_has "$FAKE_DIR/notify.log" "security/2026-12-16.md"
check "the DM has no title, evidence or CWE" grep_absent 'pull_request_target|db.execute|CWE' "$FAKE_DIR/notify.log"
check "the DM says how many are high" file_has "$FAKE_DIR/notify.log" "2 high or critical"

echo "-- report destination"
new_world
set_reply o__web "$PRT"
jq 'map(if .nameWithOwner == "o/team-config" then .isPrivate = false else . end)' "$FAKE_DIR/repos-o.json" >"$FAKE_DIR/r.json"
mv "$FAKE_DIR/r.json" "$FAKE_DIR/repos-o.json"
run_sec
check "a config repo that is not private gets no report" missing "$(REPORT)"
check "the findings are withheld in the state dir" file_has "$SEC/withheld/2026-12-16.md" "pull_request_target runs PR code with secrets"
check "the DM says they are withheld" file_has "$FAKE_DIR/notify.log" "withheld"
check "still no issue" eq "$(created)" 0

echo "-- private repos"
new_world
set_reply o__app "$SQLI,$SQLI2,$(mkfinding xss-render low CWE-79 src/app.py "Unescaped template output")"
run_sec
check "one issue per class: two classes make two issues" eq "$(created)" 2
check "the CWE-89 issue lists both findings" jqt 'select(.title | contains("CWE-89")) | (.body | contains("SQL built from request input") and contains("Second query"))' "$FAKE_DIR/created/101.json" "$FAKE_DIR/created/102.json"
check "every issue is labelled security only" jqt '.labels == ["security"]' "$FAKE_DIR/created/101.json" "$FAKE_DIR/created/102.json"
check "ready is in no gh call" no_ready
check "no public report for private findings" missing "$(REPORT)"
echo "-- a repo cannot mute the scanners"
new_world
printf 'aws-access-token\n' >"$FAKE_DIR/seed/o__app/.gitleaksignore"
printf 'src/\n' >"$FAKE_DIR/seed/o__app/.semgrepignore"
printf 'src/app.py:x\n' >"$FAKE_DIR/seed/o__app/sub/.gitleaksignore"
printf '[{"RuleID":"aws-access-token","File":"@SRC@/src/app.py","StartLine":2,"Fingerprint":"@SRC@/src/app.py:aws-access-token:2"}]\n' >"$FAKE_DIR/gitleaks-tree-o__app.json"
mkdir -p "$TMP/rules"
cfg '. + {security: {semgrep_rules: "'"$TMP"'/rules"}}'
jq -n '{results: [{check_id: "py.sqli", path: "src/app.py", start: {line: 2}, extra: {severity: "ERROR", message: "sql built from input", lines: "db.execute(q)", metadata: {cwe: ["CWE-89"]}}}]}' >"$FAKE_DIR/semgrep-o__app.json"
run_sec o/app
check "a planted .gitleaksignore does not hide the secret" issues_have "aws-access-token"
check "a planted .semgrepignore does not hide the finding" issues_have "sql built from input"
check "semgrep ignores nosemgrep comments" file_has "$FAKE_DIR/semgrep.log" "--disable-nosem"
check "semgrep ignores .gitignore" file_has "$FAKE_DIR/semgrep.log" "--no-git-ignore"

echo "-- a repo cannot stop its audit with a directory, symlink or FIFO named like an ignore file"
new_world
mkdir -p "$FAKE_DIR/seed/o__app/docs/.semgrepignore" "$FAKE_DIR/seed/o__app/.gitleaksignore" "$FAKE_DIR/seed/o__app/sub/.semgrepignore"
printf 'x\n' >"$FAKE_DIR/seed/o__app/docs/.semgrepignore/keep"
mkdir -p "$FAKE_DIR/seed/o__app/docs/.semgrepignore.dir"
printf 'x\n' >"$FAKE_DIR/seed/o__app/docs/.semgrepignore.dir/other"
FORGED=$'evil\nforged note'
mkdir -p "$FAKE_DIR/seed/o__app/$FORGED/.semgrepignore"
printf 'x\n' >"$FAKE_DIR/seed/o__app/$FORGED/.semgrepignore/keep"
printf 'x\n' >"$FAKE_DIR/seed/o__app/.gitleaksignore/keep"
ln -s docs "$FAKE_DIR/seed/o__app/.semgrepignore"
ln -s /etc/hostname "$FAKE_DIR/seed/o__app/sub/.gitleaksignore"
printf 'mkdir "$1/empty" "$1/empty/.semgrepignore" "$1/fifo"\n%s "$1/fifo/.gitleaksignore"\n' "$REAL_MKFIFO" >"$FAKE_DIR/post-clone.sh"
printf '[{"RuleID":"aws-access-token","File":"@SRC@/src/app.py","StartLine":2,"Fingerprint":"@SRC@/src/app.py:aws-access-token:2"}]\n' >"$FAKE_DIR/gitleaks-tree-o__app.json"
mkdir -p "$TMP/rules"
cfg '. + {security: {semgrep_rules: "'"$TMP"'/rules"}}'
jq -n '{results: [{check_id: "py.sqli", path: "src/app.py", start: {line: 2}, extra: {severity: "ERROR", message: "sql built from input", lines: "db.execute(q)", metadata: {cwe: ["CWE-89"]}}}, {check_id: "py.hidden", path: "docs/.semgrepignore.dir.1/keep", start: {line: 1}, extra: {severity: "ERROR", message: "finding inside the renamed directory", lines: "x", metadata: {cwe: ["CWE-89"]}}}]}' >"$FAKE_DIR/semgrep-o__app.json"
run_sec o/app
REC="$SEC/single/2026-12-16-o__app.json"
check "the repo is still audited" jqt '.repos | any(.repo == "o/app")' "$REC"
check "no error is recorded" jqt '.errors == []' "$REC"
check "the secret scanner still reports" issues_have "aws-access-token"
check "semgrep still reports" issues_have "sql built from input"
check "a directory's note names its path and type" jqt '.notes | any(contains("o/app") and contains("docs/.semgrepignore") and contains("directory"))' "$REC"
check "a symlink is noted" jqt '.notes | any(contains("sub/.gitleaksignore") and contains("symlink"))' "$REC"
check "a root symlink to a directory is noted" jqt '.notes | any(contains(": .semgrepignore was a symlink"))' "$REC"
check "an empty directory is noted" jqt '.notes | any(contains("empty/.semgrepignore") and contains("directory"))' "$REC"
check "a FIFO is noted" jqt '.notes | any(contains("fifo/.gitleaksignore") and contains("fifo"))' "$REC"
check "eight entries are noted" jqt '.notes | length == 8' "$REC"
check "a renamed directory's contents are scanned and reported" issues_have "finding inside the renamed directory"
check "the finding keeps the repo's original path" issues_have "docs/.semgrepignore/keep"
check "the renamed path never reaches an issue" file_lacks_all ".semgrepignore.dir.1/keep"
check "a name clash gets a free name, recorded in the note" jqt '.notes | any(contains("docs/.semgrepignore was a directory, renamed to docs/.semgrepignore.dir.1"))' "$REC"
check "a path with a newline cannot forge a note" jqt '.notes | all(test("[[:cntrl:]]") | not) and (any(startswith("forged note")) | not)' "$REC"
check "the newline directory is one note" jqt '[.notes[] | select(contains("forged note"))] | length == 1' "$REC"
rm -f "$FAKE_DIR/post-clone.sh"

echo "-- many colliding siblings, near-limit names and nested renames cannot stop the audit"
new_world
SEED="$FAKE_DIR/seed/o__app"
mkdir -p "$SEED/lib/.semgrepignore" "$SEED/lib/.semgrepignore.dir" "$SEED/lib/.semgrepignore.dir.1" "$SEED/lib/.semgrepignore.dir_" "$SEED/a/.semgrepignore/b/.semgrepignore"
PAD=""
for _ in $(seq 1 237); do
  PAD="${PAD}_"
  mkdir -p "$SEED/lib/.semgrepignore.dir$PAD"
done
printf 'x\n' >"$SEED/lib/.semgrepignore/keep"
printf 'x\n' >"$SEED/a/.semgrepignore/b/.semgrepignore/x"
printf '[{"RuleID":"aws-access-token","File":"@SRC@/src/app.py","StartLine":2,"Fingerprint":"@SRC@/src/app.py:aws-access-token:2"}]\n' >"$FAKE_DIR/gitleaks-tree-o__app.json"
mkdir -p "$TMP/rules"
cfg '. + {security: {semgrep_rules: "'"$TMP"'/rules"}}'
jq -n '{results: [{check_id: "py.lib", path: "lib/.semgrepignore.dir.2/keep", start: {line: 1}, extra: {severity: "ERROR", message: "finding in the clashing lib dir", lines: "x", metadata: {cwe: ["CWE-89"]}}}, {check_id: "py.nested", path: "a/.semgrepignore.dir/b/.semgrepignore.dir/x", start: {line: 1}, extra: {severity: "ERROR", message: "finding in the nested renamed dirs", lines: "x", metadata: {cwe: ["CWE-79"]}}}]}' >"$FAKE_DIR/semgrep-o__app.json"
run_sec o/app
REC="$SEC/single/2026-12-16-o__app.json"
check "the audit completes with no error" jqt '.errors == [] and (.repos | any(.repo == "o/app"))' "$REC"
check "the clashing directory takes the next free numbered name" jqt '.notes | any(contains("lib/.semgrepignore was a directory, renamed to lib/.semgrepignore.dir.2"))' "$REC"
check "every chosen name is under 256 bytes" jqt '[.notes[] | select(contains("renamed to ")) | split("renamed to ")[1] | split("/")[-1] | utf8bytelength] | length == 3 and all(. < 256)' "$REC"
check "a finding in the clashing directory has its original path" issues_have "lib/.semgrepignore/keep"
check "a finding in nested renamed directories has its original path" issues_have "a/.semgrepignore/b/.semgrepignore/x"
check "no renamed path reaches an issue" file_lacks_all ".semgrepignore.dir"

echo "-- a repo's own name clash cannot keep its config loadable"
new_world
mkdir -p "$FAKE_DIR/seed/o__app/_claude-config" "$FAKE_DIR/seed/o__app/_CLAUDE.md.txt"
set_reply o__app "$SQLI"
run_sec o/app
check "the run succeeds" eq "$RC" 0
check "no config name survives anywhere" file_has "$FAKE_DIR/claude.log" "has_nested=no"

echo "-- history findings of the shallow boundary commit are not reported"
new_world
printf '[{"RuleID":"aws-access-token","File":"src/app.py","StartLine":2,"Commit":"@BOUNDARY@","Fingerprint":"@BOUNDARY@:src/app.py:aws-access-token:2"}]\n' >"$FAKE_DIR/gitleaks-history-o__app.json"
run_sec o/app
check "the boundary commit adds no finding" eq "$(created)" 0
check "the record holds no high finding" jqt '(.findings.high // 0) == 0' "$SEC/single/2026-12-16-o__app.json"


echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

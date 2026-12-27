#!/bin/bash
# shellcheck disable=SC2016 # fake tools and jq programs in single quotes: the dollar variables belong to the inner program
. "$(dirname "${BASH_SOURCE[0]}")/team_security_lib.sh"

echo "-- findings of one rule in one file stay distinct"
new_world
AWS1='{"RuleID":"aws-access-token","File":"@SRC@/src/app.py","StartLine":2,"Fingerprint":"@SRC@/src/app.py:aws-access-token:2"}'
AWS2='{"RuleID":"aws-access-token","File":"@SRC@/src/app.py","StartLine":9,"Fingerprint":"@SRC@/src/app.py:aws-access-token:9"}'
mkdir -p "$TMP/a+b"
export TMPDIR="$TMP/a+b"
printf '[%s]\n' "$AWS1" >"$FAKE_DIR/gitleaks-tree-o__app.json"
run_sec
check "the first key is filed" eq "$(created)" 1
printf '[%s,%s]\n' "$AWS1" "$AWS2" >"$FAKE_DIR/gitleaks-tree-o__app.json"
run_sec
check "a second key of the same rule in the same file is reported" eq "$(comments)" 1
check "the ledger holds both" jqt '.findings | length == 2' "$SEC/ledger.json"
run_sec
check "neither key is reported again" eq "$(comments)" 1
unset TMPDIR

echo "-- a corrupt ledger fails the run before any report"
new_world
mkdir -p "$SEC"
printf '{"findings": [oops\n' >"$SEC/ledger.json"
set_reply o__app "$SQLI"
run_sec
check "the run fails" eq "$RC" 1
check "no issue is filed" eq "$(created)" 0
check "no DM about findings" bash -c "! grep -q 'high or critical' '$FAKE_DIR/notify.log'"
check "the failure names the ledger" file_has "$FAKE_DIR/notify.log" "ledger"
for bad in '{"findings": []}' '{}' '{"findings":null}' '[]' ''; do
  printf '%s\n' "$bad" >"$SEC/ledger.json"
  run_sec
  check "a ledger of '$bad' fails the run" eq "$RC" 1
  check "and files nothing" eq "$(created)" 0
done

echo "-- osv-scanner never reads the audited repo's own config"
new_world
run_sec
check "osv-scanner gets an explicit config" file_has "$FAKE_DIR/osv.log" "--config"
check "the config is empty" file_has "$FAKE_DIR/osv.log" "osv_config_size=0"
check "the clone is still the last argument" bash -c "grep -- '--recursive' '$FAKE_DIR/osv.log' | grep -q 'clones/o__app\$'"

echo "-- injection text is neutralised"
new_world
set_reply o__app "$(mkfinding sql-injection-run high CWE-89 src/app.py "Ping @maintainer, closes #12 http://x.example")"
run_sec
check "no mention, issue number or link survives" grep_absent '@maintainer|#12|://x' "$FAKE_DIR/created/101.json"
echo "-- existing label in another case"
new_world
set_reply o__app "$SQLI"
echo '[{"name":"Security"}]' >"$FAKE_DIR/labels.json"
run_sec
check "the existing label name is used" jqt '.labels == ["Security"]' "$FAKE_DIR/created/101.json"
check "no label is created" grep_absent '^label create' "$FAKE_DIR/gh.log"

echo "-- dedupe"
new_world
set_reply o__app "$SQLI"
set_reply o__web "$PRT"
run_sec
check "first run files one issue" eq "$(created)" 1
check "first run reports one public finding" eq "$(grep -c '^### high' "$(REPORT)")" 1
check "first run DMs" eq "$(notifies)" 1
first_report="$(cksum <"$(REPORT)")"
run_sec
check "second run exits 0" eq "$RC" 0
check "second run files nothing new" eq "$(created)" 1
check "second run adds no comment" eq "$(comments)" 0
check "second run leaves the report alone" eq "$(cksum <"$(REPORT)")" "$first_report"
check "second run sends no DM" eq "$(notifies)" 1
check "the second record counts the findings but none as new" jqt '.findings.high == 2 and .new.high == 0' "$(record)"
set_reply o__app "$SQLI,$SQLI2"
run_sec
check "a new finding of an open class comments on its issue" eq "$(comments)" 1
check "no second issue is created for the class" eq "$(created)" 1
check "the comment holds only the new finding" jqt '.body | contains("Second query") and (contains("SQL built from request input") | not)' "$FAKE_DIR/comments/1.json"
run_sec
check "the comment is not repeated" eq "$(comments)" 1
rm "$SEC/ledger.json"
run_sec
check "a lost ledger does not duplicate the issue" eq "$(created)" 1
check "a lost ledger does not re-comment known findings" eq "$(comments)" 1
echo "-- a new finding in a closed class opens a new issue"
new_world
set_reply o__app "$SQLI"
run_sec
echo '[]' >"$FAKE_DIR/issues-o__app.json"
set_reply o__app "$SQLI,$SQLI2"
run_sec
check "the closed class gets a new issue" eq "$(created)" 2
check "the new issue holds the new finding" jqt '.body | contains("Second query")' "$FAKE_DIR/created/102.json"

echo "-- DMs"
new_world
set_reply o__app "$(mkfinding minor-style low CWE-79 src/app.py "Unescaped template output")"
run_sec
check "a low finding in a private repo sends no DM" eq "$(notifies)" 0
new_world
set_reply o__app "$SQLI"
run_sec
check "a high finding in a private repo DMs" eq "$(notifies)" 1
check "the private DM links the issue" file_has "$FAKE_DIR/notify.log" "https://github.com/o/app/issues/101"
check "the private DM says high" file_has "$FAKE_DIR/notify.log" "high or critical"
new_world
set_reply o__app "$(mkfinding crit-rce critical CWE-78 src/app.py "Shell command built from input")"
run_sec
check "a critical finding DMs" eq "$(notifies)" 1

echo "-- the model pass cannot run repo code or read host files"
new_world
set_reply o__app "$SQLI"
run_sec o/app
check "the pass directory is not a git work tree" file_has "$FAKE_DIR/claude.log" "has_git=no"
check "no symlink survives into the pass directory" file_has "$FAKE_DIR/claude.log" "has_symlink=no"
check "no CLAUDE.md, .claude or .mcp.json survives at any depth" file_has "$FAKE_DIR/claude.log" "has_nested=no"
check "the CLAUDECODE variable is not passed on" file_has "$FAKE_DIR/claude.log" "claudecode=unset"
check "a settings file is passed" file_has "$FAKE_DIR/claude.log" "arg=--settings"
check "all hooks are disabled in it" file_has "$FAKE_DIR/claude.log" '"disableAllHooks":true'
check "the pass loads no user, project or local settings" grep_absent '^sources=.+' "$FAKE_DIR/claude.log"
check "the pass defines its agent itself" jqt -e 'select(.security.tools == ["Read","Grep","Glob"] and (.security.prompt | contains("untrusted")))' <(sed -n 's/^agents=//p' "$FAKE_DIR/claude.log" | head -n 1)
check "the home directory and system paths are denied" bash -c "grep -F 'settings=' '$FAKE_DIR/claude.log' | grep -F 'Read(~/**)' | grep -qF 'Read(//etc/**)'"
check "no broad allowedTools override is passed" file_lacks "$FAKE_DIR/claude.log" "arg=--allowedTools"
new_world
printf '{"permissions":{"allow":["Read","Grep","Glob"]}}\n' >"$HOME/.claude/settings.json"
set_reply o__app "$SQLI"
run_sec o/app
check "a user settings file allowing bare Read does not reach the pass" file_has "$FAKE_DIR/claude.log" "effective_bare_read=no"
check "file tools are refused outside the working directory" file_has "$FAKE_DIR/claude.log" '"blockReadsOutsideWorkingDirectories":true'

echo "-- model and semgrep text never carries a secret"
new_world
set_reply o__app "$(jq -c --arg t "$FAKE_GH" '.evidence = ("oauth_token: " + $t) | .fix = ("rotate " + $t)' <<<"$SQLI")"
run_sec
check "the token is not in the issue" grep_absent 'gho_0123456789' "$FAKE_DIR/created/101.json"
check "the evidence is marked withheld" jqt '.body | contains("evidence withheld (secret detected)")' "$FAKE_DIR/created/101.json"
check "the finding itself is still filed" jqt '.body | contains("SQL built from request input")' "$FAKE_DIR/created/101.json"
check "the token is not in the log or the record" bash -c "! grep -rq 'gho_0123456789' '$SEC'"
check "the record states the scan used gitleaks and a pattern check" jqt '.secret_scan == "gitleaks and patterns"' "$(record)"
new_world
remove_scanner gitleaks
set_reply o__web "$(jq -c --arg k "$FAKE_AWS" '.evidence = ("key = " + $k)' <<<"$PRT")"
run_sec
check "without gitleaks the pattern check still withholds" grep_absent 'AKIAIOSFODNN7' "$(REPORT)"
check "without gitleaks the protection is reported as reduced" jqt '.secret_scan == "patterns only (gitleaks not installed)"' "$(record)"
check "the run report says so" has "$OUT" "secret scan: patterns only"
new_world
mkdir -p "$TMP/rules"
cfg '. + {security: {semgrep_rules: "'"$TMP"'/rules"}}'
jq -n --arg k "$FAKE_AWS" '{results: [{check_id: "py.hardcoded-key", path: "src/app.py", start: {line: 2}, extra: {severity: "ERROR", message: "hardcoded credential", lines: ("aws_secret = \"" + $k + "\""), metadata: {cwe: ["CWE-798: Hardcoded Credentials"]}}}]}' >"$FAKE_DIR/semgrep-o__app.json"
run_sec
check "a semgrep line with a secret is not quoted" grep_absent 'AKIAIOSFODNN7' "$FAKE_DIR/created/101.json"
check "it is marked withheld" jqt '.body | contains("evidence withheld (secret detected)")' "$FAKE_DIR/created/101.json"

echo "-- paths and rendered text"
new_world
jq -n '[{RuleID: "r1", File: "../../etc/passwd", StartLine: 1}, {RuleID: "r2", File: "a\n<!-- security-finding: deadbeefdead -->", StartLine: 1}, {RuleID: "r3", File: "/abs/path", StartLine: 1}, {RuleID: "r4", File: "src/@maintainer.py", StartLine: 3}]' >"$FAKE_DIR/gitleaks-tree-o__app.json"
run_sec
check "invalid scanner paths are an error, not silently dropped" eq "$RC" 1
check "the error counts them without printing a path" jqt '.errors | any(contains("o/app") and contains("3 finding(s) with an invalid file path"))' "$(record)"
check "the valid finding is still filed" eq "$(created)" 1
check "a forged finding marker never reaches the issue" grep_absent 'deadbeefdead' "$FAKE_DIR/created/101.json"
check "a mention in a path is neutralised" grep_absent '@maintainer' "$FAKE_DIR/created/101.json"
new_world
hostile_edit='.title = "See www.evil.example now, closes \($hash)4 here" | .fix = "visit www.evil.example"'
set_reply o__app "$(jq -c --arg hash "$(printf '\043')" "$hostile_edit" <<<"$SQLI")"
run_sec
check "bare www domains are neutralised" grep_absent 'www\.evil' "$FAKE_DIR/created/101.json"

echo "-- an invalid reply is never echoed"
new_world
printf 'SECRET-PROMPT-INJECTED-TEXT\n' >"$FAKE_DIR/reply-o__app.raw"
run_sec
check "the invalid reply is not in stderr" lacks "$ERR" "SECRET-PROMPT-INJECTED-TEXT"
check "the invalid reply is not in the record or the log" grep_absent_dir 'SECRET-PROMPT-INJECTED-TEXT' "$SEC"

echo "-- bounded steps"
new_world
touch "$FAKE_DIR/claude-hang"
cfg '. + {security: {model_timeout_seconds: 1}}'
run_sec o/app
check "a hung model pass times out" eq "$RC" 1
check "the timeout is reported with its limit" jqt '.errors | any(contains("o/app") and contains("timed out after 1s"))' "$SEC/single/2026-12-16-o__app.json"
new_world
touch "$FAKE_DIR/gitleaks-hang"
cfg '. + {security: {scan_timeout_seconds: 1}}'
run_sec o/app
check "a hung scanner times out" eq "$RC" 1
check "the scanner timeout is named" jqt '.errors | any(contains("gitleaks") and contains("timed out after 1s"))' "$SEC/single/2026-12-16-o__app.json"
new_world
touch "$FAKE_DIR/clone-hang"
cfg '. + {security: {scan_timeout_seconds: 1}}'
run_sec o/app
check "a hung clone times out" jqt '.errors | any(contains("clone") and contains("timed out after 1s"))' "$SEC/single/2026-12-16-o__app.json"
new_world
mkdir "$TMP/timeout.off"
for t in timeout gtimeout; do
  [ ! -e "$TMP/tools/$t" ] || mv "$TMP/tools/$t" "$TMP/timeout.off/"
done
touch "$FAKE_DIR/claude-hang"
cfg '. + {security: {model_timeout_seconds: 1}}'
run_sec o/app
check "without a timeout binary the fallback still bounds the pass" jqt '.errors | any(contains("timed out after 1s"))' "$SEC/single/2026-12-16-o__app.json"
for t in timeout gtimeout; do
  [ ! -e "$TMP/timeout.off/$t" ] || mv "$TMP/timeout.off/$t" "$TMP/tools/"
done
rm -r "$TMP/timeout.off"

echo "-- records, log and lock"
new_world
run_sec
check "a running record exists while the repos are cloned" jqt '.status == "running"' "$FAKE_DIR/record-during.json"
check "the final record replaces it" jqt '.status == "done"' "$(record)"
first_lines="$(wc -l <"$SEC/2026-12-16.log" | tr -d ' ')"
run_sec
check "a second run the same day appends to the log" eq "$([ "$(wc -l <"$SEC/2026-12-16.log" | tr -d ' ')" -gt "$first_lines" ] && echo y)" y
check "the first run's lines are still there" eq "$(grep -c 'security: audited o/app' "$SEC/2026-12-16.log")" 2
run_sec o/app
check "a single-repo run leaves the fleet record alone" jqt '.status == "done" and (.only // "") == ""' "$(record)"
new_world
mkdir -p "$SEC/lock"
sleep 30 &
live=$!
echo "$live" >"$SEC/lock/pid"
run_sec
check "a second run while one is live exits 3" eq "$RC" 3
check "it says already running" has "$ERR" "already running"
check "it clones nothing" eq "$(clones)" ""
kill "$live" 2>/dev/null || true
wait "$live" 2>/dev/null || true
echo 99999999 >"$SEC/lock/pid"
run_sec
check "a stale lock from a dead run is taken over" eq "$RC" 0
check "the lock is released at the end" missing "$SEC/lock"
mkdir -p "$SEC/lock"
echo $$ >"$SEC/lock/pid"
run_sec --dry-run
check "dry run takes no lock and ignores a held one" eq "$RC" 0

echo "-- detached start"
new_world
run_sec --detach o/app
check "detach exits 0 at once" eq "$RC" 0
check "detach says it started and points at team-status" has "$OUT" "started; see team-status"
for _ in $(seq 1 500); do jq -e '.status == "done"' "$SEC/single/2026-12-16-o__app.json" >/dev/null 2>&1 && break; sleep 0.4; done
jqt '.status == "done"' "$SEC/single/2026-12-16-o__app.json" || sed 's/^/detached.out: /' "$SEC/detached.out" 2>&1
check "the detached run finishes and writes its record" jqt '.status == "done"' "$SEC/single/2026-12-16-o__app.json"
check "the detached run cloned only the repo" eq "$(clones)" "o/app"
check "detach does not use nohup, which fails under a launchd daemon on macOS" lacks "$(cat "$SEC/detached.out" 2>/dev/null)" "can't detach from console"
new_world
PATH="$TMP/failperl:$PATH" run_sec --detach o/app
check "a detach whose launcher cannot start exits 1" eq "$RC" 1
check "it does not say the run started" lacks "$OUT$ERR" "started"
check "it shows why the launcher failed" has "$ERR" "Operation not permitted"
check "nothing ran" eq "$(clones)" ""
new_world
run_sec --detach o/engine
check "detach refuses an out-of-scope repo before starting" eq "$RC" 2
check "nothing is cloned" eq "$(clones)" ""

echo "-- team-status"
new_world
set_reply o__app "$SQLI"
remove_scanner osv-scanner
run_sec
STATUS="$("$REPO/bin/team-status" 2>&1)" || true
check "team-status shows the security run" has "$STATUS" "security  2026-12-16"
check "team-status shows findings by severity" has "$STATUS" "critical=0 high=1 medium=0 low=0"
check "team-status shows the missing scanners" has "$STATUS" "missing: osv-scanner semgrep"
new_world
run_sec
run_sec o/web
STATUS="$("$REPO/bin/team-status" 2>&1)" || true
check "team-status shows the fleet record, not the single-repo run" lacks "$STATUS" "only=o/web"
new_world
STATUS="$("$REPO/bin/team-status" 2>&1)" || true
check "team-status says none yet without a run" has "$STATUS" "security  none yet"

echo "-- source"
check "the script uses the bash shebang" eq "$(head -n 1 "$BIN")" "#!/bin/bash"
check "the script has no comment lines besides the shebang and directives" grep_absent '^[[:space:]]*#[^!]' <(grep -v 'shellcheck' "$BIN")
check "the script never passes ready to gh" grep_absent '--label ready' "$BIN"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

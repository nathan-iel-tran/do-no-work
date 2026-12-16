#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
LIB="$REPO/bin/team-lib.sh"
pass=0
fail=0

check() {
  local name="$1"
  shift
  if "$@"; then
    pass=$((pass + 1))
    echo "ok   $name"
  else
    fail=$((fail + 1))
    echo "FAIL $name"
  fi
}

eq() { [ "$1" = "$2" ]; }
jqt() { jq -e "$@" >/dev/null; }
has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
lacks() { ! has "$1" "$2"; }
rc_is() {
  local want="$1" rc=0
  shift
  "$@" >/dev/null 2>&1 || rc=$?
  [ "$rc" -eq "$want" ]
}

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT
export HOME="$TMP/home"
export TEAM_CONFIG_DIR="$TMP/cfg"
export TEAM_STATE_DIR="$TMP/state"
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_TODAY TEAM_FENCE TEAM_CFG
mkdir -p "$HOME" "$TEAM_CONFIG_DIR"

OUT="" ERR="" RC=0
run() {
  RC=0
  OUT="$("$@" 2>"$TMP/err")" || RC=$?
  ERR="$(cat "$TMP/err")"
}

MIN='{"owners":["o"],"allow_repos":["o/*"],"label_actors":["o"],"engine_repo":"o/engine"}'
write_cfg() { printf '%s\n' "$1" >"$TEAM_CONFIG_DIR/config.json"; }
load_ok() {
  write_cfg "$1"
  team_config_load
}
patch() { jq -c "$1" <<<"$MIN"; }

# shellcheck source=../bin/team-lib.sh
. "$LIB"

echo "-- team_config_load: defaults"
load_ok "$MIN"
check "concurrency defaults to 1" eq "$(team_cfg .concurrency)" 1
check "scheduler defaults to auto" eq "$(team_cfg .scheduler)" auto
check "handoff_ratio defaults to 0.6" eq "$(team_cfg .handoff_ratio)" 0.6
check "max_run_minutes defaults to 90" eq "$(team_cfg .max_run_minutes)" 90
check "stale_after_days defaults to 90" eq "$(team_cfg .stale_after_days)" 90
check "librarian_at defaults to 02:30" eq "$(team_cfg .librarian_at)" 02:30
check "dispatch_every_minutes defaults to 10" eq "$(team_cfg .dispatch_every_minutes)" 10
check "context_window_tokens defaults to 200000" eq "$(team_cfg .context_window_tokens)" 200000
check "deny_repos defaults to empty" eq "$(team_cfg '.deny_repos | length')" 0
check "eng_allowed_tools defaults to empty" eq "$(team_cfg '.eng_allowed_tools | length')" 0
check "memory_index defaults to empty" eq "$(team_cfg .memory_index)" ""
check "reindex_command defaults to empty" eq "$(team_cfg .reindex_command)" ""
check "given value kept" eq "$(team_cfg '.owners[0]')" o
load_ok "$(patch '. + {concurrency: 3, handoff_ratio: 0.5}')"
check "override concurrency" eq "$(team_cfg .concurrency)" 3
check "override handoff_ratio" eq "$(team_cfg .handoff_ratio)" 0.5
check "TEAM_CFG is exported" bash -c '[ -n "${TEAM_CFG:-}" ]'
load_ok "$MIN"

echo "-- team_config_load: rejections"
write_cfg "$(patch '. + {bogus: 1}')"
run team_config_load
check "unknown key exits 2" eq "$RC" 2
check "unknown key names the key" has "$ERR" 'team: config: unknown key "bogus"'

reject() {
  write_cfg "$2"
  run team_config_load
  check "$1 exits 2" eq "$RC" 2
  check "$1 message prefix" has "$ERR" "team: config: $3"
}
reject "owners as string" "$(patch '.owners = "o"')" owners
reject "owners empty" "$(patch '.owners = []')" owners
reject "owners with number" "$(patch '.owners = [1]')" owners
reject "allow_repos empty" "$(patch '.allow_repos = []')" allow_repos
reject "allow_repos entry without slash" "$(patch '.allow_repos = ["justname"]')" allow_repos
reject "allow_repos entry with two slashes" "$(patch '.allow_repos = ["a/b/c"]')" allow_repos
reject "label_actors empty" "$(patch '.label_actors = []')" label_actors
reject "label_actors empty string" "$(patch '.label_actors = [""]')" label_actors
reject "engine_repo missing" "$(patch 'del(.engine_repo)')" "engine_repo is required"
reject "engine_repo without slash" "$(patch '.engine_repo = "engine"')" engine_repo
reject "engine_repo glob" "$(patch '.engine_repo = "o/*"')" engine_repo
reject "engine_repo number" "$(patch '.engine_repo = 5')" engine_repo
reject "deny_repos not array" "$(patch '.deny_repos = "o/x"')" deny_repos
reject "deny_repos bad entry" "$(patch '.deny_repos = ["nope"]')" deny_repos
reject "deny_repos partial glob" "$(patch '.deny_repos = ["o/priv-*"]')" deny_repos
reject "concurrency string" "$(patch '.concurrency = "2"')" concurrency
reject "concurrency zero" "$(patch '.concurrency = 0')" concurrency
reject "concurrency fraction" "$(patch '.concurrency = 1.5')" concurrency
reject "dispatch_every_minutes zero" "$(patch '.dispatch_every_minutes = 0')" dispatch_every_minutes
reject "max_run_minutes negative" "$(patch '.max_run_minutes = -1')" max_run_minutes
reject "context_window_tokens string" "$(patch '.context_window_tokens = "big"')" context_window_tokens
reject "stale_after_days zero" "$(patch '.stale_after_days = 0')" stale_after_days
reject "handoff_ratio zero" "$(patch '.handoff_ratio = 0')" handoff_ratio
reject "handoff_ratio above one" "$(patch '.handoff_ratio = 1.5')" handoff_ratio
reject "handoff_ratio string" "$(patch '.handoff_ratio = "0.6"')" handoff_ratio
reject "scheduler unknown" "$(patch '.scheduler = "windows"')" scheduler
reject "librarian_at hour 25" "$(patch '.librarian_at = "25:00"')" librarian_at
reject "librarian_at no colon" "$(patch '.librarian_at = "0230"')" librarian_at
reject "eng_allowed_tools number" "$(patch '.eng_allowed_tools = [1]')" eng_allowed_tools
reject "eng_allowed_tools string" "$(patch '.eng_allowed_tools = "Read"')" eng_allowed_tools
reject "memory_index number" "$(patch '.memory_index = 3')" memory_index
reject "daily_log null" "$(patch '.daily_log = null')" daily_log
reject "reindex_command array" "$(patch '.reindex_command = ["x"]')" reindex_command
reject "invalid JSON" '{"owners": [' "invalid JSON"
reject "top level array" '[]' "top level must be a JSON object"
reject "empty file" '' "invalid JSON"

echo "-- team_config_load: missing file"
rm -f "$TEAM_CONFIG_DIR/config.json"
run team_config_load
check "missing config exits 2" eq "$RC" 2
check "missing config message prefix" has "$ERR" "team: config:"
check "missing config points at examples/team/" has "$ERR" "examples/team/"
check "missing config names the file" has "$ERR" "$TEAM_CONFIG_DIR/config.json"

echo "-- team_config_load: config dir default and export"
(
  unset TEAM_CONFIG_DIR
  export XDG_CONFIG_HOME="$TMP/xdg"
  mkdir -p "$XDG_CONFIG_HOME/do-no-work/team"
  printf '%s\n' "$MIN" >"$XDG_CONFIG_HOME/do-no-work/team/config.json"
  team_config_load
  [ "$TEAM_CONFIG_DIR" = "$XDG_CONFIG_HOME/do-no-work/team" ]
) && xdg_rc=0 || xdg_rc=$?
check "XDG_CONFIG_HOME config dir used when TEAM_CONFIG_DIR unset" eq "$xdg_rc" 0
(
  unset TEAM_CONFIG_DIR XDG_CONFIG_HOME
  mkdir -p "$HOME/.config/do-no-work/team"
  printf '%s\n' "$MIN" >"$HOME/.config/do-no-work/team/config.json"
  team_config_load
  [ "$TEAM_CONFIG_DIR" = "$HOME/.config/do-no-work/team" ]
) && home_rc=0 || home_rc=$?
check "HOME/.config config dir used when nothing is set" eq "$home_rc" 0

echo "-- team_cfg"
unset TEAM_CFG
run team_cfg .concurrency
check "team_cfg before load fails" eq "$RC" 2
check "team_cfg before load explains" has "$ERR" "not loaded"
load_ok "$MIN"
run team_cfg .nothing_here
check "team_cfg on a missing path fails" eq "$RC" 1
check "team_cfg on a missing path says so" has "$ERR" ".nothing_here"
check "team_cfg prints array elements per line" eq "$(team_cfg '.owners[]')" o

echo "-- examples/team"
check "examples/team/chief.md exists" test -s "$REPO/examples/team/chief.md"
check "examples/team/lessons/README.md exists" test -s "$REPO/examples/team/lessons/README.md"
check "lesson README documents last_verified" grep -q last_verified "$REPO/examples/team/lessons/README.md"
check "lesson README documents stale" grep -q 'stale: true' "$REPO/examples/team/lessons/README.md"
check "example config uses placeholder owner only" grep -q example-owner "$REPO/examples/team/config.json"
mkdir -p "$TMP/ex"
cp "$REPO/examples/team/config.json" "$TMP/ex/config.json"
(
  export TEAM_CONFIG_DIR="$TMP/ex"
  team_config_load
  [ "$(jq -S 'keys' "$TMP/ex/config.json")" = "$(jq -S 'keys' <<<"$TEAM_CFG")" ]
) && ex_rc=0 || ex_rc=$?
check "example config loads and lists every key" eq "$ex_rc" 0
check "example config denies its own engine repo" bash -c "
  . '$LIB'
  TEAM_CONFIG_DIR='$TMP/ex' team_config_load
  ! team_repo_allowed example-owner/do-no-work"
check "example config denies its deny_repos entry" bash -c "
  . '$LIB'
  TEAM_CONFIG_DIR='$TMP/ex' team_config_load
  ! team_repo_allowed example-owner/secrets"
check "example config allows a plain repo" bash -c "
  . '$LIB'
  TEAM_CONFIG_DIR='$TMP/ex' team_config_load
  team_repo_allowed example-owner/app"

echo "-- team_repo_allowed"
load_ok '{"owners":["o","p"],"allow_repos":["o/*","P/Exact"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine"}'
check "owner glob allows a repo" team_repo_allowed o/app
check "exact entry allows its repo" team_repo_allowed p/exact
check "exact entry is case-insensitive" team_repo_allowed P/EXACT
check "owner glob is case-insensitive" team_repo_allowed O/App
check "other repo of an exact-only owner is denied" rc_is 1 team_repo_allowed p/other
check "unlisted owner is denied" rc_is 1 team_repo_allowed z/app
check "engine repo under an allowed glob is denied" rc_is 1 team_repo_allowed o/engine
check "engine repo match is case-insensitive" rc_is 1 team_repo_allowed O/ENGINE
check "deny_repos exact entry is denied" rc_is 1 team_repo_allowed o/secrets
check "deny_repos is case-insensitive" rc_is 1 team_repo_allowed O/Secrets
check "malformed argument exits 2" rc_is 2 team_repo_allowed notarepo
check "empty argument exits 2" rc_is 2 team_repo_allowed ""
check "three-part argument exits 2" rc_is 2 team_repo_allowed a/b/c

load_ok '{"owners":["o"],"allow_repos":["o/*"],"deny_repos":["o/*"],"label_actors":["o"],"engine_repo":"o/engine"}'
check "deny owner glob beats allow glob" rc_is 1 team_repo_allowed o/app
load_ok '{"owners":["o"],"allow_repos":["o/engine","o/secrets"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine"}'
check "explicit allow cannot override engine_repo" rc_is 1 team_repo_allowed o/engine
check "explicit allow cannot override deny_repos" rc_is 1 team_repo_allowed o/secrets
unset TEAM_CFG
check "no config loaded exits 2" rc_is 2 team_repo_allowed o/app

echo "-- team_repo_allowed: private config repo"
load_ok '{"owners":["o"],"allow_repos":["o/*"],"label_actors":["o"],"engine_repo":"o/engine"}'
check "non-git config dir imposes no denial" team_repo_allowed o/team-config
git init -q "$TEAM_CONFIG_DIR" >/dev/null 2>&1
check "git config dir without origin imposes no denial" team_repo_allowed o/team-config
cfg_origin() { git -C "$TEAM_CONFIG_DIR" remote remove origin 2>/dev/null || true; git -C "$TEAM_CONFIG_DIR" remote add origin "$1"; }
cfg_origin https://github.com/o/team-config
check "https origin denies the config repo" rc_is 1 team_repo_allowed o/team-config
check "https origin leaves other repos allowed" team_repo_allowed o/app
cfg_origin https://github.com/o/team-config.git
check "https .git origin denies the config repo" rc_is 1 team_repo_allowed o/team-config
cfg_origin git@github.com:o/team-config.git
check "scp-style ssh origin denies the config repo" rc_is 1 team_repo_allowed o/team-config
cfg_origin ssh://git@github.com/o/team-config.git
check "ssh:// origin denies the config repo" rc_is 1 team_repo_allowed o/team-config
cfg_origin https://x-access-token:TOKEN@github.com/o/team-config.git
check "origin with credentials denies the config repo" rc_is 1 team_repo_allowed o/team-config
cfg_origin https://github.com/O/Team-Config
check "config repo denial is case-insensitive" rc_is 1 team_repo_allowed o/team-config
cfg_origin https://github.com/o/team-config/
check "trailing slash origin denies the config repo" rc_is 1 team_repo_allowed o/team-config
cfg_origin https://example.com/o/team-config
check "non-GitHub origin imposes no denial" team_repo_allowed o/team-config
load_ok '{"owners":["o"],"allow_repos":["o/team-config"],"label_actors":["o"],"engine_repo":"o/engine"}'
cfg_origin https://github.com/o/team-config
check "explicit allow cannot override the config repo" rc_is 1 team_repo_allowed o/team-config
git -C "$TEAM_CONFIG_DIR" remote remove origin
load_ok "$MIN"

echo "-- team_state_dir and team_state_path"
check "state path honours TEAM_STATE_DIR" eq "$(team_state_path)" "$TEAM_STATE_DIR"
check "state path does not create the directory" test ! -e "$TEAM_STATE_DIR"
check "state dir prints the path" eq "$(team_state_dir)" "$TEAM_STATE_DIR"
check "state dir creates the directory" test -d "$TEAM_STATE_DIR"
check "state dir default uses XDG_STATE_HOME" eq "$(TEAM_STATE_DIR='' XDG_STATE_HOME="$TMP/xs" team_state_path)" "$TMP/xs/do-no-work/team"
check "state dir default uses HOME/.local/state" eq "$(TEAM_STATE_DIR='' team_state_path)" "$HOME/.local/state/do-no-work/team"
check "state dir creation failure is reported" bash -c "
  . '$LIB'
  : >'$TMP/afile'
  ! TEAM_STATE_DIR='$TMP/afile/sub' team_state_dir 2>'$TMP/serr' && grep -q 'team:' '$TMP/serr'"

echo "-- team_key"
check "key joins owner repo and number" eq "$(team_key o/r 12)" o__r__12
check "key keeps dots and dashes" eq "$(team_key my-org/my.repo-x 3)" my-org__my.repo-x__3
check "key rejects a non-numeric issue" rc_is 1 team_key o/r x
check "key rejects a malformed repo" rc_is 1 team_key notarepo 1
check "key rejects path traversal" rc_is 1 team_key ../x/y 1

echo "-- team_lock"
LOCK="$TEAM_STATE_DIR/lock"
old=200001010000
check "acquire on a free lock succeeds" team_lock_acquire
check "lock records our pid" eq "$(cat "$LOCK/pid")" "$$"
run team_lock_acquire
check "second acquire fails with 1" eq "$RC" 1
check "second acquire says the lock is held" has "$ERR" "lock held"
check "release by the holder succeeds" team_lock_release
check "release removes the lock" test ! -e "$LOCK"
check "release with no lock succeeds" team_lock_release
check "acquire after release succeeds" team_lock_acquire
team_lock_release

mkdir "$LOCK"
( : ) &
dead=$!
wait "$dead"
echo "$dead" >"$LOCK/pid"
check "young lock with a dead pid is kept" rc_is 1 team_lock_acquire
touch -t "$old" "$LOCK"
check "old lock with a dead pid is replaced" team_lock_acquire
check "replaced lock records our pid" eq "$(cat "$LOCK/pid")" "$$"
team_lock_release

mkdir "$LOCK"
sleep 30 &
live=$!
echo "$live" >"$LOCK/pid"
touch -t "$old" "$LOCK"
check "old lock with a live pid is kept" rc_is 1 team_lock_acquire
check "kept lock still names the live pid" eq "$(cat "$LOCK/pid")" "$live"
run team_lock_release
check "release of another process's lock fails" eq "$RC" 1
check "release of another process's lock keeps it" test -d "$LOCK"
kill "$live"
wait "$live" 2>/dev/null || true
rm -rf "$LOCK"

mkdir "$LOCK"
touch -t "$old" "$LOCK"
check "old lock without a pid file is replaced" team_lock_acquire
team_lock_release
mkdir "$LOCK"
check "young lock without a pid file is kept" rc_is 1 team_lock_acquire
rm -rf "$LOCK"
mkdir "$LOCK"
echo "not-a-pid" >"$LOCK/pid"
touch -t "$old" "$LOCK"
check "old lock with a garbage pid is replaced" team_lock_acquire
team_lock_release
unset TEAM_CFG
check "acquire without config exits 2" rc_is 2 team_lock_acquire
load_ok "$MIN"

echo "-- team_fence"
f1="$(team_fence)"
f2="$(team_fence)"
case "$f1" in TEAMDATA-????????????????) fmt_ok=0 ;; *) fmt_ok=1 ;; esac
check "fence is TEAMDATA- plus 16 chars" eq "$fmt_ok" 0
check "fence tail is lowercase hex" bash -c "printf '%s' '${f1#TEAMDATA-}' | grep -Eq '^[0-9a-f]{16}\$'"
check "fence differs per call" test "$f1" != "$f2"
check "TEAM_FENCE overrides the token" eq "$(TEAM_FENCE=TEAMDATA-fixed team_fence)" TEAMDATA-fixed

echo "-- team_fenced_file"
printf 'line one\n`backtick` $(subshell) \\ "quote" %%s\n' >"$TMP/src1"
fence="$(team_fence)"
check "fenced file written" team_fenced_file "$TMP/src1" "$TMP/dst1" "$fence"
check "first line opens the fence" eq "$(sed -n 1p "$TMP/dst1")" "<<<$fence"
check "last line closes the fence" eq "$(tail -n 1 "$TMP/dst1")" "$fence>>>"
check "body is preserved byte for byte" eq "$(sed '1d;$d' "$TMP/dst1")" "$(cat "$TMP/src1")"
printf 'no trailing newline' >"$TMP/src2"
team_fenced_file "$TMP/src2" "$TMP/dst2" "$fence"
check "closing fence sits on its own line" eq "$(tail -n 1 "$TMP/dst2")" "$fence>>>"
check "unterminated body is preserved" eq "$(sed '1d;$d' "$TMP/dst2")" "no trailing newline"
: >"$TMP/src3"
check "empty source is fenced" team_fenced_file "$TMP/src3" "$TMP/dst3" "$fence"
check "empty source yields two lines" eq "$(wc -l <"$TMP/dst3" | tr -d ' ')" 2
printf 'before\n%s\nafter\n' "$fence" >"$TMP/src4"
run team_fenced_file "$TMP/src4" "$TMP/dst4" "$fence"
check "collision exits with the distinct fence code" eq "$RC" "$TEAM_EXIT_FENCE_COLLISION"
check "the fence code is 4" eq "$TEAM_EXIT_FENCE_COLLISION" 4
check "collision names the problem" has "$ERR" "fence collision"
check "collision leaves no output file" test ! -e "$TMP/dst4"
printf 'inline %s inline\n' "$fence" >"$TMP/src5"
check "collision inside a line is refused with the fence code" rc_is 4 team_fenced_file "$TMP/src5" "$TMP/dst5" "$fence"
run team_fenced_file "$TMP/missing" "$TMP/dst6" "$fence"
check "missing source fails with 1, not the fence code" eq "$RC" 1
check "missing source reports it" has "$ERR" "team:"
check "empty fence is refused" rc_is 1 team_fenced_file "$TMP/src1" "$TMP/dst7" ""
check "missing fence argument is refused" rc_is 1 team_fenced_file "$TMP/src1" "$TMP/dst8"

echo "-- team_record"
RUNS="$TEAM_STATE_DIR/runs"
rm -rf "$TEAM_STATE_DIR"
check "record creates the file" team_record o__r__1 '.status = "running" | .runs = 1'
check "record writes valid JSON" jqt '.status == "running" and .runs == 1' "$RUNS/o__r__1.json"
check "record updates in place" team_record o__r__1 '.runs += 1 | .pr = $u' --arg u https://example.test/pr/1
check "record keeps other fields" jqt '.status == "running" and .runs == 2' "$RUNS/o__r__1.json"
check "record passes jq arguments" jqt '.pr == "https://example.test/pr/1"' "$RUNS/o__r__1.json"
check "record passes --argjson" team_record o__r__1 '.n = $n' --argjson n 7
check "argjson value is typed" jqt '.n == 7' "$RUNS/o__r__1.json"
check "no temp files left behind" eq "$(find "$RUNS" -name "*tmp*" | wc -l | tr -d " ")" 0
before="$(cat "$RUNS/o__r__1.json")"
run team_record o__r__1 '.x = ('
check "invalid filter fails with 1" eq "$RC" 1
check "invalid filter reports the key" has "$ERR" "o__r__1"
check "invalid filter leaves the record untouched" eq "$(cat "$RUNS/o__r__1.json")" "$before"
check "invalid filter leaves no temp files" eq "$(find "$RUNS" -name "*tmp*" | wc -l | tr -d " ")" 0
run team_record o__r__1 'empty'
check "filter with no output fails" eq "$RC" 1
check "filter with no output leaves the record untouched" eq "$(cat "$RUNS/o__r__1.json")" "$before"
check "key with a slash is refused" rc_is 1 team_record ../escape '.a = 1'
check "empty key is refused" rc_is 1 team_record "" '.a = 1'
check "refused key writes nothing outside runs" test ! -e "$TEAM_STATE_DIR/escape.json"
check "second key is independent" team_record o__r__2 '.status = "pr"'
check "second key content" jqt '.status == "pr"' "$RUNS/o__r__2.json"
printf 'not json' >"$RUNS/o__r__3.json"
check "corrupt record is an error" rc_is 1 team_record o__r__3 '.a = 1'
check "corrupt record is left as found" eq "$(cat "$RUNS/o__r__3.json")" "not json"

echo "-- team_log"
run team_log hello world
check "log writes nothing to stdout" eq "$OUT" ""
check "log line is UTC ISO timestamp then message" bash -c "printf '%s' '$ERR' | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z hello world\$'"
run team_log
check "log with no message still writes a timestamp line" bash -c "printf '%s' '$ERR' | grep -Eq '^[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z \$'"

echo "-- team_expand_path"
tilde_path="$(printf '\176/notes/x.md')"
check "tilde slash expands to HOME" eq "$(team_expand_path "$tilde_path")" "$HOME/notes/x.md"
check "bare tilde expands to HOME" eq "$(team_expand_path '~')" "$HOME"
check "absolute path unchanged" eq "$(team_expand_path /etc/x)" /etc/x
check "relative path unchanged" eq "$(team_expand_path rel/x)" rel/x
check "other-user tilde unchanged" eq "$(team_expand_path '~other/x')" '~other/x'
check "tilde mid-path unchanged" eq "$(team_expand_path 'a/~/b')" 'a/~/b'
check "empty path stays empty" eq "$(team_expand_path '')" ""

echo "-- team_today"
check "TEAM_TODAY overrides the date" eq "$(TEAM_TODAY=2026-12-16 team_today)" 2026-12-16
check "today defaults to the local date" eq "$(team_today)" "$(date +%Y-%m-%d)"
run env TEAM_TODAY=16/12/2026 bash -c ". '$LIB'; team_today"
check "malformed TEAM_TODAY fails" eq "$RC" 1
check "malformed TEAM_TODAY explains" has "$ERR" "TEAM_TODAY"

echo "-- sourcing"
check "sourcing prints nothing and leaves shell options alone" bash -c "
  set -u
  out=\$(. '$LIB' 2>&1)
  [ -z \"\$out\" ]
  case \$- in *e*) exit 1 ;; esac"
check "lib is not executable" test ! -x "$LIB"
check "lib uses the bash shebang" eq "$(head -n 1 "$LIB")" "#!/bin/bash"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

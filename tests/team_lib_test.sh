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
unset XDG_CONFIG_HOME XDG_STATE_HOME TEAM_TODAY TEAM_NOW TEAM_FENCE TEAM_CFG
mkdir -p "$HOME" "$TEAM_CONFIG_DIR" "$HOME/.claude/agents"
: >"$HOME/.claude/agents/designer.md"
export TEAM_AGENTS_DIR="$HOME/.claude/agents"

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
check "miner_at defaults to 03:30" eq "$(team_cfg .miner_at)" 03:30
check "dispatch_every_minutes defaults to 10" eq "$(team_cfg .dispatch_every_minutes)" 10
check "context_window_tokens defaults to 200000" eq "$(team_cfg .context_window_tokens)" 200000
check "deny_repos defaults to empty" eq "$(team_cfg '.deny_repos | length')" 0
check "eng_allowed_tools defaults to empty" eq "$(team_cfg '.eng_allowed_tools | length')" 0
check "eng_env defaults to empty" eq "$(team_cfg '.eng_env | length')" 0
check "allow_unsandboxed_checks defaults to false" eq "$(team_cfg '.allow_unsandboxed_checks')" false
check "eng_sandbox_domains defaults to empty" eq "$(team_cfg '.eng_sandbox_domains | length')" 0
check "eng_sandbox_allow_read defaults to empty" eq "$(team_cfg '.eng_sandbox_allow_read | length')" 0
check "eng_app_id_command defaults to a file under the engineer-app directory" has "$(team_cfg .eng_app_id_command)" 'do-no-work/engineer-app/app-id'
check "eng_app_key_command defaults to a file under the engineer-app directory" has "$(team_cfg .eng_app_key_command)" 'do-no-work/engineer-app/private-key.pem'
check "memory_index defaults to empty" eq "$(team_cfg .memory_index)" ""
check "allow_topic defaults to empty" eq "$(team_cfg .allow_topic)" ""
check "reindex_command defaults to empty" eq "$(team_cfg .reindex_command)" ""
check "chief_answers defaults to true" eq "$(team_cfg .chief_answers)" true
check "reap_on_exit defaults to false" eq "$(team_cfg .reap_on_exit)" false
check "cross_host_claims defaults to false" eq "$(team_cfg .cross_host_claims)" false
check "claim_stale_minutes defaults to 45" eq "$(team_cfg .claim_stale_minutes)" 45
check "chief_answer_seconds defaults to 300" eq "$(team_cfg .chief_answer_seconds)" 300
check "librarian_timeout_seconds defaults to 1800" eq "$(team_cfg .librarian_timeout_seconds)" 1800
check "given value kept" eq "$(team_cfg '.owners[0]')" o
for topic in claude-team a a1-b2 "$(printf 'a%.0s' $(seq 1 50))"; do
  load_ok "$(patch ".allow_topic = \"$topic\"")"
  check "allow_topic $topic accepted" eq "$(team_cfg .allow_topic)" "$topic"
done
load_ok "$(patch '. + {concurrency: 3, handoff_ratio: 0.5}')"
check "override concurrency" eq "$(team_cfg .concurrency)" 3
check "override handoff_ratio" eq "$(team_cfg .handoff_ratio)" 0.5
load_ok "$(patch '. + {chief_answers: false, chief_answer_seconds: 5}')"
check "override chief_answers false" eq "$(team_cfg .chief_answers)" false
check "override chief_answer_seconds" eq "$(team_cfg .chief_answer_seconds)" 5
check "TEAM_CFG is exported" bash -c '[ -n "${TEAM_CFG:-}" ]'
load_ok "$MIN"

echo "-- team_cfg: top-level scalars read without jq"
same=1
while IFS= read -r key; do
  [ "$(team_cfg ".$key")" = "$(jq -r ".$key" <<<"$TEAM_CFG")" ] || { same=0; echo "differs: $key"; }
done < <(jq -r 'to_entries[] | select(.value != null) | .key' <<<"$TEAM_CFG")
check "every top-level key reads as jq -r prints it" eq "$same" 1
mkdir -p "$TMP/jqlog"
printf '#!/bin/bash\necho "$*" >>"%s/jqlog/calls"\nexec %s "$@"\n' "$TMP" "$(command -v jq)" >"$TMP/jqlog/jq"
chmod +x "$TMP/jqlog/jq"
: >"$TMP/jqlog/calls"
PATH="$TMP/jqlog:$PATH" team_cfg .concurrency >/dev/null
PATH="$TMP/jqlog:$PATH" team_cfg .engine_repo >/dev/null
PATH="$TMP/jqlog:$PATH" team_cfg .allow_unsandboxed_checks >/dev/null
check "a scalar key runs no jq" eq "$(wc -l <"$TMP/jqlog/calls" | tr -d ' ')" 0
PATH="$TMP/jqlog:$PATH" team_cfg '.owners[0]' >/dev/null
check "an expression still runs jq" eq "$(wc -l <"$TMP/jqlog/calls" | tr -d ' ')" 1
: >"$TMP/jqlog/calls"
PATH="$TMP/jqlog:$PATH" team_cfg .Concurrency >/dev/null 2>&1 || true
check "an upper-case key goes to jq" eq "$(wc -l <"$TMP/jqlog/calls" | tr -d ' ')" 1
check "an object value comes from jq" eq "$(team_cfg .knowledge | jq -c type)" '"object"'
run team_cfg .no_such_key
check "a missing key still fails" eq "$RC" 1
check "a missing key still names the path" has "$ERR" "cannot read .no_such_key"
run team_cfg .team_identity
check "a null value still fails" eq "$RC $(jq -c .team_identity <<<"$TEAM_CFG")" "1 null"
saved="$TEAM_CFG"
TEAM_CFG="$(jq -c '.concurrency = 7' <<<"$saved")"
check "a TEAM_CFG changed after load is read, not the loaded copy" eq "$(team_cfg .concurrency)" 7
TEAM_CFG="$saved"
check "the loaded copy is used again once TEAM_CFG matches" eq "$(team_cfg .concurrency)" 1
load_ok "$(patch '.memory_index = "a\nb"')"
check "a value with a newline reads as jq prints it" eq "$(team_cfg .memory_index)" "$(printf 'a\nb')"
load_ok "$(patch '.memory_index = "a\tb"')"
check "a value with a tab reads as jq prints it" eq "$(team_cfg .memory_index)" "$(printf 'a\tb')"
load_ok "$(patch '.allow_topic = "x" | .concurrency = 2')"
check "a reload replaces the cached values" eq "$(team_cfg .concurrency) $(team_cfg .allow_topic)" "2 x"
for roles in '"{}"' '"x"' '[]'; do
  write_cfg "$(patch ".roles = $roles")"
  run team_config_load
  check "roles $roles: rejected" eq "$RC" 2
  check "roles $roles: says roles must be an object" has "$ERR" "roles must be an object"
done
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
reject "miner_at hour 25" "$(patch '.miner_at = "25:00"')" miner_at
reject "miner_at no colon" "$(patch '.miner_at = "0330"')" miner_at
reject "miner_at number" "$(patch '.miner_at = 330')" miner_at
reject "eng_allowed_tools number" "$(patch '.eng_allowed_tools = [1]')" eng_allowed_tools
reject "eng_allowed_tools string" "$(patch '.eng_allowed_tools = "Read"')" eng_allowed_tools
reject "eng_env string" "$(patch '.eng_env = "FOO"')" eng_env
reject "eng_env number" "$(patch '.eng_env = [1]')" eng_env
reject "eng_env name with a space" "$(patch '.eng_env = ["A B"]')" eng_env
reject "eng_env name with a leading digit" "$(patch '.eng_env = ["1A"]')" eng_env
reject "eng_env lone star" "$(patch '.eng_env = ["*"]')" eng_env
reject "eng_env star in the middle" "$(patch '.eng_env = ["A*B"]')" eng_env
reject "eng_env empty string" "$(patch '.eng_env = [""]')" eng_env
reject "allow_unsandboxed_checks string" "$(patch '.allow_unsandboxed_checks = "yes"')" allow_unsandboxed_checks
reject "allow_unsandboxed_checks number" "$(patch '.allow_unsandboxed_checks = 1')" allow_unsandboxed_checks
reject "eng_sandbox_domains string" "$(patch '.eng_sandbox_domains = "a.com"')" eng_sandbox_domains
reject "eng_sandbox_domains with a scheme" "$(patch '.eng_sandbox_domains = ["https://a.com"]')" eng_sandbox_domains
reject "eng_sandbox_domains with a path" "$(patch '.eng_sandbox_domains = ["a.com/x"]')" eng_sandbox_domains
reject "eng_sandbox_domains lone star" "$(patch '.eng_sandbox_domains = ["*"]')" eng_sandbox_domains
reject "eng_sandbox_domains with a space" "$(patch '.eng_sandbox_domains = ["a b.com"]')" eng_sandbox_domains
reject "eng_sandbox_allow_read relative" "$(patch '.eng_sandbox_allow_read = ["foo/bar"]')" eng_sandbox_allow_read
reject "eng_sandbox_allow_read number" "$(patch '.eng_sandbox_allow_read = [1]')" eng_sandbox_allow_read
reject "eng_sandbox_allow_read with a space" "$(patch '.eng_sandbox_allow_read = ["~/a b"]')" eng_sandbox_allow_read
load_ok "$(patch '.eng_sandbox_domains = ["registry.example.com", "*.corp.example"] | .eng_sandbox_allow_read = ["~/.npmrc", "/opt/creds"]')"
check "eng_sandbox_domains accepts hosts and wildcard hosts" eq "$(team_cfg '.eng_sandbox_domains | join(" ")')" 'registry.example.com *.corp.example'
# shellcheck disable=SC2088 # the config holds the literal ~/ prefix
check "eng_sandbox_allow_read accepts home and absolute paths" eq "$(team_cfg '.eng_sandbox_allow_read | join(" ")')" '~/.npmrc /opt/creds'
load_ok "$(patch '.allow_unsandboxed_checks = true')"
check "allow_unsandboxed_checks accepts true" eq "$(team_cfg '.allow_unsandboxed_checks')" true
load_ok "$(patch '.eng_env = ["GH_TOKEN","FAKE*","HTTPS_PROXY"]')"
check "eng_env accepts names and a prefix glob" eq "$(team_cfg '.eng_env | join(" ")')" 'GH_TOKEN FAKE* HTTPS_PROXY'
for grant in '~/.config' '~/.config/' '~/.config/gh' '~/.config/gh/' '~/.config/gh/hosts.yml'; do
  reject "eng_sandbox_allow_read $grant would reopen the gh login" "$(patch ".eng_sandbox_allow_read = [\"$grant\"]")" eng_sandbox_allow_read
done
load_ok "$(patch '.eng_sandbox_allow_read = ["~/.config/ghost", "~/.config/git"]')"
check "eng_sandbox_allow_read accepts siblings of the gh directory" eq "$(team_cfg '.eng_sandbox_allow_read | length')" 2
check "the default key command reads under a directory the engineer sandbox hides" has "$(team_cfg .eng_app_key_command)" '"$HOME/.config/do-no-work/engineer-app/'
check "and ~/.config is one of those directories" has " $TEAM_HIDE_DIRS " ' .config '
reject "eng_app_id_command array" "$(patch '.eng_app_id_command = ["x"]')" eng_app_id_command
reject "eng_app_id_command empty" "$(patch '.eng_app_id_command = ""')" eng_app_id_command
reject "eng_app_key_command number" "$(patch '.eng_app_key_command = 1')" eng_app_key_command
reject "eng_app_key_command empty" "$(patch '.eng_app_key_command = ""')" eng_app_key_command
load_ok "$(patch '.eng_app_id_command = "id-cmd" | .eng_app_key_command = "key-cmd"')"
check "eng_app commands accept a string" eq "$(team_cfg '.eng_app_id_command + "," + .eng_app_key_command')" 'id-cmd,key-cmd'
reject "memory_index number" "$(patch '.memory_index = 3')" memory_index
reject "daily_log null" "$(patch '.daily_log = null')" daily_log
reject "reindex_command array" "$(patch '.reindex_command = ["x"]')" reindex_command
reject "allow_topic number" "$(patch '.allow_topic = 5')" allow_topic
reject "allow_topic empty string" "$(patch '.allow_topic = ""')" allow_topic
reject "allow_topic uppercase" "$(patch '.allow_topic = "Claude-Team"')" allow_topic
reject "allow_topic with a space" "$(patch '.allow_topic = "claude team"')" allow_topic
reject "allow_topic with a comma" "$(patch '.allow_topic = "a,b"')" allow_topic
reject "allow_topic with a leading hyphen" "$(patch '.allow_topic = "-claude"')" allow_topic
reject "allow_topic with a slash" "$(patch '.allow_topic = "o/claude"')" allow_topic
reject "chief_answers string" "$(patch '.chief_answers = "yes"')" chief_answers
reject "chief_answers number" "$(patch '.chief_answers = 1')" chief_answers
reject "chief_answers null" "$(patch '.chief_answers = null')" chief_answers
reject "reap_on_exit string" "$(patch '.reap_on_exit = "yes"')" reap_on_exit
reject "cross_host_claims string" "$(patch '.cross_host_claims = "yes"')" cross_host_claims
reject "claim_stale_minutes zero" "$(patch '.claim_stale_minutes = 0')" claim_stale_minutes
reject "claim_stale_minutes fraction" "$(patch '.claim_stale_minutes = 1.5')" claim_stale_minutes
reject "claim_stale_minutes string" "$(patch '.claim_stale_minutes = "45"')" claim_stale_minutes
reject "chief_answer_seconds zero" "$(patch '.chief_answer_seconds = 0')" chief_answer_seconds
reject "chief_answer_seconds fraction" "$(patch '.chief_answer_seconds = 1.5')" chief_answer_seconds
reject "chief_answer_seconds string" "$(patch '.chief_answer_seconds = "300"')" chief_answer_seconds
load_ok "$(patch '. + {librarian_timeout_seconds: 5}')"
check "override librarian_timeout_seconds" eq "$(team_cfg .librarian_timeout_seconds)" 5
load_ok "$MIN"
reject "librarian_timeout_seconds zero" "$(patch '.librarian_timeout_seconds = 0')" librarian_timeout_seconds
reject "librarian_timeout_seconds fraction" "$(patch '.librarian_timeout_seconds = 1.5')" librarian_timeout_seconds
reject "librarian_timeout_seconds string" "$(patch '.librarian_timeout_seconds = "300"')" librarian_timeout_seconds
reject "librarian_timeout_seconds too large" "$(patch '.librarian_timeout_seconds = 86401')" librarian_timeout_seconds
reject "allow_topic of 51 characters" "$(patch ".allow_topic = \"$(printf 'a%.0s' $(seq 1 51))\"")" allow_topic
reject "allow_topic null" "$(patch '.allow_topic = null')" allow_topic
reject "invalid JSON" '{"owners": [' "invalid JSON"
reject "top level array" '[]' "top level must be a JSON object"
reject "empty file" '' "invalid JSON"

echo "-- team_config_load: security"
load_ok "$MIN"
check "security report_dir defaults to security" eq "$(team_cfg .security.report_dir)" security
check "security semgrep_rules defaults to empty" eq "$(team_cfg .security.semgrep_rules)" ""
check "security history_commits defaults to 200" eq "$(team_cfg .security.history_commits)" 200
check "security scan_timeout_seconds defaults to 300" eq "$(team_cfg .security.scan_timeout_seconds)" 300
check "security model_timeout_seconds defaults to 900" eq "$(team_cfg .security.model_timeout_seconds)" 900
load_ok "$(patch '.security = {history_commits: 50}')"
check "a partial security object keeps the other defaults" eq "$(team_cfg .security.report_dir)" security
check "security override applies" eq "$(team_cfg .security.history_commits)" 50
reject "security as string" "$(patch '.security = "on"')" "security must be an object"
reject "security unknown key" "$(patch '.security = {bogus: 1}')" "security.bogus is not a known key"
reject "security report_dir parent" "$(patch '.security = {report_dir: "../x"}')" security.report_dir
reject "security report_dir absolute" "$(patch '.security = {report_dir: "/x"}')" security.report_dir
reject "security report_dir empty" "$(patch '.security = {report_dir: ""}')" security.report_dir
reject "security semgrep_rules relative" "$(patch '.security = {semgrep_rules: "rules"}')" security.semgrep_rules
reject "security history_commits zero" "$(patch '.security = {history_commits: 0}')" security.history_commits
reject "security scan_timeout_seconds zero" "$(patch '.security = {scan_timeout_seconds: 0}')" security.scan_timeout_seconds
reject "security model_timeout_seconds string" "$(patch '.security = {model_timeout_seconds: "9"}')" security.model_timeout_seconds
reject "security model_timeout_seconds too large" "$(patch '.security = {model_timeout_seconds: 86401}')" security.model_timeout_seconds
reject "security history_commits too large" "$(patch '.security = {history_commits: 5001}')" security.history_commits
load_ok "$(patch '.security = {semgrep_rules: "~/rules/semgrep"}')"
check "security semgrep_rules accepts a tilde path" jq -e '.security.semgrep_rules | startswith("~/")' <<<"$TEAM_CFG"

echo "-- team_config_load: team_identity"
load_ok "$MIN"
check "team_identity is unset by default" rc_is 1 team_cfg .team_identity
load_ok "$(patch '.team_identity = {name: "Team Bot", email: "bot@example.com"}')"
check "team_identity name applies" eq "$(team_cfg .team_identity.name)" "Team Bot"
check "team_identity email applies" eq "$(team_cfg .team_identity.email)" "bot@example.com"
reject "team_identity email missing" "$(patch '.team_identity = {name: "Bot"}')" "team_identity.email is required"
reject "team_identity name missing" "$(patch '.team_identity = {email: "b@e.com"}')" "team_identity.name is required"
reject "team_identity unknown key" "$(patch '.team_identity = {name: "B", email: "b@e.com", x: 1}')" "team_identity.x is not a known key"
reject "team_identity as string" "$(patch '.team_identity = "bot"')" "team_identity must be an object"
reject "team_identity as null" "$(patch '.team_identity = null')" "team_identity must be an object"
reject "team_identity as array" "$(patch '.team_identity = []')" "team_identity must be an object"
reject "team_identity name number" "$(patch '.team_identity = {name: 1, email: "b@e.com"}')" "team_identity.name"
reject "team_identity name empty" "$(patch '.team_identity = {name: "", email: "b@e.com"}')" "team_identity.name"
reject "team_identity name angle" "$(patch '.team_identity = {name: "A<B", email: "b@e.com"}')" "team_identity.name"
reject "team_identity name padded" "$(patch '.team_identity = {name: " A", email: "b@e.com"}')" "team_identity.name"
reject "team_identity name newline" "$(patch '.team_identity = {name: "A\nB", email: "b@e.com"}')" "team_identity.name"
reject "team_identity email without at" "$(patch '.team_identity = {name: "B", email: "bot"}')" "team_identity.email"
reject "team_identity email angle" "$(patch '.team_identity = {name: "B", email: "b@e.com>"}')" "team_identity.email"

echo "-- team_config_load: eng_git_identity"
check "eng_git_identity is unset by default" rc_is 1 team_cfg .eng_git_identity
load_ok "$(patch '.eng_git_identity = null')"
check "eng_git_identity null reads as unset" rc_is 1 team_cfg .eng_git_identity
load_ok "$(patch '.eng_git_identity = {name: "Team Bot", email: "bot@example.com"}')"
check "eng_git_identity email applies" eq "$(team_cfg .eng_git_identity.email)" "bot@example.com"
reject "eng_git_identity email missing" "$(patch '.eng_git_identity = {name: "Bot"}')" "eng_git_identity.email is required"
reject "eng_git_identity unknown key" "$(patch '.eng_git_identity = {name: "B", email: "b@e.com", x: 1}')" "eng_git_identity.x is not a known key"
reject "eng_git_identity as string" "$(patch '.eng_git_identity = "bot"')" "eng_git_identity must be an object"
reject "eng_git_identity name newline" "$(patch '.eng_git_identity = {name: "A\nB", email: "b@e.com"}')" "eng_git_identity.name"
reject "eng_git_identity name control" "$(patch '.eng_git_identity = {name: "A\u0007B", email: "b@e.com"}')" "eng_git_identity.name"
reject "eng_git_identity email newline" "$(patch '.eng_git_identity = {name: "B", email: "b@e.com\nx"}')" "eng_git_identity.email"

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
check "example config carries no eng_git_identity object" eq "$(jq -r '.eng_git_identity | type' "$REPO/examples/team/config.json")" null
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
check "example config scopes by the claude-team topic" eq "$(jq -r .allow_topic "$REPO/examples/team/config.json")" claude-team
check "example config allows a repo that carries the topic" bash -c "
  . '$LIB'
  gh() { echo '[{\"fullName\":\"example-owner/app\",\"isArchived\":false}]'; }
  TEAM_CONFIG_DIR='$TMP/ex' team_config_load
  team_scope_init '$TMP/exscope'
  team_repo_allowed example-owner/app"
check "example config refuses a repo without the topic" bash -c "
  . '$LIB'
  gh() { echo '[{\"fullName\":\"example-owner/app\",\"isArchived\":false}]'; }
  TEAM_CONFIG_DIR='$TMP/ex' team_config_load
  team_scope_init '$TMP/exscope2'
  rc=0
  team_repo_allowed example-owner/other || rc=\$?
  [ \"\$rc\" -eq 1 ]"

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

echo "-- team_gh_timed"
FAKE_GH="$TMP/fakegh"
export FAKE_GH
mkdir -p "$TMP/bin" "$FAKE_GH"
cat >"$TMP/bin/gh" <<'GH'
#!/bin/bash
printf '%s\n' "$*" >>"$FAKE_GH/calls.log"
if [ "${1:-}" != search ] || [ "${2:-}" != repos ]; then
  echo "fake gh: unexpected call: $*" >&2
  exit 99
fi
owner="" prev=""
for a in "$@"; do
  if [ "$prev" = --owner ]; then owner="$a"; fi
  prev="$a"
done
if [ -f "$FAKE_GH/sleep-$owner" ]; then sleep "$(cat "$FAKE_GH/sleep-$owner")"; fi
if [ -f "$FAKE_GH/fail-$owner" ]; then
  echo "gh: HTTP 502" >&2
  exit 1
fi
if [ -f "$FAKE_GH/repos-$owner.json" ]; then cat "$FAKE_GH/repos-$owner.json"; else echo '[]'; fi
GH
chmod +x "$TMP/bin/gh"
export PATH="$TMP/bin:$PATH"

fake_reset() {
  rm -rf "$FAKE_GH"
  mkdir -p "$FAKE_GH"
  : >"$FAKE_GH/calls.log"
}
fake_repos() { printf '%s\n' "$2" >"$FAKE_GH/repos-$1.json"; }
fake_fail() { : >"$FAKE_GH/fail-$1"; }
searches() { grep -c '^search repos' "$FAKE_GH/calls.log" || true; }

fake_reset
fake_repos o '[{"fullName":"o/app","isArchived":false}]'
rc=0
team_gh_timed 5 "$TMP/gt.out" search repos --owner o || rc=$?
check "team_gh_timed returns gh's success" eq "$rc" 0
check "team_gh_timed writes stdout to the out file" jqt '.[0].fullName == "o/app"' "$TMP/gt.out"
fake_fail o
rc=0
team_gh_timed 5 "$TMP/gt.out" search repos --owner o || rc=$?
check "team_gh_timed returns gh's failure code" eq "$rc" 1
check "team_gh_timed writes stderr to out.err" grep -q "HTTP 502" "$TMP/gt.out.err"
rm -f "$FAKE_GH/fail-o"
printf '3\n' >"$FAKE_GH/sleep-o"
start="$(date +%s)"
rc=0
team_gh_timed 1 "$TMP/gt.out" search repos --owner o || rc=$?
check "team_gh_timed kills a slow gh with 143" eq "$rc" 143
check "team_gh_timed returns at the limit, not when gh finishes" test "$(($(date +%s) - start))" -lt 3
rc=0
team_gh_timed 0 "$TMP/gt.out" search repos --owner o || rc=$?
check "team_gh_timed with 0 seconds sets no limit" eq "$rc" 0
rc=0
TEAM_DEADLINE=$(($(date +%s) + 1)) team_gh_timed 30 "$TMP/gt.out" search repos --owner o || rc=$?
check "team_gh_timed: a call cut by the deadline returns 124, not 143" eq "$rc" 124
check "team_gh_timed: a call cut by the deadline says the budget is spent" grep -q "time budget spent" "$TMP/gt.out.err"
rc=0
TEAM_DEADLINE=$(($(date +%s) + 60)) team_gh_timed 1 "$TMP/gt.out" search repos --owner o || rc=$?
check "team_gh_timed: a call cut by its own cap still returns 143" eq "$rc" 143

echo "-- team_repo_allowed: topic scope"
TOPIC='"allow_topic":"claude-team"'
TCFG='{"owners":["o","p"],"allow_repos":["o/*","p/*"],"deny_repos":["o/secrets"],"label_actors":["o"],"engine_repo":"o/engine",'"$TOPIC"'}'
SCOPE_N=0
scope_world() {
  SCOPE_N=$((SCOPE_N + 1))
  fake_reset
  fake_repos o '[{"fullName":"o/app","isArchived":false},{"fullName":"o/zed","isArchived":false},{"fullName":"o/old","isArchived":true},{"fullName":"o/secrets","isArchived":false},{"fullName":"o/engine","isArchived":false},{"fullName":"o/team-config","isArchived":false},{"fullName":"o/Mixed","isArchived":false}]'
  fake_repos p '[{"fullName":"p/api","isArchived":false}]'
  load_ok "${1:-$TCFG}"
  team_scope_init "$TMP/scope$SCOPE_N" "${2:-0}"
}
scope_world
check "a repo with the topic is allowed" team_repo_allowed o/app
check "a repo of the second owner with the topic is allowed" team_repo_allowed p/api
check "a repo without the topic is refused with 1" rc_is 1 team_repo_allowed o/other
check "an archived repo with the topic is refused" rc_is 1 team_repo_allowed o/old
check "deny_repos beats the topic" rc_is 1 team_repo_allowed o/secrets
check "engine_repo beats the topic" rc_is 1 team_repo_allowed o/engine
check "the topic match is case-insensitive" team_repo_allowed O/APP
check "GitHub's spelling is matched case-insensitively" team_repo_allowed o/mixed
check "an owner outside owners is refused" rc_is 1 team_repo_allowed z/app
check "the search asked for the topic, the fields and the cap" grep -Fxq 'search repos --owner o --topic claude-team --json fullName,isArchived --limit 1000' "$FAKE_GH/calls.log"
cfg_origin https://github.com/o/team-config
check "the private config repo beats the topic" rc_is 1 team_repo_allowed o/team-config
git -C "$TEAM_CONFIG_DIR" remote remove origin

scope_world
check "a denied repo needs no search" rc_is 1 team_repo_allowed o/secrets
check "the engine repo needs no search" rc_is 1 team_repo_allowed o/engine
check "an unlisted owner needs no search" rc_is 1 team_repo_allowed z/app
check "refusals by the allow rules made no search" eq "$(searches)" 0

scope_world '{"owners":["o"],"allow_repos":["o/*","z/*"],"label_actors":["o"],"engine_repo":"o/engine",'"$TOPIC"'}'
check "an allowed owner missing from owners has no topic repos" rc_is 1 team_repo_allowed z/app
check "only the listed owner was searched" eq "$(searches)" 1

scope_world
for r in app zed old other secrets engine a b c d; do team_repo_allowed "o/$r" >/dev/null 2>&1 || true; done
for r in api x y z; do team_repo_allowed "p/$r" >/dev/null 2>&1 || true; done
check "many calls make one search per owner" eq "$(searches)" 2
check "a subshell call reads the cache" eq "$(team_repo_allowed o/app >/dev/null 2>&1 && echo yes)" yes
check "the subshell call made no new search" eq "$(searches)" 2
check "team_scope_resolve is idempotent" team_scope_resolve
check "team_scope_resolve after the fact made no new search" eq "$(searches)" 2

scope_world
fake_repos o '[{"fullName":"o/app","isArchived":false}]'
check "before init resets, o/app is in scope" team_repo_allowed o/app
fake_repos o '[{"fullName":"o/zed","isArchived":false}]'
check "the cache hides a later change within the process" team_repo_allowed o/app
team_scope_init "$TMP/scope-reset"
check "team_scope_init clears the cache" rc_is 1 team_repo_allowed o/app
check "after init the new search is seen" team_repo_allowed o/zed

load_ok "$MIN"
fake_reset
check "key unset: team_repo_allowed still works" team_repo_allowed o/app
check "key unset: nothing is searched" eq "$(searches)" 0
check "key unset: team_scope_resolve is a no-op" team_scope_resolve
check "key unset: team_scope_repos is an error" rc_is 2 team_scope_repos
load_ok "$TCFG"
unset TEAM_SCOPE_DIR
check "key set without team_scope_init exits 2" rc_is 2 team_repo_allowed o/app
run team_repo_allowed o/app
check "key set without team_scope_init says why" has "$ERR" "team_scope_init"
check "key set without team_scope_init makes no search" eq "$(searches)" 0

echo "-- team_scope_repos"
scope_world
check "team_scope_repos succeeds when every owner resolved" rc_is 0 team_scope_repos
check "team_scope_repos lists in-scope repos sorted, allow rules applied, archived dropped" \
  eq "$(team_scope_repos | paste -sd' ' -)" "o/app o/Mixed o/team-config o/zed p/api"
cfg_origin https://github.com/o/team-config
scope_world
check "team_scope_repos drops the private config repo" eq "$(team_scope_repos | paste -sd' ' -)" "o/app o/Mixed o/zed p/api"
git -C "$TEAM_CONFIG_DIR" remote remove origin

echo "-- team_scope: fails closed"
FAILED_LOG="$TMP/failed.err"
closed() {
  local name="$1" reason="$2"
  : >"$FAILED_LOG"
  team_repo_allowed p/api 2>>"$FAILED_LOG" || true
  team_repo_allowed p/other 2>>"$FAILED_LOG" || true
  check "$name: the owner's repo exits 2 even with the topic" rc_is 2 team_repo_allowed p/api
  check "$name: the other owner still resolves" team_repo_allowed o/app
  check "$name: team_scope_resolve returns 1" rc_is 1 team_scope_resolve
  check "$name: the failed owner is named" eq "$(team_scope_failed)" p
  check "$name: the reason is logged" has "$(cat "$FAILED_LOG")" "$reason"
  check "$name: no repo of the failed owner is listed" eq "$(team_scope_repos 2>/dev/null | grep -c '^p/' || true)" 0
  check "$name: team_scope_repos returns 1" rc_is 1 team_scope_repos
  check "$name: the failed owner was searched once, never retried" eq "$(grep -c -- '--owner p ' "$FAKE_GH/calls.log" || true)" 1
}
scope_world
fake_fail p
closed "gh exits non-zero" "HTTP 502"
check "gh failure is logged once per process" eq "$(grep -c 'team: scope: p: ' "$FAILED_LOG")" 1
scope_world
fake_repos p 'this is not json'
closed "malformed JSON" "malformed"
scope_world
fake_repos p '{"fullName":"p/api","isArchived":false}'
closed "an object instead of an array" "malformed"
scope_world
fake_repos p '[{"fullName":"p/api","isArchived":false},{"fullName":"p/b"}]'
closed "a record without isArchived" "malformed"
scope_world
fake_repos p '[{"fullName":"p/api","isArchived":false},{"fullName":5,"isArchived":false}]'
closed "a record with a non-string fullName" "malformed"
scope_world
jq -nc '[{fullName: "p/api", isArchived: false}] + [range(1; 1000) | {fullName: "p/r\(.)", isArchived: false}]' >"$FAKE_GH/repos-p.json"
closed "1000 results (the cap)" "1000"
scope_world "$TCFG" 1
printf '3\n' >"$FAKE_GH/sleep-p"
closed "a search that times out" "timed out"
scope_world
fake_fail o
fake_fail p
check "both owners failing: o exits 2" rc_is 2 team_repo_allowed o/app
check "both owners failing: p exits 2" rc_is 2 team_repo_allowed p/api
check "both owners failing: both are named" eq "$(team_scope_failed | paste -sd' ' -)" "o p"
check "a repo refused by the allow rules is still 1, not 2" rc_is 1 team_repo_allowed o/secrets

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

echo "-- team_now"
check "TEAM_NOW overrides the time" eq "$(TEAM_NOW=2026-12-16T15:30:00Z team_now)" 2026-12-16T15:30:00Z
check "now defaults to the UTC time" bash -c '. "$1"; a="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; n="$(TZ=UTC-14 team_now)"; b="$(date -u +%Y-%m-%dT%H:%M:%SZ)"; [[ ! $n < $a && ! $n > $b ]]' _ "$LIB"
run env TEAM_NOW=2026-12-16 bash -c ". '$LIB'; team_now"
check "a TEAM_NOW without a time fails" eq "$RC" 1
check "a malformed TEAM_NOW explains" has "$ERR" "TEAM_NOW"

echo "-- team_bounded"
check "team_bounded runs the command and returns its status" rc_is 7 team_bounded 5 bash -c 'exit 7'
check "team_bounded passes the output through" eq "$(team_bounded 5 echo hello)" hello
check "team_bounded returns 124 for a command past its limit" rc_is 124 team_bounded 1 sleep 20
NT="$TMP/notimeout"
mkdir -p "$NT"
for c in sleep bash cat head tr pkill sh; do ln -sf "$(command -v $c)" "$NT/$c"; done
check "team_bounded kills a run past its limit without timeout or gtimeout" bash -c 'PATH="$1"; . "$2"; ! command -v timeout >/dev/null && ! command -v gtimeout >/dev/null; s=$SECONDS; team_bounded 1 sleep 20; rc=$?; [ "$rc" -eq 124 ] && [ $((SECONDS - s)) -lt 10 ]' _ "$NT" "$LIB"
check "team_bounded without timeout passes the exit status through" bash -c 'PATH="$1"; . "$2"; team_bounded 5 bash -c "exit 7"; [ $? -eq 7 ]' _ "$NT" "$LIB"

echo "-- team_config_load: roles"
ROLE='{"agent":"designer","label":"role:design","allowed_tools":["Read","Bash(git:*)"],"mcp_servers":{"chrome-devtools":{"command":"npx","args":["chrome-devtools-mcp@latest","--headless"]}},"proof":"screenshots"}'
rpatch() { patch ".roles = {design: ($ROLE | $1)}"; }
load_ok "$MIN"
check "roles defaults to empty" eq "$(team_cfg '.roles | length')" 0
load_ok "$(rpatch .)"
check "role loads" eq "$(team_cfg '.roles.design.agent')" designer
load_ok "$(rpatch 'del(.allowed_tools, .mcp_servers, .proof)')"
check "role with only agent and label loads" eq "$(team_cfg '.roles.design.label')" role:design
reject "role unknown key" "$(rpatch '. + {model: "x"}')" "roles.design"
reject "role label wrong" "$(rpatch '.label = "design"')" "roles.design.label"
reject "role label other name" "$(rpatch '.label = "role:ui"')" "roles.design.label"
reject "role name with capitals" "$(patch ".roles = {Design: ($ROLE | .label = \"role:Design\")}")" "roles.Design"
reject "role eng is implicit" "$(patch ".roles = {eng: ($ROLE | .label = \"role:eng\")}")" "roles.eng"
reject "role agent missing" "$(rpatch '.agent = "nope"')" "roles.design.agent"
reject "role agent with a path" "$(rpatch '.agent = "../x"')" "roles.design.agent"
reject "role proof other value" "$(rpatch '.proof = "video"')" "roles.design.proof"
reject "role mcp_servers not an object" "$(rpatch '.mcp_servers = []')" "roles.design.mcp_servers"
reject "role allowed_tools empty" "$(rpatch '.allowed_tools = []')" "roles.design.allowed_tools"
reject "role allowed_tools not strings" "$(rpatch '.allowed_tools = [1]')" "roles.design.allowed_tools"
reject "roles not an object" "$(patch '.roles = []')" "roles"
for grant in 'Bash(gh pr merge:*)' 'Bash(gh pr merge 5:*)' 'Bash(gh pr merge)' 'Bash(gh pr edit:*)' 'Bash(gh issue edit:*)' 'Bash(gh label create:*)' 'Bash(gh api repos/o/r:*)' 'Bash(gh:*)' 'Bash(gh)' 'Bash' 'Bash(*)' 'Bash(**)' 'Bash(* *)' 'Bash(*:*)' 'Bash(g*)' 'Bash(gh p*)' 'Bash(gh pr:*)' 'Bash(gh pr *)' 'Bash(gh p:*)' 'Bash(gh i:*)' 'Bash(gh issue:*)' 'Bash(gh a *)' 'Bash(git push --force:*)' 'Bash(git push:*)' 'Bash(git push --f:*)' 'Bash()' 'Bash(:*)' 'Bash( *)' 'Bash(npm *:*)' 'Bash(npm run*)' 'Bash(a *b)'; do
  reject "role grant $grant" "$(rpatch ".allowed_tools = [\"$grant\"]")" "roles.design.allowed_tools"
done
load_ok "$(rpatch '.allowed_tools = ["Bash(gh pr create:*)", "Bash(gh pr view:*)", "Bash(gh issue view:*)", "Bash(gh pr checks:*)", "Bash(git:*)", "Bash(npm run *)", "Bash(ls)", "mcp__chrome-devtools", "Skill"]')"
check "role with legal gh and git grants loads" eq "$(team_cfg '.roles.design.allowed_tools | length')" 9
check "team_roles_check passes a clean config" team_roles_check
check "deny list has a single source with gh pr edit" has "$DENY_RULES" 'Bash(gh pr edit:*)'

echo "-- label table"
# shellcheck source=../bin/team-lib.sh
. "$LIB"
tab="$(printf '\t')"
check "label table: ready" eq "$(team_label_spec ready)" "0e8a16${tab}Buildable now: the dispatcher takes the oldest first"
check "label table: epic" eq "$(team_label_spec epic)" "5319e7${tab}Cross-repo work grouped as a checklist of child issues"
check "label table: claimed:eng" eq "$(team_label_spec claimed:eng)" "1d76db${tab}Claimed by the team dispatcher"
check "label table: needs-human" eq "$(team_label_spec needs-human)" "d93f0b${tab}A team run failed or is blocked and needs a person"
check "label table: question" eq "$(team_label_spec question)" "fbca04${tab}A team engineer asked a question and waits for an answer"
check "label table: role label" eq "$(team_label_spec role:design)" "c5def5${tab}Run this issue with the design role instead of the default engineer"
check "label table: unknown prints nothing" eq "$(team_label_spec nothing || true)" ""
check "label table: unknown exits 1" rc_is 1 team_label_spec nothing
check "label table: names list covers the five labels" eq "$(team_label_names | tr '\n' ' ')" "ready question needs-human claimed:eng epic "

echo "-- trusted primitives: fakes"
FB="$TMP/fb"
FGH="$TMP/fgh"
mkdir -p "$FB" "$FGH/contents"
cat >"$FB/gh" <<'EOF'
#!/bin/bash
echo "$*" >>"$FGH/calls"
if [ -f "$FGH/fail" ]; then
  cat "$FGH/fail" >&2
  echo '{"message":"API error body","status":"502"}'
  exit 1
fi
a=""
for x in "$@"; do case "$x" in repos/*) a="$x" ;; esac; done
case "$a" in
  repos/*/commits/main) cat "$FGH/sha" ;;
  repos/*/commits/*)
    c="${a##*/}"
    if [ -d "$FGH/contents/$c" ]; then echo "$c"; else echo "gh: Not Found (HTTP 404)" >&2; exit 1; fi
    ;;
  repos/*/contents/*)
    p="${a#*/contents/}"
    ref="${p##*ref=}"
    p="${p%%\?*}"
    f="$FGH/contents/$ref/$(printf '%s' "$p" | tr / _)"
    if [ ! -f "$f" ]; then
      echo "gh: Not Found (HTTP 404)" >&2
      echo '{"message":"Not Found","status":"404"}'
      exit 1
    fi
    cat "$f"
    ;;
  repos/*/*) cat "$FGH/branch" ;;
  *) echo "fake gh: unhandled: $*" >&2; exit 99 ;;
esac
EOF
chmod +x "$FB/gh"
export FGH
OLDPATH="$PATH"
SHA1=aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa
SHA2=bbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbbb
echo "$SHA1" >"$FGH/sha"
echo main >"$FGH/branch"
mkdir -p "$FGH/contents/$SHA1" "$FGH/contents/$SHA2"
printf 'rules one\nsecond line\n' >"$FGH/contents/$SHA1/CLAUDE.md"
printf 'other rules\n' >"$FGH/contents/$SHA2/CLAUDE.md"
printf 'nested\n' >"$FGH/contents/$SHA1/.claude_team.json"
fgh_calls() { cat "$FGH/calls" 2>/dev/null || true; }
fgh_reset() { : >"$FGH/calls"; rm -f "$FGH/fail"; }
mkdir -p "$TEAM_STATE_DIR/repos/o/r"
printf 'LOCAL-CLONE-RULES\n' >"$TEAM_STATE_DIR/repos/o/r/CLAUDE.md"

echo "-- team_read_trusted"
export PATH="$FB:$OLDPATH"
fgh_reset
run team_read_trusted o/r CLAUDE.md
check "read: decodes the default-branch file" eq "$OUT" $'rules one\nsecond line'
check "read: exits 0" eq "$RC" 0
check "read: resolves the default branch first" has "$(fgh_calls)" "api repos/o/r --jq .default_branch"
check "read: resolves that branch's commit" has "$(fgh_calls)" "api repos/o/r/commits/main --jq .sha"
check "read: never resolves through commits/HEAD" lacks "$(fgh_calls)" "commits/HEAD"
check "read: asks for the raw media type" has "$(fgh_calls)" "Accept: application/vnd.github.raw+json"
check "read: reads contents at that sha" has "$(fgh_calls)" "repos/o/r/contents/CLAUDE.md?ref=$SHA1"
fgh_reset
run team_read_trusted o/r CLAUDE.md "$SHA2"
check "read: an explicit sha is read as given" eq "$OUT" "other rules"
check "read: an explicit sha skips the resolve calls" lacks "$(fgh_calls)" "default_branch"
fgh_reset
run team_read_trusted o/r .claude/team.json "$SHA1"
check "read: a nested path is requested by path" has "$(fgh_calls)" "contents/.claude/team.json?ref=$SHA1"
check "read: a nested path decodes" eq "$OUT" nested
fgh_reset
echo "gh: HTTP 502 Bad Gateway" >"$FGH/fail"
run team_read_trusted o/r CLAUDE.md
check "read: an API error fails" eq "$RC" 1
check "read: an API error prints no content" eq "$OUT" ""
check "read: an API error body never reaches stdout" lacks "$OUT" "API error body"
check "read: an API error is reported" has "$ERR" "502"
check "read: the local clone's file is never used" lacks "$OUT$ERR" LOCAL-CLONE-RULES
fgh_reset
run team_read_trusted o/r CLAUDE.md "$SHA2"
check "read: explicit sha success after an error" eq "$RC" 0
rm -f "$FGH/contents/$SHA1/CLAUDE.md"
fgh_reset
run team_read_trusted o/r CLAUDE.md
check "read: a missing file is exit 3" eq "$RC" 3
check "read: a missing file prints nothing" eq "$OUT" ""
check "read: a 404 body never reaches stdout" lacks "$OUT" "Not Found"
check "read: a missing file says missing" has "$ERR" "missing"
printf 'rules one\nsecond line\n' >"$FGH/contents/$SHA1/CLAUDE.md"
fgh_reset
run team_read_trusted o/r CLAUDE.md cccccccccccccccccccccccccccccccccccccccc
check "read: a 404 for an unknown sha is an error, not a missing file" eq "$RC" 1
check "read: the unknown sha is reported" has "$ERR" "cannot confirm"
fgh_reset
echo "not-a-sha" >"$FGH/sha"
run team_read_trusted o/r CLAUDE.md
check "read: a garbage resolved sha fails" eq "$RC" 1
check "read: a garbage resolved sha reads nothing" lacks "$(fgh_calls)" "contents/"
: >"$FGH/sha"
run team_read_trusted o/r CLAUDE.md
check "read: an empty resolved sha fails" eq "$RC" 1
echo "$SHA1" >"$FGH/sha"
fgh_reset
echo "../evil" >"$FGH/branch"
run team_read_trusted o/r CLAUDE.md
check "read: a bad default branch name fails" eq "$RC" 1
check "read: a bad default branch name reads nothing" lacks "$(fgh_calls)" "commits/"
echo "-x" >"$FGH/branch"
run team_read_trusted o/r CLAUDE.md
check "read: a dash-led branch name fails" eq "$RC" 1
echo main >"$FGH/branch"
fgh_reset
head -c 1048577 /dev/zero | tr '\0' x >"$FGH/contents/$SHA1/big.txt"
run team_read_trusted o/r big.txt "$SHA1"
check "read: a download over the cap fails" eq "$RC" 1
check "read: a download over the cap prints nothing" eq "$OUT" ""
check "read: the cap is reported" has "$ERR" "larger than"
head -c 1048576 /dev/zero | tr '\0' x >"$FGH/contents/$SHA1/big.txt"
run team_read_trusted o/r big.txt "$SHA1"
check "read: a download exactly at the cap is read" eq "$RC" 0
fgh_reset
check "read: a path with .. is refused" rc_is 2 team_read_trusted o/r ../etc/passwd "$SHA1"
check "read: an absolute path is refused" rc_is 2 team_read_trusted o/r /CLAUDE.md "$SHA1"
check "read: a query in the path is refused" rc_is 2 team_read_trusted o/r 'CLAUDE.md?ref=x' "$SHA1"
check "read: a bad repo is refused" rc_is 2 team_read_trusted "o/r/x" CLAUDE.md "$SHA1"
check "read: a dotdot repo is refused" rc_is 2 team_read_trusted "o/.." CLAUDE.md "$SHA1"
check "read: a dot owner is refused" rc_is 2 team_read_trusted "./r" CLAUDE.md "$SHA1"
check "read: a short sha is refused" rc_is 2 team_read_trusted o/r CLAUDE.md abc123
check "read: a branch name is refused" rc_is 2 team_read_trusted o/r CLAUDE.md main
check "read: refusals made no gh call" eq "$(fgh_calls)" ""

echo "-- team_git_trusted"
REAL_GIT="$(command -v git)"
cat >"$FB/git" <<EOF
#!/bin/bash
{
  printf 'env'
  env | grep -E '^(GIT_|HTTPS?_PROXY|ALL_PROXY|FAKE_LEAK)' | sort | tr '\n' ' '
  printf '\n'
  printf 'argv'
  for a in "\$@"; do printf ' [%s]' "\$a"; done
  printf '\n'
} >>"$FGH/git.calls"
case " \$* " in *" fetch "* | *" push "* | *" clone "*) [ ! -e "$FGH/noexec" ] || exit 0 ;; esac
exec "$REAL_GIT" "\$@"
EOF
chmod +x "$FB/git"
gcalls() { cat "$FGH/git.calls" 2>/dev/null || true; }
greset() { rm -f "$FGH/git.calls" "$FGH/noexec"; }
RR="$TEAM_STATE_DIR/runs"
GH_URL=https://github.com/o/r.git
mk_repo() {
  "$REAL_GIT" init -q -b main "$1"
  "$REAL_GIT" -C "$1" remote add origin "$GH_URL"
  "$REAL_GIT" -C "$1" config user.name t
  "$REAL_GIT" -C "$1" config user.email t@example.com
  "$REAL_GIT" -C "$1" config branch.main.remote origin
  "$REAL_GIT" -C "$1" config branch.main.merge refs/heads/main
}
mkdir -p "$RR/k1" "$TEAM_STATE_DIR/runs-x" "$TEAM_STATE_DIR/quarantine/d" "$TMP/host"
HG="$TMP/host/repo"
mk_repo "$HG"
printf '#!/bin/bash\ntouch "%s/canary"\n' "$TMP" >"$TMP/canary.sh"
chmod +x "$TMP/canary.sh"
printf '[core]\n\tfsmonitor = %s/canary.sh\n' "$TMP" >"$TMP/inc.cfg"
greset
export GIT_DIR=/nonexistent GIT_SSH_COMMAND=x HTTPS_PROXY=http://p FAKE_LEAK=1 GIT_ASKPASS=x
run team_git_trusted -C "$HG" status
unset GIT_DIR GIT_SSH_COMMAND HTTPS_PROXY FAKE_LEAK GIT_ASKPASS
GC="$(gcalls)"
check "git: a clean host repo runs" eq "$RC" 0
check "git: GIT_CONFIG_NOSYSTEM is set" has "$GC" "GIT_CONFIG_NOSYSTEM=1"
check "git: GIT_CONFIG_GLOBAL is /dev/null" has "$GC" "GIT_CONFIG_GLOBAL=/dev/null"
check "git: GIT_NO_REPLACE_OBJECTS is set" has "$GC" "GIT_NO_REPLACE_OBJECTS=1"
check "git: GIT_TERMINAL_PROMPT is 0" has "$GC" "GIT_TERMINAL_PROMPT=0"
check "git: an inherited GIT_DIR is dropped" lacks "$GC" "GIT_DIR=/nonexistent"
check "git: an inherited GIT_SSH_COMMAND is dropped" lacks "$GC" "GIT_SSH_COMMAND"
check "git: an inherited GIT_ASKPASS is dropped" lacks "$GC" "GIT_ASKPASS"
check "git: an inherited proxy is dropped" lacks "$GC" "HTTPS_PROXY"
check "git: an unrelated variable is dropped" lacks "$GC" "FAKE_LEAK"
for f in core.hooksPath=/dev/null core.fsmonitor=false protocol.file.allow=never protocol.ext.allow=never credential.helper= core.askPass= safe.bareRepository=explicit core.commitGraph=false; do
  check "git: -c $f is passed" has "$GC" "[-c] [$f]"
done
check "git: the git dir is pinned" has "$GC" "[--git-dir=$(cd "$HG" && pwd -P)/.git]"
check "git: no credential helper on a local command" lacks "$GC" "!gh auth git-credential"
unsafe() {
  local key="$1" value="$2" d="$TMP/host/u"
  rm -rf "$d" "$TMP/canary"
  mk_repo "$d"
  "$REAL_GIT" -C "$d" config "$key" "$value"
  greset
  run team_git_trusted -C "$d" status
  check "unsafe: $key is refused" eq "$RC" 1
  check "unsafe: $key names the key" has "$ERR" "refusing git: unsafe local config"
  check "unsafe: $key did not reach status" lacks "$(gcalls)" "[status]"
  check "unsafe: $key ran no canary" test ! -e "$TMP/canary"
}
unsafe include.path "$TMP/inc.cfg"
unsafe 'includeIf.gitdir:/x/.path' "$TMP/inc.cfg"
unsafe credential.helper '!x'
unsafe core.askPass x
unsafe 'url.https://evil/.insteadOf' https://github.com/
unsafe http.proxy http://p
unsafe core.sshCommand "$TMP/canary.sh"
unsafe core.worktree /
unsafe extensions.worktreeconfig true
unsafe remote.upstream.url "$GH_URL"
unsafe remote.origin.pushurl "$GH_URL"
unsafe remote.origin.uploadpack "$TMP/canary.sh"
unsafe remote.origin.proxy http://p
unsafe remote.origin.fetch '+refs/*:refs/*'
unsafe branch.main.remote evil
for u in https://example.com/o/r.git https://github.com.evil/o/r.git https://u@github.com/o/r.git https://github.com/o/r git@github.com:o/r.git "$TMP/host/repo" https://github.com/../r.git; do
  unsafe remote.origin.url "$u"
done
d="$TMP/host/u"
rm -rf "$d"
mk_repo "$d"
"$REAL_GIT" -C "$d" remote set-url origin "$TMP/host/repo"
"$REAL_GIT" -C "$d" config include.path "$TMP/inc.cfg"
rm -f "$TMP/canary"
run team_git_trusted -C "$d" log
check "unsafe: a refusal never runs a canary through log either" test ! -e "$TMP/canary"
greset
printf 'x' >"$HG/f"
run team_git_trusted -C "$HG" status --short
check "git: exit status 0 passes through" eq "$RC" 0
run team_git_trusted -C "$HG" rev-parse --verify nosuchref
check "git: a git failure passes its status through" eq "$RC" 128
refuse() {
  local name="$1" want="$2"
  shift 2
  greset
  run "$@"
  check "refuse: $name exits 1" eq "$RC" 1
  check "refuse: $name says $want" has "$ERR" "$want"
  check "refuse: $name started no git" eq "$(gcalls)" ""
}
mk_repo "$RR/k1/work"
refuse "a run directory" "refusing git in a run directory" team_git_trusted -C "$RR/k1/work" status
refuse "a dotted path into a run directory" "refusing git in a run directory" team_git_trusted -C "$RR/k1/work/../work" status
ln -s "$RR/k1/work" "$TMP/linkwork"
refuse "a symlink into a run directory" "refusing git in a run directory" team_git_trusted -C "$TMP/linkwork" status
refuse "the run root itself" "refusing git in a run directory" team_git_trusted -C "$RR" status
ln -s "$TEAM_STATE_DIR" "$TMP/statelink"
TEAM_STATE_DIR="$TMP/statelink" refuse "a run directory through a symlinked state dir" "refusing git in a run directory" team_git_trusted -C "$RR/k1/work" status
refuse "a quarantined directory" "refusing git in a run directory" team_git_trusted -C "$TEAM_STATE_DIR/quarantine/d" status
refuse "a missing directory" "is not a directory" team_git_trusted -C "$TMP/host/none" status
mkdir -p "$TMP/host/gf" "$TMP/host/sl" "$TMP/host/nogit" "$TMP/host/cd" "$TMP/host/wt" "$TMP/host/alt"
printf 'gitdir: %s\n' "$HG/.git" >"$TMP/host/gf/.git"
ln -s "$HG/.git" "$TMP/host/sl/.git"
refuse "a gitfile .git" "refusing a gitfile or symlinked .git" team_git_trusted -C "$TMP/host/gf" status
refuse "a symlinked .git" "refusing a gitfile or symlinked .git" team_git_trusted -C "$TMP/host/sl" status
refuse "a directory with no .git" "not the root of a work tree" team_git_trusted -C "$TMP/host/nogit" status
for extra in commondir gitdir worktrees objects/info/alternates info/grafts shallow; do
  d="$TMP/host/x-$(printf '%s' "$extra" | tr / _)"
  mk_repo "$d"
  mkdir -p "$d/.git/$(dirname "$extra")"
  printf '%s\n' "$HG/.git" >"$d/.git/$extra"
  refuse ".git/$extra" "refusing git: .git holds $extra" team_git_trusted -C "$d" status
done
d="$TMP/host/cfglink"
mk_repo "$d"
mv "$d/.git/config" "$TMP/host/realcfg"
ln -s "$TMP/host/realcfg" "$d/.git/config"
refuse "a symlinked .git/config" "not a regular file" team_git_trusted -C "$d" status
d="$TMP/host/gl"
mk_repo "$d"
"$REAL_GIT" init -q -b main "$d/sub"
printf '#!/bin/bash\ntouch "%s/canary"\n' "$TMP" >"$TMP/clean.sh"
chmod +x "$TMP/clean.sh"
"$REAL_GIT" -C "$d/sub" config filter.x.clean "$TMP/clean.sh"
printf '* filter=x\n' >"$d/sub/.gitattributes"
printf 'f\n' >"$d/sub/f"
"$REAL_GIT" -C "$d/sub" -c user.name=t -c user.email=t@example.com add -A
"$REAL_GIT" -C "$d/sub" -c user.name=t -c user.email=t@example.com commit -q -m s
"$REAL_GIT" -C "$d" add sub
printf 'g\n' >"$d/sub/f"
rm -f "$TMP/canary"
greset
run team_git_trusted -C "$d" status
check "refuse: an index holding a gitlink exits 1" eq "$RC" 1
check "refuse: the gitlink refusal says why" has "$ERR" "the index holds a gitlink"
check "refuse: a gitlink never reached status" lacks "$(gcalls)" "[status]"
check "refuse: the nested repo's filter never ran" test ! -e "$TMP/canary"
d="$TMP/host/nested"
mk_repo "$d"
"$REAL_GIT" -C "$d" commit -q --allow-empty -m init
"$REAL_GIT" -C "$d" checkout -q -b team/k
"$REAL_GIT" init -q -b main "$d/sub"
"$REAL_GIT" -C "$d/sub" config filter.x.clean "$TMP/clean.sh"
printf '* filter=x\n' >"$d/sub/.gitattributes"
printf 'f\n' >"$d/sub/f"
"$REAL_GIT" -C "$d/sub" -c user.name=t -c user.email=t@example.com add -A
"$REAL_GIT" -C "$d/sub" -c user.name=t -c user.email=t@example.com commit -q -m s
"$REAL_GIT" -C "$d" add sub
"$REAL_GIT" -C "$d" -c user.name=t -c user.email=t@example.com commit -q -m gitlink
"$REAL_GIT" -C "$d" checkout -q -
printf 'g\n' >"$d/sub/f"
rm -f "$TMP/canary"
greset
run team_git_trusted -C "$d" checkout team/k
check "refuse: a nested repo under the work tree exits 1" eq "$RC" 1
check "refuse: a nested repo says nested" has "$ERR" "nested repository"
check "refuse: the nested repo's filter never ran through checkout" test ! -e "$TMP/canary"
check "refuse: the nested repo never reached checkout" lacks "$(gcalls)" "[checkout]"
d="$TMP/host/upper"
mk_repo "$d"
mkdir -p "$d/sub/.GIT"
run team_git_trusted -C "$d" status
check "refuse: a nested .GIT is refused as a nested repository" has "$ERR" "nested repository"
d="$TMP/host/we[ir]d*dir"
mk_repo "$d"
greset
run team_git_trusted -C "$d" status
check "a repo under a path with glob characters is not refused" eq "$RC" 0
check "the submodule-ignoring layer is on every call" has "$(gcalls)" "diff.ignoreSubmodules=all"
check "recursion into submodules is off on every call" has "$(gcalls)" "submodule.recurse=false"
d="$TMP/host/headlink"
mk_repo "$d"
mv "$d/.git/HEAD" "$TMP/host/realhead"
ln -s "$TMP/host/realhead" "$d/.git/HEAD"
refuse "a symlinked .git/HEAD" "not a regular file" team_git_trusted -C "$d" status
run team_git_trusted -C "$HG" checkout --conflict=merge HEAD
check "local flags: --conflict= is not mistaken for --config" lacks "$ERR" "is not allowed"
run team_git_trusted -C "$HG" log --reflog
check "local flags: --reflog is not mistaken for --ref*" lacks "$ERR" "is not allowed"
printf 'x' >"$TMP/afile"
TEAM_STATE_DIR="$TMP/afile" refuse "a state dir that cannot be canonicalised" "refusing git in a run directory" team_git_trusted -C "$HG" status
d="$TMP/host/cfgfifo"
mk_repo "$d"
rm -f "$d/.git/config"
mkfifo "$d/.git/config"
refuse "a FIFO as .git/config" "not a regular file" team_git_trusted -C "$d" status
refuse "a global option as the first word" "no global options" team_git_trusted -C "$HG" -c core.sshCommand=x status
run team_git_trusted
check "refuse: no arguments is a usage error" eq "$RC" 2
greset
run bash -c ". '$LIB'; cd '$RR/k1/work' && team_git_trusted status"
check "refuse: a cwd-only call in a run directory is refused" has "$ERR" "refusing git in a run directory"
refuse "a unset-state-dir run directory" "refusing git in a run directory" env -u TEAM_STATE_DIR HOME="$TMP/hm" bash -c "mkdir -p '$TMP/hm/.local/state/do-no-work/team/runs/k'; . '$LIB'; team_git_trusted -C '$TMP/hm/.local/state/do-no-work/team/runs/k' status"
d="$TEAM_STATE_DIR/runs-x/w"
mk_repo "$d"
greset
run team_git_trusted -C "$d" status
check "git: a sibling directory named runs-x is not a run directory" eq "$RC" 0

echo "-- team_git_trusted: hidden bare repo"
HB="$TMP/host/scratch"
"$REAL_GIT" init -q -b main "$HB"
"$REAL_GIT" init -q --bare "$HB/sub"
"$REAL_GIT" -C "$HB/sub" config core.fsmonitor "$TMP/canary.sh"
"$REAL_GIT" -C "$HB/sub" config core.sshCommand "$TMP/canary.sh"
rm -f "$TMP/canary"
refuse "a bare repo in a subdirectory" "not the root of a work tree" team_git_trusted -C "$HB/sub" log
check "bare: its fsmonitor never ran" test ! -e "$TMP/canary"
greset
run team_git_trusted -C "$HB" status
check "bare: the clone's own root still works" eq "$RC" 0

echo "-- team_git_trusted: network commands"
net_ok() {
  local name="$1"
  shift
  greset
  : >"$FGH/noexec"
  run team_git_trusted "$@"
  check "net: $name succeeds" eq "$RC" 0
  check "net: $name clears helpers first" has "$(gcalls)" "[credential.helper=]"
  check "net: $name carries the command-line gh helper" has "$(gcalls)" "[credential.https://github.com.helper=!gh auth git-credential]"
}
net_bad() {
  local name="$1" sub="$2"
  shift 2
  greset
  : >"$FGH/noexec"
  run team_git_trusted "$@"
  check "net: $name is refused" eq "$RC" 1
  check "net: $name never started $sub" lacks "$(gcalls)" "[$sub]"
}
net_ok "fetch" -C "$HG" fetch --prune "$GH_URL" '+refs/heads/*:refs/remotes/origin/*'
net_ok "push" -C "$HG" push "$GH_URL" refs/heads/team/k
mkdir -p "$TMP/host/clonedir"
net_ok "clone" -C "$TMP/host/clonedir" clone --no-checkout "$GH_URL" dest
net_bad "fetch of another owner's repo" fetch -C "$HG" fetch https://github.com/x/y.git
net_bad "fetch with no URL" fetch -C "$HG" fetch origin
for bad in https://github.com.evil/o/r.git https://u@github.com/o/r.git git@github.com:o/r.git 'ext::sh -c x' file:///etc ssh://evil/o/r.git evil:repo https://github.com/o/r; do
  net_bad "fetch of $bad" fetch -C "$HG" fetch "$bad"
done
for opt in --upload-pack=x --upload-p=x --upl=x -u --receive-pack=x --exec=x --config=core.sshCommand=x --conf=x -c --template=x --reference=x --force; do
  net_bad "fetch $opt" fetch -C "$HG" fetch "$opt" "$GH_URL"
done
net_bad "push --force" push -C "$HG" push --force "$GH_URL" refs/heads/x
net_bad "clone --conf" clone -C "$TMP/host/clonedir" clone --conf=core.sshCommand=x "$GH_URL" dest
net_bad "clone -u" clone -C "$TMP/host/clonedir" clone -u x "$GH_URL" dest
net_bad "clone into a repository" clone -C "$HG" clone "$GH_URL" dest
net_bad "a refspec with a host" fetch -C "$HG" fetch "$GH_URL" evil:repo
for sub in pull ls-remote submodule remote fetch-pack send-pack archive; do
  net_bad "$sub" "$sub" -C "$HG" "$sub" "$GH_URL"
done
"$REAL_GIT" -C "$HG" remote set-url origin https://github.com/o/other.git
net_bad "fetch of a URL that is not origin's" fetch -C "$HG" fetch "$GH_URL"
"$REAL_GIT" -C "$HG" remote set-url origin "$GH_URL"
greset
run team_git_trusted -C "$HG" log --all
check "git: a plain option on a local command passes" eq "$RC" 0
net_bad "log --upload-p" log -C "$HG" log --upload-p=x
net_bad "log --output" log -C "$HG" log --output="$TMP/out.txt"
for sub in rebase filter-branch bundle bisect difftool maintenance send-email init config; do
  net_bad "subcommand $sub" "$sub" -C "$HG" "$sub" -x "$TMP/canary.sh"
done
mkdir -p "$HG/sub"
net_bad "clone from a subdirectory of a repository" clone -C "$HG/sub" clone "$GH_URL" dest
net_bad "push of a forced refspec" push -C "$HG" push "$GH_URL" +refs/heads/team/k:refs/heads/team/k
net_bad "push of a team ref to main" push -C "$HG" push "$GH_URL" refs/heads/team/k:refs/heads/main
net_bad "push with no refspec" push -C "$HG" push "$GH_URL"
net_bad "push with only --atomic" push -C "$HG" push --atomic "$GH_URL"
net_bad "clone to an absolute destination" clone -C "$TMP/host/clonedir" clone "$GH_URL" /tmp/x
net_bad "clone to a dotdot destination" clone -C "$TMP/host/clonedir" clone "$GH_URL" ../x
net_bad "a two-word subcommand" "status log" -C "$HG" "status log"
d="$TMP/host/noorigin"
mk_repo "$d"
"$REAL_GIT" -C "$d" remote remove origin
net_bad "fetch where origin is unset" fetch -C "$d" fetch "$GH_URL"
net_bad "push of main"  push -C "$HG" push "$GH_URL" refs/heads/main
net_bad "push of a dotdot ref" push -C "$HG" push "$GH_URL" refs/heads/team/../main
net_ok "push of a team ref with the same name on both sides" -C "$HG" push "$GH_URL" refs/heads/team/k:refs/heads/team/k
net_ok "push of a proof ref" -C "$HG" push "$GH_URL" refs/heads/team-proof/k
echo "-- team_git_seed"
SR="$TMP/seed"
mkdir -p "$SR" "$TEAM_STATE_DIR/repos/o"
"$REAL_GIT" init -q -b main "$SR/work"
printf 'v1\n' >"$SR/work/f.txt"
"$REAL_GIT" -C "$SR/work" add f.txt
"$REAL_GIT" -C "$SR/work" -c user.name=t -c user.email=t@example.com commit -q -m one
"$REAL_GIT" clone -q --bare "$SR/work" "$SR/remote.git"
SC="$TEAM_STATE_DIR/repos/o/s"
"$REAL_GIT" clone -q "$SR/remote.git" "$SC"
printf 'v2\n' >"$SR/work/f.txt"
"$REAL_GIT" -C "$SR/work" -c user.name=t -c user.email=t@example.com commit -q -am two
"$REAL_GIT" -C "$SR/remote.git" fetch -q "$SR/work" main:main
"$REAL_GIT" -C "$SC" fetch -q origin
"$REAL_GIT" -C "$SC" remote set-url origin https://github.com/o/s.git
BASE="$("$REAL_GIT" -C "$SC" rev-parse refs/remotes/origin/main)"
STALE="$("$REAL_GIT" -C "$SC" rev-parse refs/heads/main)"
CSUM="$(cksum <"$SC/.git/config")"
mkdir -p "$SC/.git/hooks"
printf '#!/bin/bash\ntouch "%s/canary"\n' "$TMP" >"$SC/.git/hooks/post-checkout"
chmod +x "$SC/.git/hooks/post-checkout"
D1="$RR/k2/work"
greset
rm -f "$TMP/canary"
run team_git_seed o/s "$BASE" "$D1" "Team Bot" bot@example.com
GC="$(gcalls)"
check "seed: succeeds into a new directory" eq "$RC" 0
check "seed: the base is newer than the cache's local branch" test "$BASE" != "$STALE"
check "seed: checks out the base sha detached" eq "$("$REAL_GIT" -C "$D1" rev-parse HEAD)" "$BASE"
check "seed: the file is checked out" eq "$(cat "$D1/f.txt")" v2
check "seed: user.name is the identity" eq "$("$REAL_GIT" -C "$D1" config --local user.name)" "Team Bot"
check "seed: user.email is the identity" eq "$("$REAL_GIT" -C "$D1" config --local user.email)" bot@example.com
check "seed: origin is the GitHub URL" eq "$("$REAL_GIT" -C "$D1" config --local remote.origin.url)" https://github.com/o/s.git
check "seed: the only fetch refspec is the default" eq "$("$REAL_GIT" -C "$D1" config --local --get-all remote.origin.fetch)" '+refs/heads/*:refs/remotes/origin/*'
check "seed: no cache path is left in the config" lacks "$(cat "$D1/.git/config")" "$SC"
check "seed: no alternates" test ! -e "$D1/.git/objects/info/alternates"
check "seed: no FETCH_HEAD" test ! -e "$D1/.git/FETCH_HEAD"
check "seed: the cache path is nowhere under .git" eq "$(grep -rlF "$SC" "$D1/.git" | wc -l | tr -d ' ')" 0
check "seed: no reflog is kept" eq "$(find "$D1/.git/logs" -type f 2>/dev/null | wc -l | tr -d ' ')" 0
check "seed: no object is hardlinked from the cache" eq "$(find "$D1/.git/objects" -type f -links +1 | wc -l | tr -d ' ')" 0
check "seed: no hooks are copied" eq "$(ls "$D1/.git/hooks" 2>/dev/null | wc -l | tr -d ' ')" 0
check "seed: the cache's hook never ran" test ! -e "$TMP/canary"
check "seed: protocol.file.allow is not left in the clone" eq "$("$REAL_GIT" -C "$D1" config --local --get protocol.file.allow || echo unset)" unset
check "seed: the cache's config is unchanged" eq "$(cksum <"$SC/.git/config")" "$CSUM"
check "seed: the cache is fetched, never cloned" has "$GC" "[fetch]"
check "seed: no clone is run" lacks "$GC" "[clone]"
check "seed: the fetch writes no FETCH_HEAD" has "$GC" "[--no-write-fetch-head]"
check "seed: allow=always is only on the fetch" eq "$(grep '=always' "$FGH/git.calls" | grep -vc '\[fetch\]' || true)" 0
check "seed: every git call is scrubbed" eq "$(grep -c '^envGIT_CONFIG_GLOBAL=/dev/null' "$FGH/git.calls")" "$(grep -c '^argv' "$FGH/git.calls")"
seed_bad() {
  local name="$1" want="$2"
  shift 2
  greset
  run team_git_seed "$@"
  check "seed: $name exits 1" eq "$RC" 1
  check "seed: $name says $want" has "$ERR" "$want"
  check "seed: $name fetched nothing" lacks "$(gcalls)" "[fetch]"
}
seed_bad "a non-empty target" "is not empty" o/s "$BASE" "$D1" "Team Bot" bot@example.com
mkdir -p "$RR/k3/work"
printf x >"$RR/k3/work/stray"
seed_bad "a target with a stray file" "is not empty" o/s "$BASE" "$RR/k3/work" "Team Bot" bot@example.com
check "seed: the stray file is left alone" eq "$(cat "$RR/k3/work/stray")" x
mkdir -p "$RR/k4/work"
ln -s "$RR/k4/work" "$RR/k4/link"
seed_bad "a symlink target" "is a symlink" o/s "$BASE" "$RR/k4/link" "Team Bot" bot@example.com
ln -s "$RR/k4" "$RR/k4p"
seed_bad "a symlink target with a trailing slash" "is a symlink" o/s "$BASE" "$RR/k4/link/" "Team Bot" bot@example.com
seed_bad "a target outside the state dir" "outside the state dir" o/s "$BASE" "$TMP/elsewhere/work" "Team Bot" bot@example.com
seed_bad "a relative target" "outside the state dir" o/s "$BASE" "runs/k/work" "Team Bot" bot@example.com
seed_bad "a target with a dot-dot component" "outside the state dir" o/s "$BASE" "$RR/k4/../k4/new" "Team Bot" bot@example.com
ln -s "$TEAM_STATE_DIR" "$TMP/statelink2"
REALSTATE="$TEAM_STATE_DIR"
TEAM_STATE_DIR="$TMP/statelink2"
seed_bad "a target spelled through a symlinked state dir" "outside the state dir" o/s "$BASE" "$REALSTATE/runs/k4/work" "Team Bot" bot@example.com
TEAM_STATE_DIR="$REALSTATE"
seed_bad "a symlinked parent" "symlinked parent" o/s "$BASE" "$RR/k4p/new" "Team Bot" bot@example.com
mkdir -p "$RR/k5/work"
_team_mounts() { echo "tmpfs on $(cd "$RR/k5/work" && pwd -P) type tmpfs (rw)"; }
seed_bad "a mounted target" "is mounted" o/s "$BASE" "$RR/k5/work" "Team Bot" bot@example.com
check "seed: a mounted target stays empty" eq "$(ls -A "$RR/k5/work" | wc -l | tr -d ' ')" 0
# shellcheck source=../bin/team-lib.sh
. "$LIB"
ln -s "$D1" "$TEAM_STATE_DIR/repos/o/c"
seed_bad "a cache inside a run directory" "run directory" o/c "$BASE" "$RR/k6/work" "Team Bot" bot@example.com
seed_bad "a missing cache" "no cache" o/none "$BASE" "$RR/k6/work" "Team Bot" bot@example.com
run team_git_seed o/s "$SHA2" "$RR/k7/work" "Team Bot" bot@example.com
check "seed: an unknown sha exits 1" eq "$RC" 1
check "seed: an unknown sha is not reachable" has "$ERR" "not reachable"
"$REAL_GIT" clone -q "$SR/remote.git" "$TEAM_STATE_DIR/repos/o/u"
"$REAL_GIT" -C "$TEAM_STATE_DIR/repos/o/u" remote set-url origin https://github.com/o/u.git
"$REAL_GIT" -C "$TEAM_STATE_DIR/repos/o/u" config core.fsmonitor "$TMP/canary.sh"
rm -f "$TMP/canary"
seed_bad "a cache with an unsafe config" "unsafe local config" o/u "$BASE" "$RR/k8/work" "Team Bot" bot@example.com
check "seed: the unsafe cache's fsmonitor never ran" test ! -e "$TMP/canary"
"$REAL_GIT" -C "$SC" -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m "local only"
LOCALONLY="$("$REAL_GIT" -C "$SC" rev-parse HEAD)"
greset
run team_git_seed o/s "$BASE" "$RR/k10/work" "Team Bot" bot@example.com
check "seed: a local-only commit on the cache's HEAD does not break seeding" eq "$RC" 0
check "seed: the local-only commit is not copied" eq "$("$REAL_GIT" -C "$RR/k10/work" cat-file -t "$LOCALONLY" 2>&1 | grep -c commit || true)" 0
seed_bad_args() {
  local name="$1"
  shift
  run team_git_seed "$@"
  check "seed: $name is a usage error" eq "$RC" 2
}
seed_bad_args "a branch name instead of a sha" o/s main "$RR/k9/work" "Team Bot" bot@example.com
seed_bad_args "an empty name" o/s "$BASE" "$RR/k9/work" "" bot@example.com
seed_bad_args "a name with a newline" o/s "$BASE" "$RR/k9/work" $'A\nB' bot@example.com
seed_bad_args "a name with angle brackets" o/s "$BASE" "$RR/k9/work" "A<B" bot@example.com
seed_bad_args "a padded name" o/s "$BASE" "$RR/k9/work" " A" bot@example.com
seed_bad_args "an email without an at sign" o/s "$BASE" "$RR/k9/work" "Team Bot" bot
seed_bad_args "an email with a newline" o/s "$BASE" "$RR/k9/work" "Team Bot" $'b@e.com\n[core]'
seed_bad_args "an empty email" o/s "$BASE" "$RR/k9/work" "Team Bot" ""
check "seed: a rejected identity creates nothing" test ! -e "$RR/k9"

export PATH="$OLDPATH"

echo "-- team_out_copy"
OC="$TMP/out"
OD="$TMP/outdest"
mkdir -p "$OC/proof" "$OD"
printf '{"status":"pr"}\n' >"$OC/result.json"
printf 'png' >"$OC/proof/a.png"
run team_out_copy "$OC" result.json 100 "$OD/result.json"
check "out: a regular file within the cap is copied" eq "$RC" 0
check "out: the copy has the content" eq "$(cat "$OD/result.json")" '{"status":"pr"}'
run team_out_copy "$OC" proof/a.png 100 "$OD/a.png"
check "out: a file in a subdirectory is copied" eq "$RC" 0
printf 'x%.0s' 1 2 3 4 5 6 7 8 9 10 >"$OC/exact"
run team_out_copy "$OC" exact 10 "$OD/exact"
check "out: a file exactly at the cap is copied" eq "$RC" 0
printf 'x%.0s' 1 2 3 4 5 6 7 8 9 10 11 >"$OC/big"
run team_out_copy "$OC" big 10 "$OD/big"
check "out: an oversized file is refused" eq "$RC" 1
check "out: an oversized file says larger" has "$ERR" "larger than"
check "out: an oversized file leaves no copy" test ! -e "$OD/big"
run team_out_copy "$OC" missing 10 "$OD/missing"
check "out: an absent name is exit 3" eq "$RC" 3
check "out: an absent name leaves no copy" test ! -e "$OD/missing"
printf 'secret\n' >"$TMP/outside-secret"
ln -s "$TMP/outside-secret" "$OC/link"
run team_out_copy "$OC" link 100 "$OD/link"
check "out: a symlink is refused" eq "$RC" 1
check "out: a symlink says symlink" has "$ERR" "symlink"
check "out: a symlink is not followed" test ! -e "$OD/link"
ln -s "$TMP" "$OC/dirlink"
run team_out_copy "$OC" dirlink/outside-secret 100 "$OD/viadir"
check "out: a symlinked parent directory is refused" eq "$RC" 1
check "out: a symlinked parent is not followed" test ! -e "$OD/viadir"
mkdir "$OC/adir"
run team_out_copy "$OC" adir 100 "$OD/adir"
check "out: a directory is refused" eq "$RC" 1
check "out: a directory says not a regular file" has "$ERR" "not a regular file"
mkfifo "$OC/fifo"
out_copy_bounded() {
  team_out_copy "$@" >/dev/null 2>"$TMP/out.err" &
  local pid=$! n=0
  while kill -0 "$pid" 2>/dev/null && [ "$n" -lt 50 ]; do
    sleep 0.1
    n=$((n + 1))
  done
  if kill -0 "$pid" 2>/dev/null; then
    kill "$pid" 2>/dev/null || true
    wait "$pid" 2>/dev/null || true
    return 99
  fi
  wait "$pid"
}
check "out: a FIFO is refused without blocking" rc_is 1 out_copy_bounded "$OC" fifo 100 "$OD/fifo"
check "out: a FIFO leaves no copy" test ! -e "$OD/fifo"
python3 -c 'import socket,sys; s=socket.socket(socket.AF_UNIX); s.bind(sys.argv[1])' "$OC/sock"
run team_out_copy "$OC" sock 100 "$OD/sock"
check "out: a socket is refused" eq "$RC" 1
check "out: a socket leaves no copy" test ! -e "$OD/sock"
printf 'linked\n' >"$OC/hl"
ln "$OC/hl" "$TMP/hl-other"
run team_out_copy "$OC" hl 100 "$OD/hl"
check "out: a hardlinked file is refused" eq "$RC" 1
check "out: a hardlinked file says link" has "$ERR" "link count"
check "out: a hardlinked file leaves no copy" test ! -e "$OD/hl"
printf 'old\n' >"$OD/exists"
run team_out_copy "$OC" result.json 100 "$OD/exists"
check "out: an existing destination is refused" eq "$RC" 1
check "out: an existing destination is untouched" eq "$(cat "$OD/exists")" old
check "out: a dot-dot name is a usage error" rc_is 2 team_out_copy "$OC" ../outside-secret 100 "$OD/x"
check "out: an absolute name is a usage error" rc_is 2 team_out_copy "$OC" /etc/passwd 100 "$OD/x"
check "out: a non-numeric cap is a usage error" rc_is 2 team_out_copy "$OC" result.json lots "$OD/x"
check "out: a zero cap is a usage error" rc_is 2 team_out_copy "$OC" result.json 0 "$OD/x"
check "out: a relative out dir is a usage error" rc_is 2 team_out_copy out result.json 100 "$OD/x"
check "out: a missing out dir fails" rc_is 1 team_out_copy "$TMP/no-such-out" result.json 100 "$OD/x"
check "out: a symlinked out dir with a trailing slash is refused" rc_is 1 team_out_copy "$TMP/statelink2/" result.json 100 "$OD/x"
check "out: a device is refused" rc_is 1 team_out_copy /dev null 100 "$OD/dev"
check "out: a symlinked out dir is refused" rc_is 1 team_out_copy "$TMP/statelink2" result.json 100 "$OD/x"

echo "-- sourcing"
check "sourcing prints nothing and leaves shell options alone" bash -c "
  set -u
  out=\$(. '$LIB' 2>&1)
  [ -z \"\$out\" ]
  case \$- in *e*) exit 1 ;; esac"
check "lib is not executable" test ! -x "$LIB"
check "lib uses the bash shebang" eq "$(head -n 1 "$LIB")" "#!/bin/bash"

echo "-- team_resolve_link"
RL="$(mktemp -d)"
trap 'rm -rf "$RL"' EXIT
mkdir -p "$RL/real" "$RL/home"
echo x >"$RL/real/file"
ln -s "$RL/real/file" "$RL/home/abs"
ln -s ../real/file "$RL/home/rel"
ln -s abs "$RL/home/hop"
ln -s loop-b "$RL/home/loop-a"
ln -s loop-a "$RL/home/loop-b"
ln -s "$RL/nowhere/gone" "$RL/home/dangling"
RLP="$(cd "$RL" && pwd -P)"
# shellcheck source=bin/team-lib.sh
. "$LIB"
check "a plain file resolves to itself" eq "$(team_resolve_link "$RL/real/file")" "$RLP/real/file"
check "an absolute link resolves to its target" eq "$(team_resolve_link "$RL/home/abs")" "$RLP/real/file"
check "a relative link resolves to its target" eq "$(team_resolve_link "$RL/home/rel")" "$RLP/real/file"
check "a chain of links resolves to the final file" eq "$(team_resolve_link "$RL/home/hop")" "$RLP/real/file"
mkdir -p "$RL/real/deep" "$RL/hdir/sub"
echo y >"$RL/real/target"
ln -s "$RL/real/deep" "$RL/hdir/sub/linkdir"
ln -s ../target "$RL/real/deep/lnk"
check "a relative link through a symlinked directory resolves physically, not textually" eq "$(team_resolve_link "$RL/hdir/sub/linkdir/lnk")" "$RLP/real/target"
check "team_realpath of a name under a symlinked directory's .. is physical" eq "$(team_realpath "$RL/hdir/sub/linkdir/../target")" "$RLP/real/target"
check "a loop fails" rc_is 1 team_resolve_link "$RL/home/loop-a"
check "a dangling link resolves to its target path" eq "$(team_resolve_link "$RL/home/dangling")" "$RL/nowhere/gone"

echo "-- authority split"
AUTH="$REPO/bin/team-authority.sh"
check "team-authority.sh exists" test -f "$AUTH"
for name in 'DENY_RULES=' '_TEAM_HARD_DENY=' 'team_protection_missing()' '_team_b64url()' 'team_app_jwt()' '_team_app_call()' '_team_app_answered()' '_team_app_scoped()' '_team_app_bot_identity()' '_team_app_token()' 'team_app_token()' 'team_app_slug()'; do
  check "team-lib.sh no longer defines $name" bash -c '! awk -v n="$2" "index(\$0, n) == 1 { f = 1 } END { exit !f }" "$1"' _ "$LIB" "$name"
  check "team-authority.sh defines $name" bash -c 'awk -v n="$2" "index(\$0, n) == 1 { f = 1 } END { exit !f }" "$1"' _ "$AUTH" "$name"
done
check "sourcing team-lib.sh defines the moved functions and constants" bash -c '. "$1"; [ -n "$DENY_RULES" ] && [ -n "$_TEAM_HARD_DENY" ] && declare -F team_protection_missing team_app_jwt team_app_token _team_app_token >/dev/null' _ "$LIB"
AS="$(mktemp -d)"
cp "$LIB" "$AS/team-lib.sh"
check "team-lib.sh without team-authority.sh beside it fails loudly" bash -c 'out="$(bash -c ". \"\$1\"" _ "$1" 2>&1)" && exit 1; case "$out" in *team-authority.sh*) exit 0 ;; esac; exit 1' _ "$AS/team-lib.sh"
mkdir -p "$AS/bin" "$AS/home"
cp "$AUTH" "$AS/bin/team-authority.sh"
ln -s "$LIB" "$AS/home/team-lib.sh"
check "a symlink to team-lib.sh finds team-authority.sh beside the target" bash -c '. "$1"; declare -F team_app_token >/dev/null' _ "$AS/home/team-lib.sh"
mkdir -p "$AS/rel/real" "$AS/rel/home"
cp "$LIB" "$AS/rel/real/team-lib.sh"
cp "$AUTH" "$AS/rel/real/team-authority.sh"
ln -s ../real/team-lib.sh "$AS/rel/home/team-lib.sh"
check "a relative symlink finds team-authority.sh beside its target" bash -c '. "$1"; declare -F team_app_token >/dev/null' _ "$AS/rel/home/team-lib.sh"
ln -s team-lib.sh "$AS/rel/real/alias.sh"
check "a bare-name symlink finds team-authority.sh beside its target" bash -c '. "$1"; declare -F team_app_token >/dev/null' _ "$AS/rel/real/alias.sh"
rm -rf "$AS"

echo
echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

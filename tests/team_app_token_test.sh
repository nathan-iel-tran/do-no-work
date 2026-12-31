#!/bin/bash
# shellcheck disable=SC2016 # bash -c and jq programs hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
app() { printf '%s/app' "$FAKE"; }
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
cachedir() { printf '%s/cache/%s' "$TEAM_STATE_DIR" "$KEY"; }
where() { grep -rlF -- "$1" "$TEAM_STATE_DIR" "$FAKE/gh" "$FAKE/claude/calls" "$T/err.all" 2>/dev/null || true; }
key_line() { sed -n 2p "$1"; }
fullenv_all() { cat "$FAKE/claude/calls"/eng.*.fullenv; }
no_post() { ! fake_app_requests | grep -q '^POST'; }

blocked() {
  local name="$1" why="$2"
  check "$name: no engineer" eq "$(nclaude)" 0
  check "$name: blocked" eq "$(rec $KEY '.status')" blocked
  check "$name: the reason says why" has "$(rec $KEY '.reason')" "$why"
  check "$name: needs-human" has "$(labels_of)" needs-human
  check "$name: claimed:eng is released" lacks "$(labels_of)" claimed:eng
  check "$name: no worktree was made" test ! -e "$(wt1)"
  check "$name: the issue comment says why" has "$(comments)" "$why"
  check "$name: the issue comment names no command" lacks "$(comments)" fake-app
}
export FAKE_APP_SCAN=1
REAL_OPENSSL="$(command -v openssl)"
SHIM="$TMP/shim"
mkdir -p "$SHIM"
printf '#!/bin/bash\nprintf "%%s\\n" "$*" >>"$FAKE/app/openssl-argv.log"\nexec %q "$@"\n' "$REAL_OPENSSL" >"$SHIM/openssl"
chmod +x "$SHIM/openssl"

echo "-- a run gets a token for its one repo"
fx_new_env
fx_run
check "the engineer started" eq "$(nclaude)" 1
check "the installation is looked up for the repo, one token is requested, then the bot is named" eq "$(fake_app_requests)" "$(printf 'GET https://api.github.com/repos/o/app/installation\nPOST https://api.github.com/app/installations/4242/access_tokens\nGET https://api.github.com/app\nGET https://api.github.com/users/fake-eng-app%%5Bbot%%5D')"
check "the token request names one repo and three permissions, nothing else" eq "$(jq -cS . <<<"$(fake_app_bodies)")" '{"permissions":{"contents":"write","issues":"write","pull_requests":"write"},"repositories":["app"]}'
check "the App endpoints carried a JWT that verifies against the App's key" eq "$(sort -u "$(app)/jwt-valid.log")" true
check "that is three JWT-signed requests" eq "$(wc -l <"$(app)/jwt-valid.log" | tr -d ' ')" 3
check "the bot user lookup carried the installation token, not the JWT" eq "$(cat "$(app)/users-auth.log")" ghs_FakeToken1
env_text="$(cat "$(claude_file fullenv)")"
check "GH_TOKEN is the minted token" has "$env_text" 'GH_TOKEN=ghs_FakeToken1'
check "GITHUB_TOKEN is the minted token" has "$env_text" 'GITHUB_TOKEN=ghs_FakeToken1'
check "gh starts from an empty per-run config directory" has "$env_text" "GH_CONFIG_DIR=$(cachedir)/gh"
check "that directory exists" test -d "$(cachedir)/gh"
jwt="$(head -n 1 "$(app)/jwts.log")"
check "no JWT is in a curl argument" lacks "$(cat "$(app)/argv.log")" "${jwt##*.}"
check "the token is in the engineer's environment and nowhere the dispatcher writes" eq "$(where ghs_FakeToken1)" "$(claude_file fullenv)"
check "the JWT signature is nowhere the dispatcher writes" eq "$(where "${jwt##*.}")" ""
check "no byte of the key is anywhere the dispatcher writes" eq "$(where "$(key_line "$FAKE_APP_KEY_FILE")")" ""
check "the key is in no environment" lacks "$env_text" "$(key_line "$FAKE_APP_KEY_FILE")"
check "the log says a token was minted, without it" has "$(errall)" 'engineer token for o/app'
check "the scratch listing ran while the requests were made" has "$(cat "$(app)/scratch.log")" jwt-input
check "the key command saw no secret file in the dispatcher's scratch directory" lacks "$(cat "$(app)/scratch.log")" app-secret
check "the requests saw no response file there" lacks "$(cat "$(app)/scratch.log")" app-response
check "no file in the scratch directory held the key while the requests ran" eq "$(cat "$(app)/scratch-key-files.log")" ""

echo "-- the engineer commits as the App's bot"
fx_new_env
fx_cfg '. + {eng_env: ["FAKE*", "GIT_*"]}'
export FAKE_ENGINEER_CMD='printf x >note.txt; git add note.txt; git commit -q -m plain >"$FAKE/commit.out" 2>&1; echo "$?" >"$FAKE/commit.rc"; git log -1 --format="%an|%ae|%cn|%ce" >"$FAKE/commit.who"'
fx_run
unset FAKE_ENGINEER_CMD
env_text="$(cat "$(claude_file fullenv)")"
bot=fake-eng-app
check "a plain git commit in the worktree succeeds" eq "$(cat "$FAKE/commit.rc")" 0
check "author and committer are the bot" eq "$(cat "$FAKE/commit.who")" "$bot[bot]|777+$bot[bot]@users.noreply.github.com|$bot[bot]|777+$bot[bot]@users.noreply.github.com"
check "one GIT_AUTHOR_NAME, the bot's" eq "$(printf '%s\n' "$env_text" | grep -c '^GIT_AUTHOR_NAME=')" 1
check "the owner's identity variable is gone" lacks "$env_text" 'GIT_AUTHOR_NAME=t'
check "the host's identity was not used" lacks "$(cat "$FAKE/commit.who")" 't@example.com'

echo "-- eng_git_identity wins over the bot"
fx_new_env
fx_cfg '. + {eng_git_identity: {name: "Team Bot", email: "bot@example.com"}}'
export FAKE_ENGINEER_CMD='printf x >note.txt; git add note.txt; git commit -q -m plain; git log -1 --format="%an|%ae|%cn|%ce" >"$FAKE/commit.who"'
fx_run
unset FAKE_ENGINEER_CMD
check "override: author and committer are the configured identity" eq "$(cat "$FAKE/commit.who")" "Team Bot|bot@example.com|Team Bot|bot@example.com"
check "override: the bot was not looked up" eq "$(fake_app_requests | grep -cE 'api.github.com/app$|/users/')" 0

echo "-- no identity: the run is refused before launch"
fx_new_env
mkdir -p "$(app)"
echo 404 >"$(app)/bot_status"
fx_run
blocked "bot user not found" 'cannot resolve the engineer git identity'
check "bot user not found: the log says so" has "$(errall)" 'cannot resolve the engineer git identity'

fx_new_env
mkdir -p "$(app)"
echo 404 >"$(app)/app_status"
fx_run
blocked "App not found" 'cannot resolve the engineer git identity'

fx_new_env
mkdir -p "$(app)"
printf 'bad\nslug' >"$(app)/slug"
fx_run
blocked "slug with a newline" 'cannot resolve the engineer git identity'

echo "-- git over https in the engineer env gets the token from the environment"
fx_new_env
printf '[credential]\n\thelper = !echo username=owner; echo password=owner-stored-secret; true\n' >"$T/home/.gitconfig"
export FAKE_ENGINEER_CMD='printf "protocol=https\nhost=github.com\n\n" | git credential fill >"$FAKE/cred.out" 2>"$FAKE/cred.err"; printf "protocol=https\nhost=example.com\n\n" | GIT_TERMINAL_PROMPT=0 git credential fill >"$FAKE/cred.other" 2>&1'
fx_run
unset FAKE_ENGINEER_CMD
check "git credential fill for github.com returns the App token" has "$(cat "$FAKE/cred.out")" 'password=ghs_FakeToken1'
check "the username is x-access-token" has "$(cat "$FAKE/cred.out")" 'username=x-access-token'
check "the owner's stored helper was not asked" lacks "$(cat "$FAKE/cred.out")" owner-stored-secret
check "another host gets no App token" lacks "$(cat "$FAKE/cred.other")" ghs_FakeToken1
env_text="$(cat "$(claude_file fullenv)")"
check "the helper is in the environment" has "$(grep '^GIT_CONFIG_VALUE_' <<<"$env_text")" 'GIT_CONFIG_VALUE_1=!'
check "the helper carries no token" lacks "$(grep '^GIT_CONFIG_VALUE_' <<<"$env_text")" ghs_FakeToken1
check "the token is in no file under the state directory" eq "$(grep -rlF ghs_FakeToken1 "$TEAM_STATE_DIR" || true)" ""

echo "-- existing GIT_CONFIG_* entries in eng_env keep working"
fx_new_env
fx_cfg '. + {eng_env: ["FAKE*", "GIT_*"]}'
export FAKE_ENGINEER_CMD='printf "protocol=https\nhost=github.com\n\n" | git credential fill >"$FAKE/cred.out" 2>&1; git config --get user.fromenv >"$FAKE/fromenv.out" 2>&1'
GIT_CONFIG_COUNT=1 GIT_CONFIG_KEY_0=user.fromenv GIT_CONFIG_VALUE_0=kept fx_run
unset FAKE_ENGINEER_CMD
check "the helper still answers" has "$(cat "$FAKE/cred.out")" 'password=ghs_FakeToken1'
check "the owner's entry survived" eq "$(cat "$FAKE/fromenv.out")" kept

echo "-- a zero-padded GIT_CONFIG_COUNT is read as decimal"
fx_new_env
fx_cfg '. + {eng_env: ["FAKE*", "GIT_*"]}'
GIT_CONFIG_COUNT=08 GIT_CONFIG_KEY_0=user.p0 GIT_CONFIG_VALUE_0=v GIT_CONFIG_KEY_1=user.p1 GIT_CONFIG_VALUE_1=v GIT_CONFIG_KEY_2=user.p2 GIT_CONFIG_VALUE_2=v GIT_CONFIG_KEY_3=user.p3 GIT_CONFIG_VALUE_3=v \
  GIT_CONFIG_KEY_4=user.p4 GIT_CONFIG_VALUE_4=v GIT_CONFIG_KEY_5=user.p5 GIT_CONFIG_VALUE_5=v GIT_CONFIG_KEY_6=user.p6 GIT_CONFIG_VALUE_6=v GIT_CONFIG_KEY_7=user.p7 GIT_CONFIG_VALUE_7=v fx_run
check "count 08: the engineer started" eq "$(nclaude)" 1
check "count 08: the count becomes 10" has "$(cat "$(claude_file fullenv)")" 'GIT_CONFIG_COUNT=10'

echo "-- the key reaches openssl on standard input only"
fx_new_env
mkdir -p "$(app)"
PATH="$SHIM:$PATH" fx_run
check "openssl was called to sign" has "$(cat "$(app)/openssl-argv.log")" 'dgst -sha256 -sign /dev/stdin'
check "no openssl argument holds a key byte" lacks "$(cat "$(app)/openssl-argv.log")" "$(key_line "$FAKE_APP_KEY_FILE")"
check "no openssl argument names a key file" lacks "$(cat "$(app)/openssl-argv.log")" "$FAKE_APP_KEY_FILE"

echo "-- the default commands read under ~/.config, whatever XDG_CONFIG_HOME says"
fx_new_env
fx_cfg 'del(.eng_app_id_command, .eng_app_key_command)'
mkdir -p "$T/home/.config/do-no-work/engineer-app"
cp "$FAKE_APP_KEY_FILE" "$T/home/.config/do-no-work/engineer-app/private-key.pem"
printf '%s\n' "$FAKE_APP_ID" >"$T/home/.config/do-no-work/engineer-app/app-id"
XDG_CONFIG_HOME="$T/elsewhere" fx_run
check "defaults: the engineer started" eq "$(nclaude)" 1
check "defaults: the JWT verified" eq "$(sort -u "$(app)/jwt-valid.log")" true

echo "-- the commands get no standard input"
fx_new_env
fx_cfg ". + {eng_app_key_command: \"read -t 2 x; [ \$? -eq 1 ] && cat $FAKE_APP_KEY_FILE\"}"
fx_run
check "stdin: the engineer started" eq "$(nclaude)" 1

echo "-- the dispatcher's own GitHub token never reaches the run"
fx_new_env
fx_cfg '. + {eng_env: ["FAKE*", "GIT_*", "GH_TOKEN", "GITHUB_TOKEN"]}'
GH_TOKEN=owner-gh-token GITHUB_TOKEN=owner-github-token fx_run
env_text="$(cat "$(claude_file fullenv)")"
check "one GH_TOKEN, the minted one" eq "$(printf '%s\n' "$env_text" | grep -c '^GH_TOKEN=')" 1
check "GH_TOKEN is the minted token" has "$env_text" 'GH_TOKEN=ghs_FakeToken1'
check "one GITHUB_TOKEN, the minted one" eq "$(printf '%s\n' "$env_text" | grep -c '^GITHUB_TOKEN=')" 1
check "the owner's value is gone" lacks "$env_text" owner-

echo "-- a resumed run mints its own token"
fx_new_env
export FAKE_CLAUDE_MODE=handoff
tick --once o/app#1
wait_run o__app__1
unset FAKE_CLAUDE_MODE
tick
wait_run o__app__1
check "two engineers ran" eq "$(nclaude)" 2
check "two tokens were requested" eq "$(cat "$(app)/count")" 2
check "each run holds its own" eq "$(fullenv_all | grep '^GH_TOKEN=' | sort -u | wc -l | tr -d ' ')" 2

echo "-- a PKCS#8 key works too"
fx_new_env
fx_cfg ". + {eng_app_key_command: \"cat $FAKE_APP_KEY8_FILE\"}"
fx_run
check "pkcs8: the engineer started" eq "$(nclaude)" 1
check "pkcs8: the JWT verified" eq "$(sort -u "$(app)/jwt-valid.log")" true

echo "-- the App is not configured: the run is refused"
fx_new_env
fx_cfg 'del(.eng_app_id_command, .eng_app_key_command)'
fx_run
blocked "defaults, no files" 'the engineer GitHub App is not configured'
check "defaults: names the failing command key" has "$(rec $KEY '.reason')" 'eng_app_id_command failed (exit 1)'
check "defaults: no request was sent" eq "$(fake_app_requests)" ""

fx_new_env
fx_cfg ". + {eng_app_key_command: \"cat $FAKE_APP_KEY_FILE >&2; exit 3\"}"
fx_run
blocked "key command fails" 'eng_app_key_command failed (exit 3)'
check "key command fails: no key byte on standard error reached a file" eq "$(where "$(key_line "$FAKE_APP_KEY_FILE")")" ""
check "key command fails: no key byte in the issue comment" lacks "$(comments)" "$(key_line "$FAKE_APP_KEY_FILE")"
check "key command fails: no request was sent" eq "$(fake_app_requests)" ""

fx_new_env
fx_cfg '. + {eng_app_id_command: "echo not an id!"}'
fx_run
blocked "junk ID" 'eng_app_id_command did not print an App ID'

fx_new_env
fx_cfg '. + {eng_app_id_command: "true"}'
fx_run
blocked "empty ID" 'eng_app_id_command did not print an App ID'

fx_new_env
fx_cfg '. + {eng_app_key_command: "echo hello"}'
fx_run
blocked "junk key" 'eng_app_key_command did not print a private key'

fx_new_env
fx_cfg '. + {eng_app_key_command: "sleep 30"}'
TEAM_APP_COMMAND_SECS=4 fx_run
blocked "slow key command" 'eng_app_key_command timed out after 4s'

fx_new_env
fx_cfg '. + {eng_app_key_command: "echo x PRIVATE KEY-----"}'
fx_run
blocked "unusable key" 'cannot sign the App JWT'

fx_new_env
other="$TMP/other-key.pem"
openssl genrsa -out "$other" 2048 2>/dev/null
fx_cfg ". + {eng_app_key_command: \"cat $other\"}"
fx_run
blocked "wrong key" 'GitHub rejected the App JWT'
check "wrong key: it never got as far as a token" no_post

echo "-- GitHub refuses or answers too wide: the run is refused"
fx_new_env
mkdir -p "$(app)"
echo 404 >"$(app)/installation_status"
fx_run
blocked "not installed" 'the App is not installed on o/app'
check "not installed: no token was requested" no_post

fx_new_env
mkdir -p "$(app)"
echo 422 >"$(app)/token_status"
fx_run
blocked "token refused" 'GitHub answered HTTP 422'
check "token refused: the response body is not in the comment" lacks "$(comments)" BODYMARKER7
check "token refused: the response body is not in the record" lacks "$(rec $KEY '.reason')" BODYMARKER7
check "token refused: the response body is only in the dispatcher's log" has "$(errall)" BODYMARKER7

fx_new_env
mkdir -p "$(app)"
: >"$(app)/token_wide_repo"
fx_run
blocked "second repo" 'token that is not scoped to o/app'

fx_new_env
mkdir -p "$(app)"
: >"$(app)/token_wide_perm"
fx_run
blocked "extra permission" 'token that is not scoped to o/app'

fx_new_env
mkdir -p "$(app)"
: >"$(app)/token_no_repos"
fx_run
blocked "no repository list" 'token that is not scoped to o/app'
check "no repository list: the token went nowhere" eq "$(where ghs_FakeToken1)" ""

echo "-- the fake curl verifies each JWT once and still rejects every bad one"
fx_new_env
b64url() { openssl base64 -A | tr '+/' '-_' | tr -d '='; }
mkjwt() {
  local now h p s
  now="$(date +%s)"
  h="$(printf '{"alg":"RS256","typ":"JWT"}' | b64url)"
  p="$(printf '{"iss":"%s","iat":%s,"exp":%s}' "$1" $((now - 10)) $((now + ${2:-580})) | b64url)"
  s="$(printf '%s.%s' "$h" "$p" | openssl dgst -sha256 -sign "$FAKE_APP_KEY_FILE" -binary | b64url)"
  printf '%s.%s.%s' "$h" "$p" "$s"
}
fcurl() { printf 'header = "Authorization: Bearer %s"\n' "$1" | bash "$REPO/tests/fixtures/team-app/fake-curl" -sS -K - https://api.github.com/app 2>&1; }
good="$(mkjwt "$FAKE_APP_ID")"
check "a good JWT is accepted" has "$(fcurl "$good")" '"slug"'
verifies() { grep -c -- '-verify' "$(app)/openssl-argv.log" || true; }
fx_new_env
mkdir -p "$(app)"
good="$(mkjwt "$FAKE_APP_ID")"
check "a good JWT is accepted with openssl in the path" has "$(PATH="$SHIM:$PATH" fcurl "$good")" '"slug"'
check "the same JWT is accepted again from the cache" has "$(PATH="$SHIM:$PATH" fcurl "$good")" '"slug"'
check "the cache hit ran no second signature verification" eq "$(verifies)" 1
check "a cached JWT is rejected once it has expired" has "$(FAKE_APP_NOW=$(($(date +%s) + 1000)) fcurl "$good")" 'could not be decoded'
check "an expired JWT that was never cached is rejected" has "$(fcurl "$(mkjwt "$FAKE_APP_ID" -5)")" 'could not be decoded'
: >"$(app)/openssl-argv.log"
PATH="$SHIM:$PATH" fcurl "$(mkjwt "$FAKE_APP_ID" 570)" >/dev/null
PATH="$SHIM:$PATH" fcurl "$(mkjwt 1)" >/dev/null
check "each call verifies against its own signature file" eq "$(grep -o -- '-signature [^ ]*' "$(app)/openssl-argv.log" | sort -u | wc -l | tr -d ' ')" 2
sig="${good##*.}"
flip=A
[ "${sig:0:1}" != A ] || flip=B
check "a JWT with a changed signature is rejected after a good one was cached" has "$(fcurl "${good%.*}.$flip${sig:1}")" 'could not be decoded'
check "a JWT with a changed payload is rejected after a good one was cached" has "$(fcurl "${good%%.*}.e30.${good##*.}")" 'could not be decoded'
check "a prefix of a cached JWT is rejected" has "$(fcurl "${good%.*}")" 'could not be decoded'
check "a malformed JWT is rejected" has "$(fcurl "not-a-jwt")" 'could not be decoded'
check "an empty JWT is rejected" has "$(fcurl "")" 'could not be decoded'
check "a JWT for another App id is rejected" has "$(fcurl "$(mkjwt 1)")" 'could not be decoded'
printf '%s' "${good%?}" >"$(app)/verified.log"
check "a cache holding a half-written line never passes that prefix" has "$(fcurl "${good%?}")" 'could not be decoded'
: >"$(app)/verified.log"
fcurl "$good" >/dev/null
fcurl "$good" >/dev/null
check "the cache lists a verified JWT once however often it is used" eq "$(grep -cF "$good " "$(app)/verified.log")" 1

echo "-- the fake curl's leak scan finds a leaked key when asked to scan"
fx_new_env
mkdir -p "$TMPDIR/team-dispatch.leak"
sed -n 2p "$FAKE_APP_KEY_FILE" >"$TMPDIR/team-dispatch.leak/key-copy"
FAKE_APP_SCAN=1 fcurl "$(mkjwt "$FAKE_APP_ID")" >/dev/null
check "the scan names the file holding the key" has "$(cat "$(app)/scratch-key-files.log")" key-copy
fx_new_env
mkdir -p "$TMPDIR/team-dispatch.leak"
sed -n 2p "$FAKE_APP_KEY_FILE" >"$TMPDIR/team-dispatch.leak/key-copy"
FAKE_APP_SCAN= fcurl "$(mkjwt "$FAKE_APP_ID")" >/dev/null
check "with the scan off no key scan log is written" test ! -e "$(app)/scratch-key-files.log"
check "with the scan off no scratch listing is written" test ! -e "$(app)/scratch.log"

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

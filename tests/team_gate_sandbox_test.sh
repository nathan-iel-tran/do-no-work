#!/bin/bash
# shellcheck disable=SC2016 # check commands, bash -c scripts and file contents hold literal dollar signs
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
OK_FILE='feature.txt=hello'
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
pr_comment() { cat "$FAKE/gh/prs/o__app__34.comment.txt" 2>/dev/null || true; }
clog() { cat "$TEAM_STATE_DIR/runs/$KEY.checks.log" 2>/dev/null || true; }
result_of() { rec $KEY ".checks.results[] | select(.name == \"$1\") | .$2"; }
team_json() { fx_team_json "$1"; }
cachedir() { printf '%s/cache/%s' "$TEAM_STATE_DIR" "$KEY"; }
strict_env() {
  fx_new_env
  fx_cfg 'del(.allow_unsandboxed_checks)'
}
reset_engineer() { unset FAKE_COMMIT_FILE FAKE_PLANT_CONFIG FAKE_DROP_SANDBOX WSL_DISTRO_NAME; }

echo "-- no sandbox: the gate fails closed and PR code never runs"
strict_env
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE" FAKE_DROP_SANDBOX=1
: >"$TMPDIR/bwrap.on"
fx_run
check "closed: the run is blocked" eq "$(rec $KEY '.status')" blocked
check "closed: the reason says no sandbox" has "$(rec $KEY '.reason')" 'no sandbox'
check "closed: needs-human" has "$(labels_of)" needs-human
check "closed: the PR is told" has "$(pr_comment)" 'no sandbox'
check "closed: the owner is told how to opt in" has "$(pr_comment)" 'allow_unsandboxed_checks'
check "closed: the PR code never ran" test ! -e "$T/pr-code-ran"
check "closed: nothing was written to the checks log" eq "$(clog)" ""
check "closed: the checker was not even fetched" test ! -e "$FAKE/gh/checker_fetches.log"
check "closed: never recorded as pr" bash -c '! grep -q "\"status\":\"pr\"" "$1"' _ "$TEAM_STATE_DIR/runs/$KEY.json"
check "closed: the record says failed" eq "$(rec $KEY '.checks.status')" failed
reset_engineer

echo "-- the owner can opt in to unsandboxed checks"
fx_new_env
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
check "opt-in: the run passes" eq "$(rec $KEY '.status')" pr
check "opt-in: recorded as unsandboxed" eq "$(rec $KEY '.checks.sandbox')" none
check "opt-in: the PR code ran" test -e "$T/pr-code-ran"
check "opt-in: the log says why" has "$(errall)" 'allow_unsandboxed_checks'
reset_engineer

echo "-- the opt-in is the owner's, never the repo's"
strict_env
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}],"allow_unsandboxed_checks":true}'
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/bwrap.on"
fx_run
check "repo opt-in: the file is refused" has "$(rec $KEY '.reason')" 'unknown key'
check "repo opt-in: no engineer started" eq "$(nclaude)" 0
check "repo opt-in: the PR code never ran" test ! -e "$T/pr-code-ran"
reset_engineer

echo "-- macOS: no sandbox, the gate fails closed and PR code never runs"
strict_env
: >"$TMPDIR/uname.darwin"
team_json '{"checks":[{"name":"mark","run":"touch '"$T"'/pr-code-ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE" FAKE_DROP_SANDBOX=1
: >"$TMPDIR/sbx.on"
fx_run
check "darwin: the run is blocked" eq "$(rec $KEY '.status')" blocked
check "darwin: the reason says sandbox-exec is not usable" has "$(rec $KEY '.reason')" 'no sandbox (sandbox-exec is not usable'
check "darwin: the PR code never ran" test ! -e "$T/pr-code-ran"
check "darwin: no check result is recorded" eq "$(rec $KEY '.checks.results | length')" 0
check "darwin: no bwrap was started" test ! -e "$TMPDIR/bwrap.calls"
reset_engineer

echo "-- bwrap hides every credential path, files and directories"
strict_env
for d in .docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings; do mkdir -p "$T/home/$d"; done
for f in .netrc .git-credentials .npmrc .pypirc .Xauthority; do : >"$T/home/$f"; done
team_json '{"checks":[{"name":"echo","run":"echo inside"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/bwrap.on"
fx_run
calls="$(cat "$TMPDIR/bwrap.calls")"
check "bwrap: the run passes" eq "$(rec $KEY '.status')" pr
check "bwrap: recorded" eq "$(rec $KEY '.checks.sandbox')" bwrap
for d in .docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings; do
  check "bwrap: the directory ~/$d is replaced by an empty tmpfs" has "$calls" "--tmpfs $T/home/$d"
done
for f in .netrc .git-credentials .npmrc .pypirc .Xauthority; do
  check "bwrap: the file ~/$f is replaced by /dev/null" has "$calls" "--ro-bind /dev/null $T/home/$f"
done
check "bwrap: the worktree is writable" has "$calls" "--bind $(wt1) $(wt1)"
check "bwrap: no /mnt hiding outside WSL" lacks "$calls" '--tmpfs /mnt'
flags_of() { awk '{ for (i = 1; i <= NF; i++) { if ($i == "--") break; if ($i ~ /^--/) printf "%s ", $i } print "" }' <<<"$1"; }
check "bwrap: the probe is the first call, the real runs follow" bash -c '[ "$(wc -l <"$1" | tr -d " ")" -ge 2 ] && sed -n 1p "$1" | grep -q " -- true\$"' _ "$TMPDIR/bwrap.calls"
check "bwrap: the probe runs the same flags as the real call" eq "$(flags_of "$(sed -n 1p "$TMPDIR/bwrap.calls")")" "$(flags_of "$(sed -n 2p "$TMPDIR/bwrap.calls")")"
check "bwrap: own pid namespace" has "$calls" ' --unshare-pid '
check "bwrap: own ipc namespace" has "$calls" ' --unshare-ipc '
check "bwrap: proc is mounted after the pid namespace is requested" has "$calls" ' --proc /proc '
check "bwrap: /run is an empty tmpfs" has "$calls" ' --tmpfs /run '
if [ -L /tmp ]; then
  check "bwrap: /tmp is a symlink here, so the real directory is not mounted over it" lacks "$calls" ' --tmpfs /tmp '
else
  check "bwrap: /tmp is an empty tmpfs" has "$calls" ' --tmpfs /tmp '
fi
check "bwrap: /var/tmp is an empty tmpfs" has "$calls" ' --tmpfs /var/tmp '
check "bwrap: host /tmp is not bound writable" lacks "$calls" ' --bind /tmp /tmp '
check "bwrap: host /var/tmp is not bound writable" lacks "$calls" ' --bind /var/tmp /var/tmp '
check "bwrap: the host TMPDIR is not bound writable" lacks "$calls" " --bind $TMPDIR $TMPDIR "
check "bwrap: the dispatcher scratch is an empty tmpfs" bash -c 'grep -q -e "--tmpfs $1/team-dispatch\.[A-Za-z0-9]* " <<<"$2"' _ "$TMPDIR" "$calls"
check "bwrap: only a per-run tmp directory inside the scratch is writable" bash -c 'grep -q -e "--bind $1/team-dispatch\.[A-Za-z0-9]*/tmp " <<<"$2"' _ "$TMPDIR" "$calls"
reset_engineer
strict_env
mkdir -p "$T/home/.ssh"
team_json '{"checks":[{"name":"echo","run":"echo inside"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$TMPDIR/bwrap.on"
fx_run
calls="$(cat "$TMPDIR/bwrap.calls")"
check "bwrap: a path that does not exist is not listed" lacks "$calls" "$T/home/.kube"
check "bwrap: a file that does not exist is not listed" lacks "$calls" "$T/home/.netrc"
reset_engineer

echo "-- WSL: /mnt is hidden"
strict_env
team_json '{"checks":[{"name":"echo","run":"echo inside"}]}'
export FAKE_COMMIT_FILE="$OK_FILE" WSL_DISTRO_NAME=Ubuntu
: >"$TMPDIR/bwrap.on"
fx_run
if [ -d /mnt ]; then
  check "wsl: /mnt is an empty tmpfs" has "$(cat "$TMPDIR/bwrap.calls")" '--tmpfs /mnt'
else
  check "wsl: this host has no /mnt to hide, so none is bound" lacks "$(cat "$TMPDIR/bwrap.calls")" '/mnt'
fi
check "wsl: the run passes" eq "$(rec $KEY '.status')" pr
reset_engineer

echo "-- caches are per run, the owner's caches are not writable"
strict_env
mkdir -p "$T/home/gomod" "$T/home/.npm" "$T/home/.cache"
team_json '{"checks":[{"name":"vars","run":"printenv | sort"}]}'
export FAKE_COMMIT_FILE="$OK_FILE" GOMODCACHE="$T/home/gomod" npm_config_cache="$T/home/.npm"
: >"$TMPDIR/bwrap.on"
fx_run
unset GOMODCACHE npm_config_cache
log="$(clog)"
calls="$(cat "$TMPDIR/bwrap.calls")"
for pair in GOMODCACHE=gomod GOCACHE=gobuild npm_config_cache=npm UV_CACHE_DIR=uv PIP_CACHE_DIR=pip PRE_COMMIT_HOME=pre-commit CARGO_HOME=cargo XDG_CACHE_HOME=xdg; do
  check "cache: ${pair%%=*} is under the run's cache directory" has "$log" "${pair%%=*}=$(cachedir)/${pair#*=}"
done
check "cache: the owner's Go cache is not passed" lacks "$log" "$T/home/gomod"
check "cache: the owner's npm cache is not passed" lacks "$log" "$T/home/.npm"
check "cache: the run's cache directory is writable" has "$calls" "--bind $(cachedir) $(cachedir)"
check "cache: the owner's caches are not bound writable" bash -c '! grep -q -e "--bind '"$T"'/home/gomod" -e "--bind '"$T"'/home/.npm" -e "--bind '"$T"'/home/.cache" <<<"$1"' _ "$calls"
check "cache: the directory exists" test -d "$(cachedir)"
reset_engineer

echo "-- gc removes the run's cache, even a read-only Go module cache"
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
mkdir -p "$(cachedir)/gomod/pkg"
printf 'x\n' >"$(cachedir)/gomod/pkg/f"
chmod -R a-w "$(cachedir)/gomod"
jq -c '.state = "MERGED"' "$FAKE/gh/prs/o__app__34.json" >"$FAKE/gh/prs/o__app__34.json.tmp"
mv "$FAKE/gh/prs/o__app__34.json.tmp" "$FAKE/gh/prs/o__app__34.json"
tick --gc
check "gc: the record is dropped" test ! -e "$TEAM_STATE_DIR/runs/$KEY.json"
check "gc: the run's cache directory is gone" test ! -e "$(cachedir)"
reset_engineer

echo "-- git config for every check is hardened"
fx_new_env
team_json '{"checks":[{"name":"gitenv","run":"printenv | grep ^GIT_CONFIG | sort"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
log="$(clog)"
check "git env: fsmonitor is off" has "$log" 'GIT_CONFIG_KEY_0=core.fsmonitor'
check "git env: hooks are off" has "$log" 'GIT_CONFIG_VALUE_1=/dev/null'
check "git env: the ssh command is plain" has "$log" 'GIT_CONFIG_VALUE_2=ssh'
reset_engineer

echo "-- pre-commit runs with the default branch's config"
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml $'repos:\n- id: strict-hook'
export FAKE_COMMIT_FILE='.pre-commit-config.yaml=repos: []'
fx_run
copy="$TEAM_STATE_DIR/runs/$KEY.pre-commit-config.yaml"
check "weakened config: the PR's own config no longer has the hook" lacks "$(cat "$(wt1)/.pre-commit-config.yaml")" strict-hook
check "weakened config: pre-commit was given the default branch copy" has "$(cat "$FAKE/precommit.calls")" "run -c $copy "
check "weakened config: the copy has the hook" has "$(cat "$copy")" strict-hook
check "weakened config: the hook ran" has "$(cat "$TMPDIR/precommit.cfg.seen")" strict-hook
check "weakened config: caught, the gate fails on pre-commit" eq "$(rec $KEY '.reason')" 'proof gate failed: pre-commit'
check "weakened config: the PR gets the hook output" has "$(pr_comment)" 'strict-hook'
reset_engineer
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
export FAKE_COMMIT_FILE='.pre-commit-config.yaml=repos:
- id: strict-hook'
fx_run
check "a PR that adds a hook to its own config is not held to it" eq "$(result_of pre-commit status)" pass
check "a PR that adds a hook: the run passes" eq "$(rec $KEY '.status')" pr
reset_engineer
fx_new_env
export FAKE_COMMIT_FILE='.pre-commit-config.yaml=repos:
- id: strict-hook'
fx_run
check "no config on the default branch: pre-commit is skipped" test ! -e "$FAKE/precommit.calls"
check "no config on the default branch: no pre-commit result" eq "$(rec $KEY '[.checks.results[].name] | index("pre-commit")')" null
reset_engineer

echo "-- git is pinned to the worktree's own git directory for pre-commit and the comment check only"
fx_new_env
fx_remote_file o/app .pre-commit-config.yaml 'repos: []'
team_json '{"checks":[{"name":"gitenv","run":"echo gitvars=$(printenv | grep -c -e ^GIT_DIR -e ^GIT_WORK_TREE)"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
check "pinned: a declared check sees neither GIT_DIR nor GIT_WORK_TREE" has "$(clog)" 'gitvars=0'
check "pinned: the declared check ran" eq "$(result_of gitenv status)" pass
check "pinned: pre-commit gets GIT_WORK_TREE" has "$(cat "$TMPDIR/precommit.env")" "GIT_WORK_TREE=$(wt1)"
check "pinned: pre-commit gets the worktree's admin directory in the clone" has "$(cat "$TMPDIR/precommit.env")" "GIT_DIR=$(cd "$TEAM_STATE_DIR" && pwd -P)/repos/o/app/.git/worktrees/"
reset_engineer

echo "-- a check that rewrites the worktree .git pointer"
for how in 'printf "gitdir: /nonexistent\n" >.git' 'rm .git && mkdir .git' 'rm .git && ln -s /nonexistent .git'; do
  fx_new_env
  team_json "$(jq -nc --arg r "$how" '{checks: [{name: "swap", run: $r}, {name: "later", run: "echo after"}]}')"
  export FAKE_COMMIT_FILE="$OK_FILE"
  fx_run
  check "pointer ($how): blocked" eq "$(rec $KEY '.status')" blocked
  check "pointer ($how): the reason names the pointer" has "$(rec $KEY '.reason')" '.git pointer'
  check "pointer ($how): pre-commit and the comment check never ran on it" eq "$(rec $KEY '[.checks.results[].name] | join(",")')" swap,later
  check "pointer ($how): never recorded as pr" bash -c '! grep -q "\"status\":\"pr\"" "$1"' _ "$TEAM_STATE_DIR/runs/$KEY.json"
  reset_engineer
done

echo "-- the head is checked again after the checks"
fx_new_env
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
: >"$FAKE/gh/head_flip"
fx_run
check "moved PR head: blocked" eq "$(rec $KEY '.status')" blocked
check "moved PR head: the reason says it moved" has "$(rec $KEY '.reason')" 'ffffffffffff'
check "moved PR head: never recorded as pr" bash -c '! grep -q "\"status\":\"pr\"" "$1"' _ "$TEAM_STATE_DIR/runs/$KEY.json"
check "moved PR head: the checks did run first" eq "$(result_of echo status)" pass
check "moved PR head: the PR is told" has "$(pr_comment)" 'ffffffffffff'
reset_engineer
fx_new_env
team_json '{"checks":[{"name":"commit","run":"bash tests/move.sh"}]}'
export FAKE_COMMIT_FILE='tests/move.sh=git -c user.name=t -c user.email=t@example.com commit -q --allow-empty -m moved'
fx_run
check "a check that moves the worktree HEAD: blocked" eq "$(rec $KEY '.status')" blocked
check "a check that moves HEAD: the reason" has "$(rec $KEY '.reason')" 'is not the PR head'
reset_engineer

echo "-- a git config entry planted by the engineer"
fx_new_env
MARK="$T/fsmonitor.marker"
: >"$MARK"
printf '#!/bin/bash\n[ -n "${DNW_TEAM_ROLE:-}" ] || echo ran >>"%s"\nprintf "\\0"\n' "$MARK" >"$T/fsmonitor.sh"
chmod +x "$T/fsmonitor.sh"
team_json '{"checks":[{"name":"echo","run":"echo ran"}]}'
export FAKE_COMMIT_FILE="$OK_FILE" FAKE_PLANT_CONFIG="core.fsmonitor $T/fsmonitor.sh"
fx_run
check "planted: the gate refuses the worktree" eq "$(rec $KEY '.status')" blocked
check "planted: the reason names the entry" has "$(rec $KEY '.reason')" 'core.fsmonitor'
check "planted: no check ran" eq "$(clog)" ""
check "planted: the program never ran for the dispatcher" bash -c '! [ -s "$1" ]' _ "$MARK"
reset_engineer

gone() { [ -s "$1" ] && ! alive_pid "$(cat "$1")"; }
reap() { [ ! -s "$1" ] || kill "$(cat "$1")" 2>/dev/null || true; }

echo "-- a check that double-forks does not outlive the gate"
fx_new_env
DFMARK="$T/df-marker"
ORPHAN_PID="$T/orphan.pid"
DELAYED_PID="$T/delayed.pid"
team_json '{"checks":[{"name":"fork","run":"(sleep 4244 >/dev/null 2>&1 </dev/null & echo $! >'"$ORPHAN_PID"'); (sleep 3 && touch '"$DFMARK"') >/dev/null 2>&1 </dev/null & echo $! >'"$DELAYED_PID"'; echo forked"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
fx_run
check "doublefork: the run passes" eq "$(rec $KEY '.status')" pr
check "doublefork: the orphaned sleep is gone" wait_for gone "$ORPHAN_PID"
check "doublefork: the delayed subshell is gone" wait_for gone "$DELAYED_PID"
check "doublefork: the delayed marker was never written" test ! -e "$DFMARK"
reap "$ORPHAN_PID"
reap "$DELAYED_PID"
reset_engineer

echo "-- a check that double-forks and times out is cleaned up too"
fx_new_env
TIMEOUT_ORPHAN_PID="$T/timeout-orphan.pid"
team_json '{"checks":[{"name":"hang","timeout":1,"run":"(sleep 4245 >/dev/null 2>&1 </dev/null & echo $! >'"$TIMEOUT_ORPHAN_PID"'); sleep 30"}]}'
export FAKE_COMMIT_FILE="$OK_FILE"
sleep 4245 >/dev/null 2>&1 &
OTHER_RUN_SLEEP=$!
fx_run
check "doublefork timeout: the orphaned sleep is gone" wait_for gone "$TIMEOUT_ORPHAN_PID"
check "doublefork timeout: a sleep that another run started is left alone" alive_pid "$OTHER_RUN_SLEEP"
reap "$TIMEOUT_ORPHAN_PID"
kill "$OTHER_RUN_SLEEP" 2>/dev/null || true
wait "$OTHER_RUN_SLEEP" 2>/dev/null || true
reset_engineer

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

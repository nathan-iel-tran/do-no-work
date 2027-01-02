#!/bin/bash
# shellcheck disable=SC2016,SC2088 # bash -c scripts hold literal dollar signs; the settings hold literal ~/ paths
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
# shellcheck source=tests/team_checks_fixture.sh
. "$REPO/tests/team_checks_fixture.sh"
fx_init

KEY=o__app__1
sget() { jq -r "$1" "$TEAM_STATE_DIR/runs/o__app__1.settings"; }
sjson() { jq -c "$1" "$TEAM_STATE_DIR/runs/o__app__1.settings"; }
has_in() { jq -e --arg v "$2" "$1 | index(\$v) != null" "$TEAM_STATE_DIR/runs/o__app__1.settings" >/dev/null; }
no_in() { ! has_in "$@"; }
labels_of() { jq -r '[.labels[].name] | sort | join(",")' "$FAKE/gh/issues/$KEY.json"; }
cachedir() { printf '%s/cache/%s' "$TEAM_STATE_DIR" "$KEY"; }
strict_env() {
  fx_new_env
  fx_cfg 'del(.allow_unsandboxed_checks)'
}
HIDDEN_DIRS='.docker .kube .aws .ssh .gnupg .password-store .config .claude .local/share/keyrings'
HIDDEN_FILES='.netrc .git-credentials .npmrc .pypirc'

echo "-- Linux: the engineer runs under Claude Code's Bash sandbox"
strict_env
mkdir -p "$T/home/.config/gh" "$T/home/.config/git" "$T/home/.config/gcloud" "$T/home/.config/op" "$T/home/.claude/projects" "$T/home/.claude/hooks"
echo x >"$T/home/.config/gh/hosts.yml"
echo x >"$T/home/.config/starship.toml"
echo x >"$T/home/.claude/settings.json"
echo x >"$T/home/.claude/settings.local.json"
echo x >"$T/home/.claude/.credentials.json"
ln -s "$T/home/.config/gcloud" "$T/home/.config/gcloud-link"
: >"$TMPDIR/bwrap.on"
export GOMODCACHE="$T/owner-gomod"
fx_run
unset GOMODCACHE
check "the engineer started" eq "$(nclaude)" 1
check "sandbox on" eq "$(sget '.sandbox.enabled')" true
check "the run refuses to start without a working sandbox" eq "$(sget '.sandbox.failIfUnavailable')" true
check "no unsandboxed retry" eq "$(sget '.sandbox.allowUnsandboxedCommands')" false
check "regular permissions: the allowlist still decides" eq "$(sget '.sandbox.autoAllowBashIfSandboxed')" false
check "no excluded commands" eq "$(sget '.sandbox | has("excludedCommands")')" false
check "the filesystem layer is not disabled" eq "$(sget '.sandbox.filesystem | has("disabled")')" false
check "the credentials preset is not turned off" eq "$(sget '.sandbox | has("credentials")')" false
for d in $HIDDEN_DIRS $HIDDEN_FILES; do
  check "denyRead has ~/$d" has_in '.sandbox.filesystem.denyRead' "~/$d"
done
check "no /mnt outside WSL" no_in '.sandbox.filesystem.denyRead' /mnt
check "the owner's gh login is not reopened" no_in '.sandbox.filesystem.allowRead' '~/.config/gh'
check "nothing under the owner's gh login is reopened" eq "$(sget '[.sandbox.filesystem.allowRead[] | select(startswith("~/.config/gh"))] | length')" 0
check "git's own config stays readable" has_in '.sandbox.filesystem.allowRead' '~/.config/git'
check "the run's cache directory is writable" has_in '.sandbox.filesystem.allowWrite' "$(cachedir)"
common="$(git -C "$(wt1)" rev-parse --path-format=absolute --git-common-dir)"
check "the shared .git directory is writable for commits" has_in '.sandbox.filesystem.allowWrite' "$common"
check "the run directory is writable for the sandboxed shell" has_in '.sandbox.filesystem.allowWrite' "$TEAM_STATE_DIR/runs/o__app__1.io"
check "its config file is not writable" has_in '.sandbox.filesystem.denyWrite' "$common/config"
check "its hooks directory is not writable" has_in '.sandbox.filesystem.denyWrite' "$common/hooks"
check "the per-worktree config is not writable" has_in '.sandbox.filesystem.denyWrite' "$(git -C "$(wt1)" rev-parse --absolute-git-dir)/config.worktree"
for dom in github.com api.github.com registry.npmjs.org proxy.golang.org pypi.org; do
  check "the network allows $dom" has_in '.sandbox.network.allowedDomains' "$dom"
done
check "no wildcard host for everything" no_in '.sandbox.network.allowedDomains' '*'
check "the Read tool is denied the credential directories" has_in '.permissions.deny' 'Read(~/.ssh/**)'
check "the Read tool is denied the credential files" has_in '.permissions.deny' 'Read(~/.netrc)'
check "the Read tool is denied Claude's own login file" has_in '.permissions.deny' 'Read(~/.claude/.credentials.json)'
check "the Bash deny rules are kept" has_in '.permissions.deny' 'Bash(git push --force:*)'
check "the Read tool is denied gcloud's config" has_in '.permissions.deny' 'Read(~/.config/gcloud/**)'
check "the Read tool is denied the 1Password CLI config" has_in '.permissions.deny' 'Read(~/.config/op/**)'
check "the Read tool is denied a symlink into a hidden directory" has_in '.permissions.deny' 'Read(~/.config/gcloud-link/**)'
check "the Read tool is denied a loose file in ~/.config" has_in '.permissions.deny' 'Read(~/.config/starship.toml)'
check "the Read tool is denied Claude's settings" has_in '.permissions.deny' 'Read(~/.claude/settings.json)'
check "the Read tool is denied Claude's local settings" has_in '.permissions.deny' 'Read(~/.claude/settings.local.json)'
check "the Read tool is denied Claude's transcripts" has_in '.permissions.deny' 'Read(~/.claude/projects/**)'
check "the Read tool is denied Claude's hooks" has_in '.permissions.deny' 'Read(~/.claude/hooks/**)'
check "no blanket Read rule for ~/.config, it would beat the git exception" no_in '.permissions.deny' 'Read(~/.config/**)'
check "no blanket Read rule for ~/.claude" no_in '.permissions.deny' 'Read(~/.claude/**)'
check "the Read tool is denied the owner's gh login" has_in '.permissions.deny' 'Read(~/.config/gh/**)'
check "git's config is not denied to the Read tool" no_in '.permissions.deny' 'Read(~/.config/git/**)'
check "gh in the engineer starts from an empty per-run config directory" has "$(cat "$(claude_file fullenv)")" "GH_CONFIG_DIR=$(cachedir)/gh"
check "that directory exists and is empty" eq "$(find "$(cachedir)/gh" -mindepth 1 | wc -l | tr -d ' ')" 0
check "the context hook is kept" eq "$(sget '.hooks.PostToolUse | length')" 1
check "the record says the engineer is sandboxed" eq "$(rec $KEY '.sandbox.engineer')" claude
env_file="$(claude_file fullenv)"
check "caches are per run: Go modules" has "$(cat "$env_file")" "GOMODCACHE=$(cachedir)/gomod"
check "caches are per run: npm" has "$(cat "$env_file")" "npm_config_cache=$(cachedir)/npm"
check "the owner's Go cache is not passed" lacks "$(cat "$env_file")" "$T/owner-gomod"
check "the engineer keeps the real HOME" has "$(cat "$env_file")" "HOME=$T/home"
check "the cache directory exists" test -d "$(cachedir)"

echo "-- the owner extends the sandbox"
strict_env
mkdir -p "$T/home/.config/corp/open" "$T/home/.config/gcloud"
echo x >"$T/home/.config/corp/secret.json"
echo x >"$T/home/.config/corp/open/token"
fx_cfg 'del(.allow_unsandboxed_checks) | . + {eng_sandbox_domains: ["registry.example.com", "*.corp.example"], eng_sandbox_allow_read: ["~/.npmrc", "~/.config/corp/open"]}'
: >"$TMPDIR/bwrap.on"
fx_run
check "an owner domain is allowed" has_in '.sandbox.network.allowedDomains' registry.example.com
check "an owner wildcard domain is allowed" has_in '.sandbox.network.allowedDomains' '*.corp.example'
check "the built-in domains stay" has_in '.sandbox.network.allowedDomains' github.com
check "an owner read grant is added" has_in '.sandbox.filesystem.allowRead' '~/.npmrc'
check "an exact owner grant leaves the denyRead list" no_in '.sandbox.filesystem.denyRead' '~/.npmrc'
check "and the Read deny rule" no_in '.permissions.deny' 'Read(~/.npmrc)'
check "a sub-path grant is not denied to the Read tool" no_in '.permissions.deny' 'Read(~/.config/corp/**)'
check "a sub-path grant keeps its siblings denied for the Read tool" has_in '.permissions.deny' 'Read(~/.config/gcloud/**)'
check "a file under a granted sub-path parent stays denied" has_in '.permissions.deny' 'Read(~/.config/corp/secret.json)'
check "the granted directory is not denied" no_in '.permissions.deny' 'Read(~/.config/corp/open/**)'
check "the granted directory's file is not denied" no_in '.permissions.deny' 'Read(~/.config/corp/open/token)'
check "other credential files stay hidden" has_in '.sandbox.filesystem.denyRead' '~/.netrc'
check "a sub-path grant keeps its parent hidden" has_in '.sandbox.filesystem.denyRead' '~/.config'

echo "-- a resume takes the writable git paths from the clone, not from the worktree"
resume_env() {
  strict_env
  : >"$TMPDIR/bwrap.on"
  export FAKE_CLAUDE_MODE=handoff
  tick --once o/app#1
  wait_run o__app__1
  unset FAKE_CLAUDE_MODE
}
resume_env
clone_git="$TEAM_STATE_DIR/repos/o/app/.git"
tick
engineers_are() { [ "$(nclaude)" = "$1" ]; }
check "resume: the engineer started again" wait_for engineers_are 2
check "resume: the clone git directory is writable" has_in '.sandbox.filesystem.allowWrite' "$(cd "$clone_git" && pwd -P)"
check "resume: the worktree entry is not writable by config.worktree" has_in '.sandbox.filesystem.denyWrite' "$(cd "$clone_git/worktrees/o__app__1" && pwd -P)/config.worktree"

resume_env
other="$T/other-clone"
cp -R "$TEAM_STATE_DIR/repos/o/app" "$other"
rm -f "$(wt1)/.git" "$TEAM_STATE_DIR/runs/o__app__1.settings"
ln -s "$other/.git" "$(wt1)/.git"
tick
check "resume with a linked pointer: no second engineer" eq "$(nclaude)" 1
check "resume with a linked pointer: the run fails" eq "$(rec $KEY '.status')" failed
check "resume with a linked pointer: the reason names the pointer" has "$(rec $KEY '.reason')" 'pointer'
check "resume with a linked pointer: no settings hold the other clone" test ! -e "$TEAM_STATE_DIR/runs/o__app__1.settings" -o -z "$(grep -F -- "$other" "$TEAM_STATE_DIR/runs/o__app__1.settings" 2>/dev/null || true)"

echo "-- WSL: /mnt is hidden from the engineer too"
strict_env
: >"$TMPDIR/bwrap.on"
WSL_DISTRO_NAME=Ubuntu fx_run
check "wsl: /mnt is in denyRead" has_in '.sandbox.filesystem.denyRead' /mnt

echo "-- no sandbox: the engineer does not start"
strict_env
fx_run
check "closed: no engineer" eq "$(nclaude)" 0
check "closed: blocked" eq "$(rec $KEY '.status')" blocked
check "closed: the reason says no sandbox" has "$(rec $KEY '.reason')" 'no sandbox'
check "closed: the reason names the opt-in" has "$(rec $KEY '.reason')" 'allow_unsandboxed_checks'
check "closed: needs-human" has "$(labels_of)" needs-human
check "closed: claimed:eng is released" lacks "$(labels_of)" claimed:eng
check "closed: no worktree was created" test ! -e "$(wt1)"

echo "-- the owner opt-in runs the engineer unsandboxed"
fx_new_env
fx_run
check "opt-in: the engineer started" eq "$(nclaude)" 1
check "opt-in: the settings have no sandbox block" eq "$(sget 'has("sandbox")')" false
check "opt-in: the record says none" eq "$(rec $KEY '.sandbox.engineer')" none
check "opt-in: the owner's caches are left alone" lacks "$(cat "$(claude_file fullenv)")" "GOMODCACHE=$(cachedir)"
check "opt-in: the deny rules and the Read denies are still there" has_in '.permissions.deny' 'Read(~/.ssh/**)'
check "opt-in: the log says why" has "$(errall)" 'allow_unsandboxed_checks'

echo "-- macOS: sandbox-exec"
strict_env
: >"$TMPDIR/uname.darwin"
: >"$TMPDIR/sbx.on"
fx_run
check "macos: the engineer started" eq "$(nclaude)" 1
check "macos: sandbox on" eq "$(sget '.sandbox.enabled')" true
check "macos: no socat needed" eq "$(rec $KEY '.sandbox.engineer')" claude
strict_env
: >"$TMPDIR/uname.darwin"
fx_run
check "macos without a working sandbox-exec: closed" has "$(rec $KEY '.reason')" 'sandbox-exec'
check "macos without sandbox-exec: no engineer" eq "$(nclaude)" 0

echo "-- the probe"
# shellcheck source=bin/team-lib.sh
. "$REPO/bin/team-lib.sh"
bare="$TMP/bare"
mkdir -p "$bare"
for tool in tr cut true mktemp mkdir rm dirname cat; do ln -sf "$(type -P "$tool")" "$bare/$tool"; done
cp "$FAKEBIN/bwrap" "$FAKEBIN/uname" "$bare/"
printf "%s" "$TMP" >"$bare/bwrap.dir"
export TMPDIR="$TMP"
: >"$TMP/bwrap.on"
TEAM_SANDBOX_KIND=""
PATH="$bare" team_claude_sandbox_probe || true
check "bwrap without socat: not usable for the engineer" eq "$TEAM_SANDBOX_KIND" bwrap
check "bwrap without socat: the reason names socat" has "$TEAM_CLAUDE_SANDBOX_WHY" socat
cp "$FAKEBIN/socat" "$bare/socat"
TEAM_SANDBOX_KIND=""
PATH="$bare" team_claude_sandbox_probe
check "bwrap with socat: usable" eq "$TEAM_SANDBOX_KIND" bwrap

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

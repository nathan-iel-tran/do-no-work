#!/bin/bash
set -euo pipefail

REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
# shellcheck source=scripts/overlay-lib.sh
. "$REPO/scripts/overlay-lib.sh"
MODE="link"
DEPS=1
SEED=""
RECORD=0
SEEDED_LIST=()
GUARD=""
GUARD_DIR=""
GUARD_HOME="$HOME/.local/share/do-no-work/guard"
GUARD_OPT_OUT="$HOME/.config/do-no-work/no-action-guard"
GUARD_RC_LINE='export PATH="$HOME/.local/share/do-no-work/guard/bin:$PATH"'

usage() {
  cat <<'USAGE'
Install dotfiles + Claude Code setup on macOS, Linux or WSL.
Usage: ./install.sh [--copy] [--no-deps] [--seed-overlay | --seed-overlay-from DIR]
  --copy                     copy files instead of symlinking (default: symlink)
  --no-deps                  skip package installs and dnw-drive setup
  --seed-overlay             copy installed files that differ from the repo into the overlay, then exit
  --seed-overlay-from DIR    same, reading from a backup dir such as ~/.dotfiles-backup/<timestamp>
  --record-overlay           write .provenance rows for existing overlay files against the repo HEAD, copy nothing, then exit
  --guard-repos DIR          put the pre-push guard shim in DIR's git hooks, or in each repo directly under DIR, then exit
  --unguard-repos DIR        remove that shim and restore the hook it chained, then exit
  --remove-action-guard      remove the gh wrapper, the pre-push guard and their PATH line, and skip them on later installs, then exit
Seeding never copies hooks, tests, settings/CLAUDE.md templates, install.sh, scripts/ or .github/.
Overlay root: $DOTFILES_OVERLAY, default ~/.config/do-no-work/overlay (mirrors repo paths; wins over the repo).
USAGE
}

while [ $# -gt 0 ]; do
  case "$1" in
    -h|--help) usage; exit 0 ;;
    --copy) MODE=copy ;;
    --no-deps) DEPS=0 ;;
    --seed-overlay) SEED="$HOME" ;;
    --record-overlay) RECORD=1 ;;
    --seed-overlay-from)
      [ $# -ge 2 ] || { echo "--seed-overlay-from needs a directory" >&2; exit 2; }
      [ -d "$2" ] || { echo "not a directory: $2" >&2; exit 2; }
      SEED="$(cd "$2" && pwd)"; shift ;;
    --guard-repos | --unguard-repos)
      [ $# -ge 2 ] || { echo "$1 needs a directory" >&2; exit 2; }
      [ -d "$2" ] || { echo "not a directory: $2" >&2; exit 2; }
      GUARD="${1#--}"; GUARD_DIR="$(cd "$2" && pwd)"; shift ;;
    --remove-action-guard) GUARD=remove ;;
    *) echo "unknown flag: $1" >&2; exit 2 ;;
  esac
  shift
done
OVERLAY="${DOTFILES_OVERLAY:-$HOME/.config/do-no-work/overlay}"
export DOTFILES_OVERLAY="$OVERLAY"

log() { printf '==> %s\n' "$*"; }

BACKUP="$HOME/.dotfiles-backup/$(date +%Y%m%d%H%M%S)"

place() {
  local src="$1" dst="$2" dir
  case $dst in */*) dir=${dst%/*}; dir=${dir:-/} ;; *) dir=. ;; esac
  [ -d "$dir" ] || mkdir -p "$dir"
  if [ -L "$dst" ] && [ "$(readlink "$dst")" = "$src" ] && [ "$MODE" = link ]; then return; fi
  if [ ! -L "$dst" ] && [ -e "$dst" ] && diff -rq -x node_modules -x __pycache__ "$src" "$dst" >/dev/null 2>&1 && [ "$MODE" = copy ]; then return; fi
  if [ -e "$dst" ] || [ -L "$dst" ]; then
    mkdir -p "$BACKUP$(dirname "${dst#"$HOME"}")"
    mv "$dst" "$BACKUP${dst#"$HOME"}"
    log "backed up $dst -> $BACKUP"
  fi
  if [ "$MODE" = link ]; then
    ln -sfn "$src" "$dst"
  elif [ -d "$src" ]; then
    copy_tree "$src" "$dst"
  else
    cp "$src" "$dst"
  fi
}

copy_tree() {
  local ar
  mkdir -p "$2"
  ar="$(mktemp "${TMPDIR:-/tmp}/dnw-copy.XXXXXX")" || return 1
  local rc=0
  (cd "$1" && tar -cf "$ar" --exclude node_modules --exclude __pycache__ .) \
    && (cd "$2" && tar -xf "$ar") || rc=$?
  rm -f "$ar"
  return $rc
}

install_deps() {
  local pkgs=(git gh jq node uv gitleaks pre-commit oh-my-posh)
  if [ "$(uname)" = Darwin ]; then
    command -v brew >/dev/null || /bin/bash -c "$(curl -fsSL https://raw.githubusercontent.com/Homebrew/install/HEAD/install.sh)"
    eval "$(/opt/homebrew/bin/brew shellenv 2>/dev/null || /usr/local/bin/brew shellenv)"
    brew install "${pkgs[@]}" pass ffmpeg
    return
  fi
  if command -v brew >/dev/null; then
    brew install "${pkgs[@]}" pass ffmpeg
    return
  fi
  log "no Homebrew found; install these with your package manager: ${pkgs[*]} pass ffmpeg"
}

install_cli_tools() {
  if command -v npm >/dev/null; then
    npm install -g chrome-devtools-mcp @fission-ai/openspec@1.7.0 @charmland/crush || log "npm globals failed (continuing)"
  fi
  if command -v uv >/dev/null; then
    for t in mcp-proxy aider-chat; do uv tool install "$t" || log "uv tool $t failed (continuing)"; done
  fi
}

detach_linked_parent() {
  local skills="$HOME/.claude/skills" rest name d
  case "$1" in "$skills"/*/*) ;; *) return 0 ;; esac
  rest="${1#"$skills"/}"
  name="${rest%%/*}"
  d="$skills/$name"
  [ -L "$d" ] || return 0
  mkdir -p "$BACKUP/.claude/skills"
  mv "$d" "$BACKUP/.claude/skills/$name"
  log "backed up $d -> $BACKUP"
}

place_manifest() {
  local src dst origin n=0
  while IFS=$'\t' read -r src dst origin; do
    detach_linked_parent "$dst"
    place "$src" "$dst"
    [ "$origin" = overlay ] && n=$((n + 1))
  done < <(bash "$REPO/scripts/install-manifest.sh" "$REPO")
  [ "$n" -eq 0 ] || log "$n files from overlay $OVERLAY"
  return 0
}

seed_one() {
  local src="$1" inst="$2" rel="${1#"$REPO"/}"
  [ -f "$inst" ] || return 0
  cmp -s "$src" "$inst" && return 0
  if ! overlayable "$rel"; then echo "skip (not overlayable): $rel"; return 0; fi
  if [ -e "$OVERLAY/$rel" ]; then log "kept existing overlay/$rel"; return 0; fi
  mkdir -p "$(dirname "$OVERLAY/$rel")"
  cp "$inst" "$OVERLAY/$rel"
  prov_record "$OVERLAY" "$REPO" "$rel"
  SEEDED_LIST+=("$rel")
}

seed_overlay() {
  local root="$1" src dst origin f
  while IFS=$'\t' read -r src dst origin; do
    if [ -d "$src" ]; then
      while IFS= read -r f; do seed_one "$src/$f" "$root${dst#"$HOME"}/$f"; done \
        < <(cd "$src" && find . -type f -not -path '*/__pycache__/*' | sed 's|^\./||')
    else
      seed_one "$src" "$root${dst#"$HOME"}"
    fi
  done < <(DOTFILES_OVERLAY=/nonexistent/dnw-no-overlay bash "$REPO/scripts/install-manifest.sh" "$REPO")
}

seed_report() {
  local rel
  [ "${#SEEDED_LIST[@]}" -gt 0 ] || return 0
  for rel in "${SEEDED_LIST[@]}"; do printf 'seeded: %s\n' "$rel"; done
  echo "Review: these now override the repo; delete any that aren't personal from $OVERLAY"
}

record_overlay() {
  local rel
  [ -d "$OVERLAY" ] || { log "no overlay at $OVERLAY"; return 0; }
  while IFS= read -r rel; do
    [ "$rel" = .provenance ] && continue
    overlayable "$rel" || continue
    [ -n "$(prov_lookup "$OVERLAY" "$rel")" ] && continue
    prov_record "$OVERLAY" "$REPO" "$rel"
    [ -n "$(prov_lookup "$OVERLAY" "$rel")" ] && echo "recorded: $rel"
  done < <(cd "$OVERLAY" && find . -type f | sed 's|^\./||' | LC_ALL=C sort)
  return 0
}

install_claude() {
  local c="$HOME/.claude"
  [ -f "$c/autonomy-level" ] || echo full > "$c/autonomy-level"
  if [ ! -f "$HOME/CLAUDE.md" ]; then
    cp "$REPO/claude/CLAUDE.md.example" "$HOME/CLAUDE.md"
    log "wrote ~/CLAUDE.md from template; fill in <NAME>/<ROLE>"
  fi
  log "hooks need wiring: merge claude/settings.example.json into ~/.claude/settings.json (not done automatically); run bin/dnw-doctor to check"
}

install_identity() {
  [ -f "$HOME/.gitconfig.local" ] && return 0
  local n="${GIT_NAME:-}" e="${GIT_EMAIL:-}"
  if [ -z "$n" ] && [ -t 0 ]; then read -rp "git user.name: " n; read -rp "git user.email: " e; fi
  if [ -z "$n" ]; then read -r n || true; read -r e || true; fi
  if [ -z "$n" ]; then
    log "no git identity: set GIT_NAME/GIT_EMAIL or create ~/.gitconfig.local yourself"
    return 0
  fi
  printf '[user]\n\tname = %s\n\temail = %s\n' "$n" "$e" > "$HOME/.gitconfig.local"
}

rc_files() {
  if [ "$(uname)" = Darwin ]; then printf '%s\n' "$HOME/.bash_profile" "$HOME/.zshrc"; else printf '%s\n' "$HOME/.bashrc"; fi
}

install_rc() {
  local line='[ -f "$HOME/.config/dotfiles/dotfiles.sh" ] && . "$HOME/.config/dotfiles/dotfiles.sh"'
  local rc
  while IFS= read -r rc; do
    grep -qF "$line" "$rc" 2>/dev/null || printf '\n%s\n' "$line" >> "$rc"
  done < <(rc_files)
}

install_action_guard() {
  local rc
  [ ! -e "$GUARD_OPT_OUT" ] || { log "action guard: skipped ($GUARD_OPT_OUT exists; delete it to install)"; return 0; }
  place "$REPO/guard/gh" "$GUARD_HOME/bin/gh"
  place "$REPO/guard/pre-push" "$GUARD_HOME/pre-push"
  while IFS= read -r rc; do
    if grep -qxF "$GUARD_RC_LINE" "$rc" 2>/dev/null; then continue; fi
    if [ -n "$(tail -c 1 "$rc" 2>/dev/null)" ]; then printf '\n' >> "$rc"; fi
    printf '%s\n' "$GUARD_RC_LINE" >> "$rc"
  done < <(rc_files)
  log "action guard: gh wrapper and pre-push guard placed; enrol repos with ./install.sh --guard-repos DIR"
}

remove_rc_line() {
  local rc="$1" bak new
  [ -w "$rc" ] || { echo "action guard: cannot write $rc, so it still has the PATH line" >&2; return 1; }
  bak="$(mktemp "${TMPDIR:-/tmp}/dnw-rc.XXXXXX")" || { echo "action guard: cannot make a temporary file, so $rc still has the PATH line" >&2; return 1; }
  new="$bak.new"
  if (umask 077 && : > "$new") && cat "$rc" > "$bak" && { grep -vxF "$GUARD_RC_LINE" "$bak" > "$new" || [ $? -eq 1 ]; }; then
    if cat "$new" > "$rc"; then rm -f "$bak" "$new"; return 0; fi
    if ! cat "$bak" > "$rc"; then
      rm -f "$new"
      echo "action guard: cannot rewrite $rc and cannot put it back; its complete earlier content is in $bak" >&2
      return 1
    fi
  fi
  rm -f "$bak" "$new"
  echo "action guard: cannot rewrite $rc, so it still has the PATH line" >&2
  return 1
}

remove_action_guard() {
  local rc
  rm -f "$GUARD_HOME/bin/gh" "$GUARD_HOME/pre-push"
  while IFS= read -r rc; do
    grep -qxF "$GUARD_RC_LINE" "$rc" 2>/dev/null || continue
    remove_rc_line "$rc" || return 1
  done < <(rc_files)
  mkdir -p "$(dirname "$GUARD_OPT_OUT")"
  : > "$GUARD_OPT_OUT"
  log "action guard removed; repo shims now run only their chained hook (delete $GUARD_OPT_OUT to install it again)"
}

guard_is_top() {
  local up
  up="$(git -C "$1" rev-parse --show-cdup 2>/dev/null)" && [ -z "$up" ]
}

guard_repo_list() {
  local d
  if guard_is_top "$1"; then printf '%s\n' "$1"; return 0; fi
  for d in "$1"/*/; do
    guard_is_top "$d" && printf '%s\n' "${d%/}"
  done
  return 0
}

guard_hooks_dir() {
  local repo="$1" hooks common
  hooks="$(git -C "$repo" rev-parse --path-format=absolute --git-path hooks)" || return 1
  common="$(git -C "$repo" rev-parse --path-format=absolute --git-common-dir)" || return 1
  case "$hooks/" in
    "$common"/*) printf '%s\n' "$hooks" ;;
    *)
      echo "action guard: skipped $repo: its hooks path $hooks is outside its git directory (core.hooksPath), so the hooks there are not this repo's to change" >&2
      return 1 ;;
  esac
}

guard_is_shim() { grep -qx 'DNW_SHIM=dnw-action-guard-shim' "$1" 2>/dev/null; }

guard_write_shim() {
  printf '%s\n' '#!/bin/bash' 'DNW_SHIM=dnw-action-guard-shim' \
    'guard="$HOME/.local/share/do-no-work/guard/pre-push"' \
    'chained="${BASH_SOURCE[0]%/*}/pre-push.dnw-chained"' \
    '[ ! -x "$guard" ] || exec "$guard" --chained "$chained" "$@"' \
    '[ ! -x "$chained" ] || exec "$chained" "$@"' > "$1" || return 1
  chmod +x "$1"
}

guard_repo() {
  local repo="$1" hooks shim f
  hooks="$(guard_hooks_dir "$repo")" || return 1
  shim="$hooks/pre-push"
  mkdir -p "$hooks" || return 1
  for f in "$shim" "$shim.legacy"; do
    guard_is_shim "$f" || continue
    guard_write_shim "$f" || return 1
    log "action guard: $repo was already enrolled"
    return 0
  done
  if grep -q 'generated by pre-commit' "$shim" 2>/dev/null; then shim="$shim.legacy"; fi
  if [ -e "$shim" ] || [ -L "$shim" ]; then
    if [ -e "$hooks/pre-push.dnw-chained" ] || [ -L "$hooks/pre-push.dnw-chained" ]; then
      echo "action guard: skipped $repo: $hooks/pre-push.dnw-chained already exists" >&2
      return 1
    fi
    mv "$shim" "$hooks/pre-push.dnw-chained" || return 1
  fi
  guard_write_shim "$shim" || return 1
  log "action guard: enrolled $repo"
}

unguard_repo() {
  local repo="$1" hooks f
  hooks="$(guard_hooks_dir "$repo")" || return 1
  for f in "$hooks/pre-push" "$hooks/pre-push.legacy"; do
    guard_is_shim "$f" || continue
    rm -f "$f" || return 1
    if [ -e "$hooks/pre-push.dnw-chained" ] || [ -L "$hooks/pre-push.dnw-chained" ]; then mv "$hooks/pre-push.dnw-chained" "$f" || return 1; fi
    log "action guard: removed from $repo"
  done
  return 0
}

guard_each_repo() {
  local fn="$1" repo n=0 rc=0
  while IFS= read -r repo; do
    n=$((n + 1))
    "$fn" "$repo" || rc=1
  done < <(guard_repo_list "$GUARD_DIR")
  [ "$n" -gt 0 ] || { echo "no git repository at or directly under $GUARD_DIR" >&2; exit 2; }
  return "$rc"
}

install_drive() {
  local rc=0
  if [ "$DEPS" = 0 ]; then
    log "drive: run dnw-drive setup to drive a browser"
    return 0
  fi
  bash "$HOME/.local/bin/dnw-drive" setup </dev/null || rc=$?
  case "$rc" in
    0) ;;
    2) log "drive: setup skipped (dnw-drive exited 2, an environment problem; see its message above)" ;;
    *) log "dnw-drive setup failed (continuing)" ;;
  esac
}

install_upstream_skills() {
  [ "${DOTFILES_SKIP_UPSTREAM:-0}" = 1 ] && { log "skipping upstream skills"; return; }
  command -v npx >/dev/null || { log "npx missing; skipping upstream skills"; return; }
  grep -vE '^\s*(#|$)' "$REPO/skills-upstream.txt" | while read -r repo; do
    log "skill: $repo"
    npx -y skills@1.9.0 add "$repo" -g -a claude-code -y </dev/null || log "failed: $repo (continuing)"
  done
}

if [ "$RECORD" = 1 ]; then record_overlay; exit 0; fi
if [ -n "$SEED" ]; then seed_overlay "$SEED"; seed_report; exit 0; fi
case "$GUARD" in
  guard-repos) guard_each_repo guard_repo; exit 0 ;;
  unguard-repos) guard_each_repo unguard_repo; exit 0 ;;
  remove) remove_action_guard; exit 0 ;;
esac
if [ "$DEPS" = 1 ]; then install_deps; install_cli_tools; fi
make_executable() {
  local f
  for f in "$REPO"/bin/* "$REPO"/claude/hooks/*.sh "$REPO"/claude/hooks/*.py; do
    case "$f" in "$REPO"/bin/*.sh) continue ;; esac
    chmod +x "$f"
  done
}

make_executable
place_manifest
install_identity
install_rc
install_action_guard
install_claude
install_drive
install_upstream_skills
log "done. Open a new shell."

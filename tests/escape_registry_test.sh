#!/bin/bash
set -euo pipefail
REPO="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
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

has() { case "$1" in *"$2"*) return 0 ;; esac; return 1; }
lacks() { ! has "$1" "$2"; }

TMP="$(mktemp -d)"
trap 'rm -rf "$TMP"' EXIT

EXEMPT_ENGINEER_UNTIL_5D='team-dispatch|"$ROLE_AGENT"'
EXEMPT_MECHANIC_UNTIL_7='team-mechanic|mechanic'
EXEMPT_LIBRARIAN_UNTIL_6='team-librarian|librarian'
CONFINED_FILES="team-security"
FORBIDDEN_FLAGS="--allowedTools --allowed-tools --add-dir --mcp-config --tools= --add-dir= --allowedTools="

cat >"$TMP/sites.awk" <<'EOF'
function open_heredoc(s,   t, d) {
  t = s
  gsub(/<<</, "", t)
  if (!match(t, /<<-?[ \t]*["']?[A-Za-z_][A-Za-z_0-9]*/)) return ""
  d = substr(t, RSTART, RLENGTH)
  sub(/^<<-?[ \t]*["']?/, "", d)
  return d
}
{
  if (delim != "") {
    u = $0
    sub(/^[ \t]+/, "", u)
    if (u == delim) delim = ""
    next
  }
  if (buf == "") {
    start = NR
    if ($0 ~ /^[ \t]*#/) next
  }
  line = $0
  cont = (line ~ /\\$/)
  if (cont) sub(/\\$/, "", line)
  buf = buf " " line
  if (cont) next
  copy = buf
  n = gsub(/(^|[ \t;&|(`"])claude[ \t]+-/, "&", copy)
  if (n > 0 && buf !~ /claude[ \t]+(-v|-h|--version|--help)([ \t]|$)/) print FILENAME "\t" start "\t" n "\t" buf
  delim = open_heredoc(buf)
  buf = ""
}
END { if (delim != "") print FILENAME "\t" NR "\t0\tOPEN-HEREDOC" }
EOF

site_list() {
  local f
  for f in "$1"/*; do
    [ -f "$f" ] || continue
    awk -f "$TMP/sites.awk" "$f"
  done
}

flag_in() { case " $1 " in *" $2 "*) return 0 ;; esac; return 1; }

forbidden_in() {
  local opts="$1" f
  for f in $FORBIDDEN_FLAGS; do
    case "$f" in
      *=) has "$opts" "$f" && { echo "$f"; return 0; } ;;
      *) flag_in "$opts" "$f" && { echo "$f"; return 0; } ;;
    esac
  done
  return 1
}

second_tools() {
  local rest="${1/ --tools \"\" / }"
  has "$rest" " --tools"
}

settings_writer_ok() {
  local file="$1" arg="$2"
  grep -F -- ">$arg" "$file" | grep -F blockReadsOutsideWorkingDirectories | grep -F disableAllHooks | grep -qF 'Read(~/**)'
}

verdict() {
  local file="$1" opts="$2" bad
  case "$opts" in *team_run_isolated*) return 0 ;; esac
  if bad="$(forbidden_in "$opts")"; then
    echo "$bad is not allowed"
    return 1
  fi
  has "$opts" ' --setting-sources "" ' || { echo 'no --setting-sources ""'; return 1; }
  flag_in "$opts" --strict-mcp-config || { echo "no --strict-mcp-config"; return 1; }
  flag_in "$opts" --settings || { echo "no --settings"; return 1; }
  flag_in "$opts" --agents || { echo "no --agents"; return 1; }
  if has "$opts" ' --tools "" '; then
    ! second_tools "$opts" || { echo "a second --tools"; return 1; }
    return 0
  fi
  case " $CONFINED_FILES " in *" ${file##*/} "*) ;; *) echo 'no --tools ""'; return 1 ;; esac
  has "$opts" ' --tools "Read,Grep,Glob" ' || { echo "a confined pass must pass --tools \"Read,Grep,Glob\""; return 1; }
  local arg="${opts#* --settings }"
  arg="${arg%% *}"
  settings_writer_ok "$file" "$arg" || { echo "settings $arg lack the feat-51 confinement set"; return 1; }
}

exempt_match() {
  local e="$1" file="$2" opts="$3" agent
  agent="${opts#* --agent }"
  agent="${agent%% *}"
  [ "${e%%|*}" = "${file##*/}" ] && [ "${e#*|}" = "$agent" ]
}

registry_check() {
  local dir="$1" status=0 file line count cmd opts why e matched
  shift
  local exempt=("$@") hits=() i=0
  for e in ${exempt[@]+"${exempt[@]}"}; do hits+=(0); done
  while IFS="$(printf '\t')" read -r file line count cmd; do
    [ -n "$file" ] || continue
    if [ "$cmd" = OPEN-HEREDOC ]; then
      echo "FAIL $file: a heredoc is still open at the end of the file"
      status=1
      continue
    fi
    opts="${cmd%% -- *} "
    if [ "$count" -gt 1 ]; then
      echo "FAIL $file:$line: two claude call sites on one command"
      status=1
      continue
    fi
    why=""
    why="$(verdict "$file" "$opts")" || true
    matched=""
    i=0
    for e in ${exempt[@]+"${exempt[@]}"}; do
      if exempt_match "$e" "$file" "$opts"; then
        hits[$i]=$((hits[i] + 1))
        matched="$e"
      fi
      i=$((i + 1))
    done
    if [ -n "$matched" ]; then
      [ -n "$why" ] || { echo "FAIL $file:$line: exemption $matched is stale, the site passes without it"; status=1; }
      continue
    fi
    [ -z "$why" ] || { echo "FAIL $file:$line: $why"; status=1; }
  done < <(site_list "$dir")
  i=0
  for e in ${exempt[@]+"${exempt[@]}"}; do
    [ "${hits[$i]}" -eq 1 ] || { echo "FAIL exemption $e matches ${hits[$i]} sites, expected 1"; status=1; }
    i=$((i + 1))
  done
  return "$status"
}

passes() { registry_check "$@" >"$TMP/out" 2>&1 || { cat "$TMP/out" >&2; return 1; }; }
fails() { ! registry_check "$@" >"$TMP/out" 2>&1; }
names() { has "$(cat "$TMP/out")" "$1"; }

GOOD='  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --setting-sources "" --settings "$s" --agents "$a" -- "$prompt"'
fixture() {
  local d="$TMP/$1"
  shift
  rm -rf "$d"
  mkdir -p "$d"
  printf '%s\n' "$@" >"$d/x"
  printf '%s' "$d"
}

echo "-- fixture call sites"
d="$(fixture good "$GOOD")"
check "a no-tool pass with the setting flags passes" passes "$d"
d="$(fixture rgg 'echo start' '  claude -p --agent reviewer --permission-mode dontAsk --allowedTools "Read Grep Glob" --add-dir "$io" -- "$p"')"
check "Read Grep Glob with no confinement fails" fails "$d"
check "the failure names the file and line" names "$d/x:2"
d="$(fixture notools '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --setting-sources "" --settings "$s" --agents "$a" -- "$p"')"
check "a site with no --tools \"\" fails" fails "$d"
d="$(fixture nosrc '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --settings "$s" --agents "$a" -- "$p"')"
check "a no-tool site without --setting-sources \"\" fails" fails "$d"
d="$(fixture nomcp '  claude -p --agent a --permission-mode dontAsk --tools "" --setting-sources "" --settings "$s" --agents "$a" -- "$p"')"
check "a no-tool site without --strict-mcp-config fails" fails "$d"
d="$(fixture allowed '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --allowedTools "Read" --setting-sources "" --settings "$s" --agents "$a" -- "$p"')"
check "--tools \"\" next to --allowedTools fails" fails "$d"
d="$(fixture adddir '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --add-dir "$io" --setting-sources "" --settings "$s" --agents "$a" -- "$p"')"
check "--tools \"\" next to --add-dir fails" fails "$d"
d="$(fixture twotools '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --tools "" --tools "Read" --setting-sources "" --settings "$s" --agents "$a" -- "$p"')"
check "a second --tools fails" fails "$d"
d="$(fixture inprompt '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config --settings "$s" --agents "$a" -- "use --tools \"\" --setting-sources \"\""')"
check "flags inside the prompt string do not count" fails "$d"
d="$(fixture two "  $GOOD ; claude -p --agent b --allowedTools Read -- x")"
check "two call sites on one command fail" fails "$d"
d="$(fixture here 'cat <<<"x"' '  claude -p --agent a --allowedTools Read -- "$p"')"
check "a here-string does not hide the next site" fails "$d"
d="$(fixture heredoc 'usage() {' '  cat <<'"'"'EOF'"'"'' 'Runs `claude -p --agent x --allowedTools Read` once.' 'EOF' "$GOOD" '}')"
check "prose inside a heredoc is not a call site" passes "$d"
d="$(fixture open 'cat <<EOF' "$GOOD")"
check "a heredoc open at the end of the file fails" fails "$d"
d="$(fixture multi '  claude -p --agent a --permission-mode dontAsk --strict-mcp-config \' '    --tools "" --setting-sources "" \' '    --settings "$s" --agents "$a" -- "$p"')"
check "a call split over continuation lines is read as one" passes "$d"
d="$(fixture runner '  team_run_isolated claude -p --agent a -- "$p"')"
check "a call through team_run_isolated passes" passes "$d"

echo "-- confined passes"
CONF='  claude -p --agent security --permission-mode dontAsk --strict-mcp-config --setting-sources "" --settings "$S/s.json" --agents "$S/a.json" --tools "Read,Grep,Glob" -- "$p"'
SET="  jq -n '{disableAllHooks: true, permissions: {blockReadsOutsideWorkingDirectories: true, deny: [\"Read(~/**)\"]}}' >\"\$S/s.json\""
d="$TMP/conf"
rm -rf "$d"
mkdir -p "$d"
printf '%s\n' "$SET" "$CONF" >"$d/team-security"
check "a team-security Read pass with the feat-51 set passes" passes "$d"
printf '%s\n' "$CONF" >"$d/team-security"
check "a Read pass whose settings lack the confinement set fails" fails "$d"
printf '%s\n' "$SET" "$CONF" >"$d/team-other"
rm -f "$d/team-security"
check "a Read pass outside the registered confined files fails" fails "$d"

echo "-- exemptions"
d="$(fixture legacy '  claude -p --agent "$ROLE_AGENT" --allowedTools "$tools" -- "$p"')"
mv "$d/x" "$d/team-dispatch"
check "an unconfined site with its exemption passes" passes "$d" "$EXEMPT_ENGINEER_UNTIL_5D"
check "the same site without the exemption fails" fails "$d"
d="$(fixture stale "$GOOD")"
mv "$d/x" "$d/team-librarian"
check "an exemption whose site passes without it is stale" fails "$d" 'team-librarian|a'
check "an exemption with no matching site fails" fails "$d" "$EXEMPT_MECHANIC_UNTIL_7"

echo "-- the real bin/"
check "every claude call site in bin/ is confined, no-tool or exempt" passes "$REPO/bin" "$EXEMPT_ENGINEER_UNTIL_5D" "$EXEMPT_MECHANIC_UNTIL_7" "$EXEMPT_LIBRARIAN_UNTIL_6"
n="$(registry_check "$REPO/bin" 2>&1 | grep -c '^FAIL' || true)"
check "without the exemptions exactly the engineer, mechanic and librarian sites fail" test "$n" -eq 3

echo
echo "$pass passed, $fail failed"
[ "$fail" -eq 0 ]

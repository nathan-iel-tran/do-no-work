#!/bin/bash
# Fail if a PR body is missing a required template section or leaves it empty.
# Usage: check-pr-body.sh <body-file>   (or body on stdin)
# HTML comments (the template's hints) and the template's empty skeleton lines
# (<details>/<summary> tags, bare code fences, bare **Label:**) don't count as content.
set -euo pipefail

REQUIRED=("What" "Why" "Proof" "Risk + rollback")

body=$(cat "${1:-/dev/stdin}")

# Strip HTML comments, including multi-line ones.
stripped=$(printf '%s\n' "$body" | awk '
  {
    line = $0
    out = ""
    while (length(line) > 0) {
      if (in_comment) {
        end = index(line, "-->")
        if (end == 0) { line = ""; break }
        line = substr(line, end + 3)
        in_comment = 0
      } else {
        start = index(line, "<!--")
        if (start == 0) { out = out line; line = ""; break }
        out = out substr(line, 1, start - 1)
        line = substr(line, start + 4)
        in_comment = 1
      }
    }
    print out
  }')

# Print the non-blank content under "## <heading>" up to the next "## ".
section_content() {
  printf '%s\n' "$stripped" | awk -v want="$1" '
    /^##[[:space:]]/ {
      h = $0
      sub(/^##[[:space:]]+/, "", h)
      sub(/[[:space:]]+$/, "", h)
      in_sec = (tolower(h) == tolower(want))
      found = found || in_sec
      next
    }
    in_sec {
      t = $0
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
      if (t == "") next
      if (t ~ /^<details[^>]*>$/ || t == "</details>") next
      if (tolower(t) == "<summary>full output</summary>") next
      if (t ~ /^(```|~~~)[A-Za-z0-9_+-]*$/) next
      if (t ~ /^\*\*[^*]+:\*\*$/) next
      print
    }
    END { if (!found) exit 2 }'
}

errors=0

fail() {
  echo "::error::$1"
  errors=$((errors + 1))
}

TITLE_RE='^\[([A-Za-z][A-Za-z0-9]*-[0-9]+|NO-TICKET)\] [a-z]+(\([^)]+\))?!?: .+'
check_title() {
  if [ "$(has_emoji "$PR_TITLE")" -gt 0 ]; then
    fail "PR title contains emoji; it becomes the squash commit subject"
  fi
  [[ "$PR_TITLE" =~ $TITLE_RE ]] && return 0
  fail "PR title '${PR_TITLE}' must look like '[TICKET-123] type: description' (or '[NO-TICKET] type: description'); it becomes the squash commit subject"
}

EMOJI_RE=$(printf '\360\237[\200-\253][\200-\277]|\342[\230-\233][\200-\277]|\342\234[\202\205\210-\215\217\222\250\263\264]|\342\235[\204\207\214\216\223-\225\227\243\244]|\342\236[\225-\227\241\260\277]')
NOT_EMOJI_RE=$(printf '\342\230[\220-\222]')

strip_fenced_code() {
  awk '
    function fence_of(l,   m) {
      if (match(l, /^[[:space:]]*(```+|~~~+)/)) {
        m = substr(l, RSTART, RLENGTH)
        gsub(/[[:space:]]/, "", m)
        return m
      }
      return ""
    }
    {
      if (!fenced) {
        f = fence_of($0)
        if (f == "") { print; next }
        fenced = 1; ch = substr(f, 1, 1); len = length(f); nbuf = 0
        next
      }
      f = fence_of($0)
      t = $0
      gsub(/[[:space:]]/, "", t)
      if (f != "" && t == f && substr(f, 1, 1) == ch && length(f) >= len) { fenced = 0; next }
      buf[++nbuf] = $0
    }
    END { if (fenced) for (i = 1; i <= nbuf; i++) print buf[i] }'
}

has_emoji() {
  printf '%s\n' "$1" | LC_ALL=C sed -E "s/${NOT_EMOJI_RE}//g" | LC_ALL=C grep -Ec "$EMOJI_RE" || true
}

check_attribution() {
  local prose bad
  prose=$(printf '%s\n' "$stripped" | tr -d '\r' | strip_fenced_code)
  if printf '%s\n' "$prose" | grep -Eiq '^[[:space:]>]*[^[:alnum:]]*Generated with .*Claude Code'; then
    fail "PR body has a 'Generated with ... Claude Code' footer; remove it"
  fi
  if printf '%s\n' "$prose" | grep -Eiq '^[[:space:]>]*Co-Authored-By:.*Claude'; then
    fail "PR body has a Claude 'Co-Authored-By' line; remove it"
  fi
  bad=$(has_emoji "$prose")
  if [ "$bad" -gt 0 ]; then
    fail "PR body contains emoji on ${bad} line(s); remove them"
  fi
}

WHY_ID_RE='^[-+*>[:space:]]*[[`*(\[]*([A-Za-z][A-Za-z0-9]*-[0-9]+|NO-TICKET|[a-z][a-z0-9]*(-[a-z0-9]+)+)($|[^A-Za-z0-9_-])'
check_why_id() {
  local first
  first=$(printf '%s\n' "$1" | head -n 1)
  [[ "$first" =~ $WHY_ID_RE ]] && return 0
  fail "'## Why' must start with an ID: a ticket (ABC-123), NO-TICKET or a kebab-case OpenSpec change id"
}

CLAIM_RE='^[[:punct:][:space:]]*(tested|verified|checked|works|worked)([[:space:]]+(it|this|them))?[[:space:]]+(locally|manually|on[[:space:]]+my[[:space:]]+(machine|laptop))[[:punct:][:space:]]*$'
check_proof_claim() {
  local line
  while IFS= read -r line; do
    line=$(printf '%s' "$line" | tr '[:upper:]' '[:lower:]')
    [[ "$line" =~ $CLAIM_RE ]] || return 0
  done <<< "$1"
  fail "'## Proof' only claims the work was tested; paste what ran and the result"
}

proof_count_gaps() {
  printf '%s\n' "$stripped" | tr -d '\r' | awk '
    function has_num(text, n,    off, rest, i, b, a) {
      off = 0
      rest = text
      while ((i = index(rest, n)) > 0) {
        b = (off + i > 1) ? substr(text, off + i - 1, 1) : ""
        a = substr(text, off + i + length(n), 1)
        if (b !~ /[0-9.]/ && a !~ /[0-9]/) return 1
        off += i
        rest = substr(text, off + 1)
      }
      return 0
    }
    /^##[[:space:]]/ {
      h = $0
      sub(/^##[[:space:]]+/, "", h)
      sub(/[[:space:]]+$/, "", h)
      in_sec = (tolower(h) == "proof")
      in_det = 0
      next
    }
    !in_sec { next }
    {
      t = $0
      gsub(/^[[:space:]]+|[[:space:]]+$/, "", t)
      if (t ~ /^<details[^>]*>$/) { in_det = 1; seen_det = 1; next }
      if (t == "</details>") { in_det = 0; next }
      if (in_det) { out = out "\n" $0 } else if (!seen_det) { summary = summary "\n" $0 }
    }
    END {
      if (!seen_det) exit 0
      s = tolower(summary)
      while (match(s, /[0-9]+[ \t]+([a-z_-]+[ \t]+)?(ok|pass|passed|passes|passing|fail|failed|failing)([^a-z]|$)/)) {
        claim = substr(s, RSTART, RLENGTH)
        before = (RSTART > 1) ? substr(s, RSTART - 1, 1) : ""
        s = substr(s, RSTART + RLENGTH - 1)
        if (before ~ /[a-z0-9.]/) continue
        n = claim
        sub(/[^0-9].*/, "", n)
        if (n + 0 > 0 && !has_num(out, n) && !(n in seen)) { seen[n] = 1; printf "%s ", n }
      }
    }'
}

check_proof_counts() {
  local gaps
  gaps=$(proof_count_gaps)
  [ -z "$gaps" ] && return 0
  fail "'## Proof' summary claims ${gaps% } but the pasted output inside <details> never shows that number; paste the real output or fix the counts (bin/pr-proof makes both)"
}

for heading in "${REQUIRED[@]}"; do
  status=0
  content=$(section_content "$heading") || status=$?
  if [ "$status" -eq 2 ]; then
    fail "PR body is missing the '## ${heading}' section"
    continue
  fi
  if [ -z "$content" ]; then
    fail "'## ${heading}' is empty"
    continue
  fi
  case "$heading" in
    Why) check_why_id "$content" ;;
    Proof) check_proof_claim "$content"; check_proof_counts ;;
  esac
done

check_attribution
if [ -n "${PR_TITLE+x}" ]; then
  check_title
fi

if [ "$errors" -gt 0 ]; then
  echo "PR body fails the template check (${errors} problem(s)). Template: https://github.com/nathan-iel-tran/.github/blob/main/PULL_REQUEST_TEMPLATE.md"
  exit 1
fi
echo "PR body passes the template check"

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

eq() { [ "$1" = "$2" ]; }

TMP="$(mktemp -d)"
trap 'chmod -R u+rwx "$TMP" 2>/dev/null || true; rm -rf "$TMP"' EXIT
. "$REPO/bin/team-dispatch"
set +e

N=0
new_dir() {
  N=$((N + 1))
  D="$TMP/d$N"
  mkdir -p "$D"
}

lesson() {
  local name="$1" repos="$2" sources="$3" date="${4:-2026-01-01}" extra="${5:-}"
  printf -- '---\ntitle: %s\n%s\n%s\ncreated: 2026-01-01\nlast_verified: %s\n%s---\n\nbody\n' "$name" "$repos" "$sources" "$date" "$extra" >"$D/$name.md"
}

pr() { printf '  - https://github.com/%s/pull/%s\n' "$1" "$2"; }
src() { printf 'sources:\n'; local s; for s in "$@"; do pr "${s%#*}" "${s#*#}"; done; }
names() { local f; while IFS= read -r f; do [ -z "$f" ] || printf '%s ' "${f##*/}"; done; }
pick() { names < <(lessons_for_repo "$1" "$D" "${2:-8}"); }

echo "-- lessons scoped to their own repo"

new_dir
lesson one 'repos: [acme/widget]
' "$(src acme/widget#1)"
check "a one-repo lesson is used" eq "$(pick acme/widget)" "one.md "
check "a lesson of another repo is not used for this one" eq "$(pick acme/gadget)" ""
check "repo names compare ignoring case" eq "$(pick ACME/Widget)" "one.md "

new_dir
lesson two 'repos: [acme/widget, acme/gadget]
' "$(src acme/widget#1)"
check "a two-repo lesson is not used for the first repo" eq "$(pick acme/widget)" ""
check "a two-repo lesson is not used for the second repo" eq "$(pick acme/gadget)" ""

new_dir
lesson foreign 'repos: [acme/widget]
' "$(src acme/widget#1 acme/gadget#2)"
check "a lesson with a source from another repo is not used" eq "$(pick acme/widget)" ""

new_dir
lesson prefix 'repos: [acme/widget-api]
' "$(src acme/widget-api#1)"
lesson suffix 'repos: [acme/mywidget]
' "$(src acme/mywidget#1)"
lesson srcprefix 'repos: [acme/widget]
' "$(src acme/widget-api#1)"
lesson owner 'repos: [other-acme/widget]
' "$(src other-acme/widget#1)"
check "a longer name that starts like the repo is not used" eq "$(pick acme/widget)" ""
check "the longer name is used for itself" eq "$(pick acme/widget-api)" "prefix.md "
check "a name that ends like the repo is not used" eq "$(pick acme/widget)" ""

new_dir
lesson nosrc 'repos: [acme/widget]
' ''
lesson emptysrc 'repos: [acme/widget]
' $'sources: []\n'
lesson norepos '' "$(src acme/widget#1)"
lesson emptyrepos 'repos: []
' "$(src acme/widget#1)"
lesson badsrc 'repos: [acme/widget]
' $'sources:\n  - not a url\n'
lesson prsuffix 'repos: [acme/widget]
' $'sources:\n  - https://github.com/acme/widget/pull/1/files\n'
lesson issue 'repos: [acme/widget]
' $'sources:\n  - https://github.com/acme/widget/issues/1\n'
printf 'no front matter\n' >"$D/plain.md"
printf -- '---\ntitle: open\nrepos: [acme/widget]\nsources:\n  - https://github.com/acme/widget/pull/1\n' >"$D/unclosed.md"
check "missing, empty or malformed repos and sources are not used" eq "$(pick acme/widget)" ""

new_dir
lesson stale 'repos: [acme/widget]
' "$(src acme/widget#1)" 2026-01-01 $'stale: true\nstale_reason: superseded\n'
check "a stale lesson is not used" eq "$(pick acme/widget)" ""

new_dir
lesson flow 'repos: ["acme/widget"]
' 'sources: [https://github.com/acme/widget/pull/1, "https://github.com/ACME/Widget/pull/2"]
'
lesson block 'repos:
  - acme/widget
' "$(src acme/widget#3)"
check "flow and block lists both parse, sources ignore case" eq "$(pick acme/widget)" "flow.md block.md "

echo "-- ranking and limits"

new_dir
lesson a-old 'repos: [acme/widget]
' "$(src acme/widget#1)" 2026-01-01
lesson b-new 'repos: [acme/widget]
' "$(src acme/widget#2)" 2026-03-01
lesson c-many 'repos: [acme/widget]
' "$(src acme/widget#3 acme/widget#4)" 2026-01-01
lesson d-new 'repos: [acme/widget]
' "$(src acme/widget#5)" 2026-03-01
check "more sources first, then newer, then file name" eq "$(pick acme/widget)" "c-many.md b-new.md d-new.md a-old.md "
check "the count limit keeps the best" eq "$(pick acme/widget 2)" "c-many.md b-new.md "
check "a limit of one" eq "$(pick acme/widget 1)" "c-many.md "

new_dir
check "an empty directory gives nothing" eq "$(pick acme/widget)" ""
check "an empty directory succeeds" lessons_for_repo acme/widget "$D" 8

new_dir
lesson wrapped 'repos: [acme/widget,
  acme/gadget]' "$(src acme/widget#1)"
lesson wrappedsrc 'repos: [acme/widget]' 'sources: [https://github.com/acme/widget/pull/1,
  https://github.com/acme/gadget/pull/2]'
lesson tabdate 'repos: [acme/widget]' "$(src acme/widget#1)" $'2026-01-01\t# checked'
check "a flow list that wraps over lines is not used" eq "$(pick acme/widget)" "tabdate.md "

new_dir
lesson ok 'repos: [acme/widget]
' "$(src acme/widget#1)"
if [ "$(id -u)" != 0 ]; then
  lesson locked 'repos: [acme/widget]
' "$(src acme/widget#1)"
  chmod 000 "$D/locked.md"
  OUT="$(lessons_for_repo acme/widget "$D" 8 2>/dev/null)"
  RC=$?
  check "an unreadable lesson fails the selection" eq "$RC" 1
  check "an unreadable lesson never falls back to the others" eq "$OUT" ""
fi

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

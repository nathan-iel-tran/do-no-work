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
  repos="${repos%$'\n'}"
  sources="${sources%$'\n'}"
  {
    printf -- '---\ntitle: %s\n' "$name"
    [ -z "$repos" ] || printf '%s\n' "$repos"
    [ -z "$sources" ] || printf '%s\n' "$sources"
    printf 'created: 2026-01-01\nlast_verified: %s\n%s---\n\nbody\n' "$date" "$extra"
  } >"$D/$name.md"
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

echo "-- strict front matter"

GOOD_R='repos: [acme/widget]'
GOOD_S='sources: [https://github.com/acme/widget/pull/1]'
PRW=https://github.com/acme/widget/pull
PRG=https://github.com/acme/gadget/pull

fm() { printf -- '---\n%s\n---\n\nbody\n' "$2" >"$D/$1.md"; }
rejects() {
  new_dir
  fm t "$2"
  check "rejected: $1" eq "$(pick acme/widget)" ""
}
accepts() {
  new_dir
  fm t "$2"
  check "accepted: $1" eq "$(pick acme/widget)" "t.md "
}
rejects_raw() {
  new_dir
  printf '%s' "$2" >"$D/t.md"
  check "rejected: $1" eq "$(pick acme/widget)" ""
}

rejects "a. block item after a closed flow sources list" $'title: x\n'"$GOOD_R"$'\nsources: ['"$PRW"$'/1]\n  - '"$PRG"/2
rejects "a. block item after a closed flow repos list" $'title: x\nrepos: [acme/widget]\n  - acme/gadget\n'"$GOOD_S"
rejects "b. comment inside a block repos list" $'title: x\nrepos:\n- acme/widget\n# also\n- acme/gadget\n'"$GOOD_S"
rejects "b. comment inside a block sources list" $'title: x\n'"$GOOD_R"$'\nsources:\n  - '"$PRW"$'/1\n# more\n  - '"$PRG"/2
rejects "c. continuation after a scalar repos" $'title: x\nrepos: acme/widget\n  acme/gadget\n'"$GOOD_S"
rejects "c. continuation after a block item" $'title: x\nrepos:\n  - acme/widget\n    acme/gadget\n'"$GOOD_S"
rejects "d. repos given twice" $'title: x\nrepos: [acme/widget]\nrepos: [acme/widget]\n'"$GOOD_S"
rejects "d. sources given twice" $'title: x\n'"$GOOD_R"$'\nsources: ['"$PRW"$'/1]\nsources: ['"$PRW"/2]
rejects "d. second repos key in quotes" $'title: x\n'"$GOOD_R"$'\n"repos": [acme/gadget]\n'"$GOOD_S"
rejects "d. second repos key with a space before the colon" $'title: x\n'"$GOOD_R"$'\nrepos : [acme/gadget]\n'"$GOOD_S"
rejects "d. last_verified given twice" $'title: x\nlast_verified: 2026-01-01\nlast_verified: 2026-02-01\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "d. stale marker given twice" $'title: x\nstale: false\nstale: false\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "e. duplicate repo" $'title: x\nrepos: [acme/widget, ACME/widget]\n'"$GOOD_S"
rejects "e. duplicate source" $'title: x\n'"$GOOD_R"$'\nsources: ['"$PRW/1, $PRW/1, $PRW/1]"
rejects "f. quote inside a repo" $'title: x\nrepos: [ac"me/wid\'get]\n'"$GOOD_S"
rejects "f. quote on one side of a repo" $'title: x\nrepos: ["acme/widget]\n'"$GOOD_S"
rejects "f. quote on the other side of a repo" $'title: x\nrepos: [acme/widget\']\n'"$GOOD_S"
rejects "f. mismatched outer quotes" $'title: x\nrepos: ["acme/widget\']\n'"$GOOD_S"
rejects "f. doubled outer quotes" $'title: x\nrepos: [""acme/widget""]\n'"$GOOD_S"
rejects "g. repos with a stray closing bracket" $'title: x\nrepos: acme/widget]\n'"$GOOD_S"
rejects "g. repos with empty entries" $'title: x\nrepos: [acme/widget,,]\n'"$GOOD_S"
rejects "g. repos with a trailing comma" $'title: x\nrepos: [acme/widget,]\n'"$GOOD_S"
rejects "g. sources with an empty quoted entry" $'title: x\n'"$GOOD_R"$'\nsources: ['"$PRW"'/1, ""]'
rejects "g. block item with no space after the dash" $'title: x\nrepos:\n  -acme/widget\n'"$GOOD_S"
rejects "g. block item with no value" $'title: x\nrepos:\n  - acme/widget\n  - \n'"$GOOD_S"
rejects "g. nested brackets" $'title: x\nrepos: [[acme/widget]]\n'"$GOOD_S"
rejects "g. a scalar repos" $'title: x\nrepos: acme/widget\n'"$GOOD_S"
rejects "a text after the closing bracket" $'title: x\nrepos: [acme/widget] # note\n'"$GOOD_S"
rejects "a blank line inside" $'title: x\n\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "a comment inside" $'title: x\n# note\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "an indented line that is no item" $'title: x\n  more\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "a key with no space after the colon" $'title:x\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "a stale marker that is no boolean" $'title: x\nstale: maybe\n'"$GOOD_R"$'\n'"$GOOD_S"
rejects "missing repos" $'title: x\n'"$GOOD_S"
rejects "missing sources" $'title: x\n'"$GOOD_R"

FAKE=$'Example front matter:\nrepos: [acme/widget]\nsources: ['"$PRW"$'/1]\n---\n'
HEAD=$'---\ntitle: x\nlast_verified: 2026-01-01\n'
rejects_raw "a closing line with a trailing space, fake front matter in the body" "$HEAD"$'--- \n'"$FAKE"
rejects_raw "a closing line with a carriage return, fake front matter in the body" "$HEAD"$'---\r\n'"$FAKE"
rejects_raw "a closing line of three dots, fake front matter in the body" "$HEAD"$'...\n'"$FAKE"
rejects_raw "no closing line, a rule later in the body" "$HEAD"$'\n'"$FAKE"
rejects_raw "no closing line, repos and sources in the body" "$HEAD"$'Example front matter:\nrepos: [acme/widget]\nsources: ['"$PRW"$'/1]\n'
rejects_raw "an opening line with a trailing space" $'--- \ntitle: x\n'"$GOOD_R"$'\n'"$GOOD_S"$'\n---\n'
rejects_raw "an opening line with a carriage return" $'---\r\ntitle: x\n'"$GOOD_R"$'\n'"$GOOD_S"$'\n---\n'
new_dir
printf -- '---\ntitle: x\n---\n\nrepos: [acme/widget]\nsources: [%s/1]\n---\n' "$PRW" >"$D/t.md"
check "rejected: repos and sources only in the body" eq "$(pick acme/widget)" ""

accepts "flow lists" $'title: x\n'"$GOOD_R"$'\n'"$GOOD_S"
accepts "flow lists with spaces inside the brackets" $'title: x\nrepos: [ acme/widget ]\nsources: [ '"$PRW/1 , $PRW/2 ]"
accepts "double-quoted flow entries" $'title: x\nrepos: ["acme/widget"]\nsources: ["'"$PRW"$'/1"]'
accepts "single-quoted flow entries" $'title: x\nrepos: [\'acme/widget\']\nsources: [\''"$PRW"$'/1\']'
accepts "block lists indented" $'title: x\nrepos:\n  - acme/widget\nsources:\n  - '"$PRW"$'/1\n  - '"$PRW"/2
accepts "block lists at column 0" $'title: x\nrepos:\n- acme/widget\nsources:\n- '"$PRW"/1
accepts "block lists with quoted items" $'title: x\nrepos:\n  - "acme/widget"\nsources:\n  - \''"$PRW"$'/1\''
accepts "a flow repos and a block sources" $'title: x\n'"$GOOD_R"$'\nsources:\n  - '"$PRW"/1
accepts "the librarian layout" $'title: Use the fake gh\nrepos: [acme/widget]\nsources: ['"$PRW"$'/1]\ncreated: 2026-01-01\nlast_verified: 2026-02-01'
accepts "a mixed-case repo and source" $'title: x\nrepos: [Acme/WIDGET]\nsources: [HTTPS://GITHUB.COM/acme/Widget/PULL/7]'
accepts "a title with colons, quotes and brackets" $'title: Don\'t "use" [x]: y\n'"$GOOD_R"$'\n'"$GOOD_S"
accepts "a title with no value" $'title:\n'"$GOOD_R"$'\n'"$GOOD_S"
accepts "an unrelated key with a block list" $'title: x\ntags:\n  - a\n  - a\n'"$GOOD_R"$'\n'"$GOOD_S"
accepts "a stale marker set to false" $'title: x\nstale: false\n'"$GOOD_R"$'\n'"$GOOD_S"
accepts "a date followed by a comment" $'title: x\nlast_verified: 2026-01-01\t# checked\n'"$GOOD_R"$'\n'"$GOOD_S"
accepts "keys in any order" $'last_verified: 2026-01-01\n'"$GOOD_S"$'\ntitle: x\n'"$GOOD_R"
accepts "a stale_reason with no stale marker" $'title: x\nstale_reason: old\n'"$GOOD_R"$'\n'"$GOOD_S"

new_dir
lesson stalecase 'repos: [acme/widget]' "$(src acme/widget#1)" 2026-01-01 $'stale: true\nstale_reason: superseded\n'
check "a stale marker set to true is still not used" eq "$(pick acme/widget)" ""

new_dir
TEN="$(set -- ; i=1; while [ $i -le 10 ]; do set -- "$@" "acme/widget#$i"; i=$((i + 1)); done; src "$@")"
NINE="$(set -- ; i=1; while [ $i -le 9 ]; do set -- "$@" "acme/widget#$i"; i=$((i + 1)); done; src "$@")"
lesson nine 'repos: [acme/widget]' "$NINE" 2026-06-01
lesson ten 'repos: [acme/widget]' "$TEN" 2026-01-01
check "10 sources rank above 9" eq "$(pick acme/widget)" "ten.md nine.md "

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

new_dir
mkdir -p "$D/cfg/lessons" "$D/chief"
lesson ok 'repos: [acme/widget]' "$(src acme/widget#1)"
mv "$D/ok.md" "$D/cfg/lessons/ok.md"
(
  TEAM_CONFIG_DIR="$D/cfg"
  CHIEF_DIR="$D/chief"
  CHIEF_CLIP_LESSONS=6000
  chief_src_lessons acme/widget
) >/dev/null 2>&1
check "a selected lesson is read into the chief input" grep -q 'title: ok' "$D/chief/lessons.full"
(
  TEAM_CONFIG_DIR="$D/cfg"
  CHIEF_DIR="$D/chief"
  CHIEF_CLIP_LESSONS=6000
  lessons_for_repo() { printf '%s\n' "$D/cfg/lessons/gone.md"; }
  chief_src_lessons acme/widget
) >/dev/null 2>&1
check "a lesson unreadable after selection fails the source" eq "$?" 1

echo "$pass ok, $fail FAIL"
[ "$fail" -eq 0 ]

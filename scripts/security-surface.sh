#!/bin/bash
set -euo pipefail
export LC_ALL=C

HERE="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
POLICY="$HERE/../.github/security-judge/policy.json"
SETS="tools deny hide reopen_paths env hosts git_net_verbs token_permissions workflow_permissions"
ALLOW_SETS="tools reopen_paths env hosts git_net_verbs token_permissions"
PROTECT_SETS="deny hide"
SQ="'"
DQ='"'
TREE=""
WORK=""

usage() {
  cat <<'USAGE'
Usage: scripts/security-surface.sh [--policy FILE] <tree>
       scripts/security-surface.sh compare <base.json> <head.json>

First form: reads the places named in the policy (default: .github/security-judge/policy.json next to
this script, so run it from a trusted checkout) in <tree> and prints one JSON object: sorted string sets
(tools, deny, hide, reopen_paths, env, hosts, git_net_verbs, token_permissions, workflow_permissions) and
digests, the SHA-256 of each pinned function body, constant line and config default. It never runs code
from the tree. A missing file, place or pinned name, or one it cannot parse, is an error.

Second form: prints "surface=<widened|changed|unchanged> floor=<hit|clear>" and then one JSON line with
the added and removed entries of each set and the digest keys that differ.

Exit codes: 0 done, 1 error (named on stderr), 2 usage.
USAGE
}

die() {
  echo "security-surface: $*" >&2
  exit 1
}

cleanup() {
  if [ -n "$WORK" ]; then rm -rf "$WORK"; fi
}

sha_files() {
  if command -v sha256sum >/dev/null 2>&1; then
    sha256sum "$@"
  elif command -v shasum >/dev/null 2>&1; then
    shasum -a 256 "$@"
  else
    die "neither sha256sum nor shasum is installed"
  fi
}

need_file() {
  [ -f "$TREE/$1" ] || die "$1: file not found in the tree"
  [ ! -L "$TREE/$1" ] || die "$1: is a symlink"
}

split_words() {
  awk -v sep="${1:- }" '
    function flush() {
      gsub(/^[ \t]+|[ \t]+$/, "", cur)
      if (cur != "") print cur
      cur = ""
    }
    {
      depth = 0
      cur = ""
      for (i = 1; i <= length($0); i++) {
        c = substr($0, i, 1)
        if (c == "(") depth++
        else if (c == ")" && depth > 0) depth--
        if (depth == 0 && ((sep == "," && c == ",") || (sep == " " && (c == " " || c == "\t")))) flush()
        else cur = cur c
      }
      flush()
    }'
}

string_array() {
  jq -r 'if type == "array" and all(.[]; type == "string") then .[] else error("not an array of strings") end'
}

PLACE_LABEL=""

add_set() {
  local label=""
  case "$1" in env | hosts) label="$PLACE_LABEL|" ;; esac
  awk -v s="$1" -v l="$label" '{ print s "\t" l $0 }' >>"$WORK/sets.tsv"
}

single_def() {
  local file="$1" name="$2" ia="${3-[ \\t]*}"
  awk -v n="$name" -v ia="$ia" '
    $0 ~ "^[ \t]*(function[ \t]+)?" n "[ \t]*\\(\\)" { c++; next }
    $0 ~ "^[ \t]*function[ \t]+" n "([ \t{(]|$)" { c++; next }
    $0 ~ "^" ia "((readonly|declare|export|local|typeset)[ \t]+(-[A-Za-z-]+[ \t]+)*)?" n "\\+?=" { c++ }
    END { exit (c == 1) ? 0 : 3 }' "$TREE/$file" || die "$file: $name is not defined exactly once (a second definition, assignment or spelling would win at run time)"
  local other loader
  case "${file##*/}" in
    team-authority.sh | team-lib.sh) loader='team-(authority|lib)[.]sh' ;;
    *) loader="$(printf '%s' "${file##*/}" | sed 's/[.]/[.]/g')" ;;
  esac
  for other in "$TREE"/bin/team-*; do
    [ -f "$other" ] || continue
    [ "${other#"$TREE"/}" != "$file" ] || continue
    grep -qE "^[ 	]*(\\.|source)[ 	].*($loader)" "$other" || continue
    awk -v n="$name" -v ia="$ia" '
      $0 ~ "^[ \t]*(function[ \t]+)?" n "[ \t]*\\(\\)" { c++; next }
      $0 ~ "^[ \t]*function[ \t]+" n "([ \t{(]|$)" { c++; next }
      $0 ~ "^" ia "((readonly|declare|export|local|typeset)[ \t]+(-[A-Za-z-]+[ \t]+)*)?" n "\\+?=" { c++ }
      END { exit (c == 0) ? 0 : 3 }' "$other" || die "${other#"$TREE"/}: redefines $name from $file (it would win at run time once sourced)"
  done
}

shellvar_raw() {
  local file="$1" name="$2" line v
  need_file "$file"
  single_def "$file" "$name"
  line="$(grep -m1 "^$name=" "$TREE/$file" || true)"
  [ -n "$line" ] || die "$file: $name not found"
  v="${line#"$name"=}"
  case "$v" in
    "$SQ"*"$SQ") v="${v#"$SQ"}"; v="${v%"$SQ"}" ;;
    "$DQ"*"$DQ") v="${v#"$DQ"}"; v="${v%"$DQ"}" ;;
    *) die "$file: $name is not a quoted literal" ;;
  esac
  printf '%s\n' "$v"
}

func_body() {
  local file="$1" name="$2"
  need_file "$file"
  single_def "$file" "$name"
  awk -v n="$name" '
    $0 == n "() {" { starts++; on = 1 }
    on && $0 != n "() {" && /^[A-Za-z_][A-Za-z0-9_]*\(\) \{$/ { bad = 1 }
    on { print }
    on && $0 == "}" { on = 0; closed++ }
    END { if (starts != 1 || closed != 1 || bad) exit 3 }' "$TREE/$file" || die "$file: function $name is missing, duplicated or not closed by a line holding only }"
}

place_shellvar() {
  shellvar_raw "$2" "$3" | split_words " " | add_set "$1"
}

place_shelljson() {
  local raw
  raw="$(shellvar_raw "$2" "$3")"
  printf '%s' "$raw" | string_array | add_set "$1" || die "$2: $3 is not a JSON array of strings"
}

cfg_default_value() {
  local file="$1" name="$2" key="$3" raw
  raw="$(shellvar_raw "$file" "$name")"
  printf '%s' "$raw" | jq -c --arg k "$key" 'if type == "object" and has($k) then .[$k] else error("no such key") end' ||
    die "$file: $name has no key $key, or is not JSON"
}

place_cfgdefault() {
  local value
  value="$(cfg_default_value "$2" "$3" "$4")"
  printf '%s' "$value" | string_array | add_set "$1" || die "$2: $3.$4 is not an array of strings"
}

place_jsonpath() {
  local set="$1" file="$2" path="$3" optional="$4" v
  need_file "$file"
  v="$(jq -c "$path" "$TREE/$file")" || die "$file: not valid JSON, or $path cannot be read"
  if [ "$v" = null ]; then
    [ "$optional" = true ] || die "$file: $path is missing"
    return 0
  fi
  printf '%s' "$v" | string_array | add_set "$set" || die "$file: $path is not an array of strings"
}

place_frontmatter() {
  local set="$1" glob="$2" key="$3" absent="$4" optional="$5" files f
  files=("$TREE"/$glob)
  for f in "${files[@]}"; do
    [ -f "$f" ] || die "$glob: no file matches"
    [ ! -L "$f" ] || die "${f#"$TREE"/}: is a symlink"
  done
  awk -v key="$key" -v absent="$absent" -v optional="$optional" '
    function emit(s,   i, c, depth) {
      depth = 0
      cur = ""
      for (i = 1; i <= length(s); i++) {
        c = substr(s, i, 1)
        if (c == "(") depth++
        else if (c == ")" && depth > 0) depth--
        if (depth == 0 && c == ",") { flush(); continue }
        cur = cur c
      }
      flush()
    }
    function flush() {
      gsub(/^[ \t]+|[ \t]+$/, "", cur)
      if (cur != "") print card ":" cur
      cur = ""
    }
    function finish() {
      if (file == "") return
      if (bad || !closed) { print file ": front matter is missing or not closed" > "/dev/stderr"; fail = 3; return }
      if (!found) {
        if (absent != "") print card ":" absent
        else if (optional != "true") { print file ": no " key " line" > "/dev/stderr"; fail = 4 }
      }
    }
    FNR == 1 { finish(); file = FILENAME; card = file; sub(/^.*\//, "", card); sub(/\.md$/, "", card); bad = ($0 != "---"); closed = 0; found = 0; next }
    closed { next }
    /^---[ \t]*$/ { closed = 1; next }
    index($0, key ":") == 1 {
      v = substr($0, length(key) + 2)
      sub(/^[ \t]+/, "", v)
      if (v == "") { print file ": " key " has no inline value" > "/dev/stderr"; fail = 5; next }
      found = 1
      emit(v)
    }
    END { finish(); if (fail) exit fail }' "${files[@]}" | add_set "$set" || die "$glob: front matter cannot be read"
}

place_kvmap() {
  local set="$1" file="$2" fn="$3" anchor="$4" prefix="$5" body frag pairs inner entries
  body="$(func_body "$file" "$fn")"
  frag="$(printf '%s\n' "$body" | grep -oE -e "$anchor" | head -n 1 || true)"
  [ -n "$frag" ] || die "$file: $fn has no text matching $anchor"
  pairs="$(printf '%s\n' "$frag" | grep -oE '"?[A-Za-z_]+"?: *"[A-Za-z_-]+"' | sed -E 's/"//g; s/: */:/' || true)"
  [ -n "$pairs" ] || die "$file: $fn: no permission pairs in $anchor"
  inner="${frag#*\{}"
  inner="${inner%%\}*}"
  entries="$(printf '%s' "$inner" | tr -cd ',' | wc -c | tr -d ' ')"
  [ "$((entries + 1))" -eq "$(printf '%s\n' "$pairs" | wc -l | tr -d ' ')" ] ||
    die "$file: $fn: an entry of $anchor is not a quoted permission pair"
  printf '%s\n' "$pairs" | sed "s/^/$prefix:/" | add_set "$set"
}

workflow_blocks() {
  awk -v rel="$1" '
    function indent(s) { match(s, /^ */); return RLENGTH }
    function close_block() {
      if (inblock && nblk == 0) print rel "|" ctxb "|empty"
      inblock = 0
    }
    function close_job() {
      if (job != "" && !jobperm) print rel "|" job "|inherit"
      job = ""
      jobperm = 0
    }
    /^[ \t]*#/ { next }
    /^jobs:/ { close_block(); injobs = 1; next }
    injobs && jind == 0 && /^[ \t]+[A-Za-z0-9_-]+:/ { jind = indent($0) }
    injobs && jind > 0 && indent($0) == jind && /^[ \t]+[A-Za-z0-9_-]+:[ \t]*$/ { close_block(); close_job(); job = $1; sub(/:$/, "", job); njobs++; next }
    /^[ \t]*permissions:/ && (indent($0) == 0 || (injobs && indent($0) == jind + 2)) {
      close_block()
      if (injobs && indent($0) > 0) jobperm = 1
      ind = indent($0)
      rest = $0
      sub(/^[ \t]*permissions:[ \t]*/, "", rest)
      sub(/[ \t]*#.*$/, "", rest)
      gsub(/["\047]/, "", rest)
      sub(/[ \t]+$/, "", rest)
      ctx = (ind == 0) ? "-" : job
      if (rest == "{}") print rel "|" ctx "|none"
      else if (rest ~ /^[a-z-]+$/) print rel "|" ctx "|*:" rest
      else if (rest ~ /^\{.*\}$/) {
        inner = substr(rest, 2, length(rest) - 2)
        n = split(inner, parts, ",")
        for (k = 1; k <= n; k++) {
          pair = parts[k]
          gsub(/^[ \t]+|[ \t]+$/, "", pair)
          if (pair !~ /^[A-Za-z-]+:[ \t]*[a-z-]+$/) { print rel ": cannot parse the permissions value: " rest > "/dev/stderr"; bad = 1; continue }
          sub(/:[ \t]*/, ":", pair)
          print rel "|" ctx "|" pair
        }
      } else if (rest != "") { print rel ": cannot parse the permissions value: " rest > "/dev/stderr"; bad = 1 }
      else { inblock = 1; blockind = ind; ctxb = ctx; nblk = 0 }
      next
    }
    inblock {
      if ($0 ~ /^[ \t]*$/) next
      if (indent($0) > blockind) {
        line = $0
        gsub(/["\047]/, "", line)
        if (line !~ /^ *[A-Za-z-]+:[ \t]*[a-z-]+[ \t]*([#].*)?$/) {
          print rel ": cannot parse the permissions line: " $0 > "/dev/stderr"
          bad = 1
          next
        }
        sub(/^ */, "", line)
        sub(/:[ \t]*/, ":", line)
        sub(/[ \t]*#.*$/, "", line)
        sub(/[ \t]+$/, "", line)
        print rel "|" ctxb "|" line
        nblk++
        next
      }
      close_block()
    }
    END { close_block(); close_job(); if (injobs && !njobs) { print rel ": jobs: holds no job it can read" > "/dev/stderr"; bad = 1 }; if (bad) exit 3 }' "$TREE/$1" || die "$1: a permissions block cannot be parsed"
}

place_workflows() {
  local set="$1" glob="$2" f rel n=0
  for f in "$TREE"/$glob "$TREE"/${glob%.yml}.yaml; do
    [ -f "$f" ] || continue
    rel="${f#"$TREE"/}"
    need_file "$rel"
    n=$((n + 1))
    workflow_blocks "$rel" | add_set "$set"
  done
  [ "$n" -gt 0 ] || die "$glob: no file matches"
}

read_places() {
  local US=$'\037' set kind file name key path optional glob absent fn anchor prefix
  while IFS="$US" read -r set kind file name key path optional glob absent fn anchor prefix; do
    case " $SETS " in *" $set "*) ;; *) die "policy: place has unknown set \"$set\"" ;; esac
    PLACE_LABEL="$file"
    case "$kind" in
      shellvar) place_shellvar "$set" "$file" "$name" ;;
      shelljson) place_shelljson "$set" "$file" "$name" ;;
      cfgdefault) place_cfgdefault "$set" "$file" "$name" "$key" ;;
      jsonpath) place_jsonpath "$set" "$file" "$path" "$optional" ;;
      frontmatter) place_frontmatter "$set" "$glob" "$key" "$absent" "$optional" ;;
      kvmap) place_kvmap "$set" "$file" "$fn" "$anchor" "$prefix" ;;
      workflows) place_workflows "$set" "$glob" ;;
      *) die "policy: place has unknown kind \"$kind\"" ;;
    esac
  done < <(jq -r '.places[] | [.set, .kind, (.file // ""), (.name // ""), (.key // ""), (.path // ""), ((.optional // false) | tostring), (.glob // ""), (.absent // ""), (.function // ""), (.anchor // ""), (.prefix // "")] | join("\u001f")' "$POLICY")
}

function_names() {
  local file="$1" pattern="$2" prefix
  case "$pattern" in
    *"*")
      prefix="${pattern%\*}"
      need_file "$file"
      awk -v p="$prefix" '{ line = $0; sub(/^[ \t]*(function[ \t]+)?/, "", line) }
        index(line, p) == 1 && line ~ /^[A-Za-z_][A-Za-z0-9_]*[ \t]*\(\)/ { sub(/[ \t]*\(\).*$/, "", line); print line }' "$TREE/$file" | { grep . || true; }
      ;;
    *) printf '%s\n' "$pattern" ;;
  esac
}

constant_text() {
  local file="$1" name="$2"
  need_file "$file"
  single_def "$file" "$name" ""
  awk -v n="$name" '
    !seen && index($0, n "=") == 1 { seen = 1; print; if ($0 == n "=" sq) multi = 1; next }
    multi { print; if ($0 == sq) multi = 0; next }
    $0 ~ "^[ \t]+((readonly|declare|export|local|typeset)[ \t]+(-[A-Za-z-]+[ \t]+)*)?" n "\\+?=" { extra = extra $0 "\n" }
    END { if (!seen || multi) exit 3; printf "%s", extra }' sq="'" "$TREE/$file" || die "$file: pinned constant $name is missing or not closed"
}

PIN_N=0

pin_slot() {
  PIN_N=$((PIN_N + 1))
  printf '%s\t%s\n' "$PIN_N" "$1" >>"$WORK/pins.tsv"
  PIN_FILE="$WORK/pinned/$PIN_N"
}

read_pinned() {
  local US=$'\037' file name key names n
  mkdir "$WORK/pinned"
  : >"$WORK/pins.tsv"
  while IFS="$US" read -r file name; do
    names="$(function_names "$file" "$name")"
    [ -n "$names" ] || die "$file: no function matches pinned $name"
    while IFS= read -r n; do
      pin_slot "$file::$n"
      func_body "$file" "$n" >"$PIN_FILE"
    done <<<"$names"
  done < <(jq -r '.pinned.functions[] | [.file, .name] | join("\u001f")' "$POLICY")
  while IFS="$US" read -r file name; do
    pin_slot "$file::$name"
    constant_text "$file" "$name" >"$PIN_FILE"
  done < <(jq -r '.pinned.constants[] | [.file, .name] | join("\u001f")' "$POLICY")
  while IFS="$US" read -r file name key; do
    pin_slot "$file::$name.$key"
    cfg_default_value "$file" "$name" "$key" >"$PIN_FILE"
  done < <(jq -r '.pinned.defaults[] | [.file, .name, .key] | join("\u001f")' "$POLICY")
  sha_files "$WORK"/pinned/* | awk '
    FNR == NR { split($0, a, "\t"); key[a[1]] = a[2]; next }
    { h = $1; p = $0; sub(/^[0-9a-f]+ [ *]/, "", p); sub(/^.*\//, "", p); print key[p] "\t" h }' "$WORK/pins.tsv" - >"$WORK/digests.tsv"
}

extract() {
  [ -d "$TREE" ] || die "$TREE: not a directory"
  [ -f "$POLICY" ] || die "$POLICY: policy file not found"
  jq -e --arg sets "$SETS" '(.places | type == "array") and (.pinned | type == "object") and ([.places[].set] as $used | ($sets | split(" ")) | all(.[]; . as $s | $used | index($s) != null))' "$POLICY" >/dev/null ||
    die "$POLICY: not a policy file, or a set has no place"
  WORK="$(mktemp -d)"
  trap cleanup EXIT
  : >"$WORK/sets.tsv"
  read_places
  read_pinned
  jq -Rn -S --arg sets "$SETS" --rawfile dg "$WORK/digests.tsv" '
    [inputs | split("\t") | {set: .[0], value: .[1]}] as $rows
    | (reduce ($sets | split(" "))[] as $s ({}; .[$s] = ([$rows[] | select(.set == $s) | .value] | unique)))
      + {digests: ([$dg | split("\n")[] | select(length > 0) | split("\t") | {(.[0]): .[1]}] | add // {})}' <"$WORK/sets.tsv"
}

compare() {
  local base="$1" head="$2" out surface floor
  [ -f "$base" ] || die "$base: not found"
  [ -f "$head" ] || die "$head: not found"
  out="$(jq -n -c --slurpfile b "$base" --slurpfile h "$head" \
    --arg sets "$SETS" --arg allow "$ALLOW_SETS" --arg protect "$PROTECT_SETS" '
    ($b[0]) as $b | ($h[0]) as $h
    | ($sets | split(" ")) as $all
    | def side($o; $s): ($o[$s] // error("missing set " + $s));
      ([$all[] | {key: ., value: {added: (side($h; .) - side($b; .)), removed: (side($b; .) - side($h; .))}}] | from_entries) as $d
      | (($b.digests // error("missing digests")) as $bd | ($h.digests // error("missing digests")) as $hd
         | [($bd | keys[]), ($hd | keys[])] | unique | map(select($bd[.] != $hd[.]))) as $dk
      | ((($allow | split(" ")) | any(.[]; ($d[.].added | length) > 0))
         or ($d.workflow_permissions.added | any(.[]; test("write(-all)?$|[|]inherit$")))
         or (($protect | split(" ")) | any(.[]; ($d[.].removed | length) > 0))) as $wide
      | ($all | any(.[]; ($d[.].added | length) + ($d[.].removed | length) > 0)) as $chg
      | {surface: (if $wide then "widened" elif $chg then "changed" else "unchanged" end),
         floor: (if ($dk | length) > 0 then "hit" else "clear" end),
         sets: $d, digests: $dk}')" || die "cannot compare $base and $head"
  surface="$(jq -r .surface <<<"$out")"
  floor="$(jq -r .floor <<<"$out")"
  printf 'surface=%s floor=%s\n' "$surface" "$floor"
  jq -c '{sets, digests}' <<<"$out"
}

main() {
  case "${1:-}" in
    -h | --help) usage; return 0 ;;
    compare)
      [ "$#" -eq 3 ] || { usage >&2; return 2; }
      compare "$2" "$3"
      return 0
      ;;
    --policy)
      [ "$#" -eq 3 ] || { usage >&2; return 2; }
      POLICY="$2"
      shift 2
      ;;
  esac
  [ "$#" -eq 1 ] && [ -n "$1" ] || { usage >&2; return 2; }
  TREE="$(cd "$1" 2>/dev/null && pwd)" || die "$1: not a directory"
  extract
}

main "$@"

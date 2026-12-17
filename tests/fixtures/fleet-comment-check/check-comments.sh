#!/bin/bash
set -euo pipefail

if [ $# -lt 1 ] || [ $# -gt 2 ]; then
  echo "usage: check-comments.sh <base-ref> [<head-ref>]" >&2
  exit 2
fi
base="$1"
head="${2:-HEAD}"
if ! git rev-parse --verify --quiet "${base}^{commit}" >/dev/null; then
  echo "::error::base ref '${base}' not found (fetch it, or check out with fetch-depth: 0)" >&2
  exit 2
fi

scanner="$(cd "$(dirname "$0")" && pwd)/comment-scan.awk"
work=$(mktemp -d)
trap 'rm -rf "$work"' EXIT

lang_of() {
  case "$1" in
    node_modules/*|*/node_modules/*|vendor/*|*/vendor/*|dist/*|*/dist/*|build/*|*/build/*|.next/*|*/.next/*|coverage/*|*/coverage/*|testdata/*|*/testdata/*|__generated__/*|*/__generated__/*) return 1 ;;
    *.min.js|*.min.css|*.pb.go|*_gen.go|*.generated.*|*.gen.*|*.d.ts|*.lock|package-lock.json) return 1 ;;
    .github/workflows/*.yml|.github/workflows/*.yaml) echo yml ;;
    *.ts|*.tsx|*.js|*.jsx|*.mjs|*.cjs|*.mts|*.cts) echo ts ;;
    *.py) echo py ;;
    *.go) echo go ;;
    *.sh|*.bash) echo sh ;;
    *.css) echo css ;;
    *.sql) echo sql ;;
    *.rs) echo rs ;;
    *) return 1 ;;
  esac
}

git -c core.quotepath=off diff --unified=0 --no-color --no-ext-diff --src-prefix=a/ --dst-prefix=b/ --diff-filter=AMR "${base}...${head}" | awk '
  /^diff --git / { inhunk = 0; hdr = 0; next }
  /^--- / && !inhunk { hdr = 1; next }
  /^\+\+\+ / && !inhunk && hdr { hdr = 0; f = substr($0, 7); sub(/\t.*$/, "", f); next }
  /^@@ / {
    inhunk = 1
    match($0, /\+[0-9]+(,[0-9]+)?/)
    split(substr($0, RSTART + 1, RLENGTH - 1), a, ",")
    start = a[1] + 0
    count = (a[2] == "") ? 1 : a[2] + 0
    for (k = 0; k < count; k++) printf "%s\t%d\n", f, start + k
  }' >"$work/added.tsv"

: >"$work/out.txt"
while IFS= read -r path; do
  lang=$(lang_of "$path") || continue
  awk -F'\t' -v f="$path" '$1 == f { print $2 }' "$work/added.tsv" >"$work/lines.txt"
  git show "${head}:${path}" >"$work/content.txt"
  if head -n 5 "$work/content.txt" | grep -qE 'Code generated|DO NOT EDIT|@generated|[Aa]uto-?generated'; then continue; fi
  awk -v lang="$lang" -v file="$path" -f "$scanner" "$work/lines.txt" "$work/content.txt" >>"$work/out.txt"
done < <(cut -f1 "$work/added.tsv" | uniq)

if [ ! -s "$work/out.txt" ]; then
  echo "No disallowed comments in added lines"
  exit 0
fi

cat "$work/out.txt"
hits=$(wc -l <"$work/out.txt" | tr -d ' ')
files=$(sed -e 's/^::error file=//' -e 's/,line=.*$//' "$work/out.txt" | sort -u | wc -l | tr -d ' ')
echo "${hits} comment(s) in ${files} file(s) are not allowed."
echo "Policy: no comments by default. Delete them, or rename, extract or type the code instead."
echo "Allowed: license header, public API doc comment, constraint with a link, TODO with a ticket id, lint suppression with a reason."
echo "A human can override with the 'comments-ok' PR label."
exit 1

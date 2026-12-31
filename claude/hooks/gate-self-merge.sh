#!/bin/bash
set -uo pipefail
input=$(cat)
quick_exit() {
  local t=$input shell_word='(^|[^A-Za-z0-9_.-])(sh|ash|csh|tcsh|fish|busybox|source)([^A-Za-z0-9_-]|$)'
  case $t in *'\\'*) return 1 ;; esac
  t=${t//\\n/ }
  t=${t//\\t/ }
  t=${t//\\r/ }
  t=${t//\{\"/}
  case $t in
    *\\*|*[gG][hH]*|*\'*|*\$*|*\`*|*\**|*\?*|*\[*|*\{*|*eval*|*bash*|*zsh*|*dash*|*ksh*|*/dev/*|*/proc/*|*stdin*|*'<('*) return 1 ;;
  esac
  [[ $t =~ $shell_word ]] && return 1
  return 0
}
quick_exit && exit 0
grep_drain() { local r; grep "$@"; r=$?; cat >/dev/null; return "$r"; }
guard_log() { . "$(dirname "$0")/guard-log.sh" 2>/dev/null || { echo "guard-log: helper missing, not logging" >&2; return 0; }; guard_log "$@"; }
if ! command -v jq >/dev/null 2>&1 || ! command -v python3 >/dev/null 2>&1; then
  guard_log gate-self-merge deps-missing ask "$input" ""
  printf '%s\n' '{"hookSpecificOutput":{"hookEventName":"PreToolUse","permissionDecision":"ask","permissionDecisionReason":"gate-self-merge: jq or python3 missing, prompting."}}'
  exit 0
fi
decision() { [ "$1" = allow ] || guard_log gate-self-merge "$3" "$1" "${cmd:-$input}" "$(printf '%s' "$input" | jq -r '.cwd // empty' 2>/dev/null)"; jq -nc --arg d "$1" --arg r "$2" '{hookSpecificOutput:{hookEventName:"PreToolUse",permissionDecision:$d,permissionDecisionReason:$r}}'; exit 0; }
cmd=$(printf '%s' "$input" | python3 "$(dirname "$0")/push-guard.py" --strip) || decision ask "gate-self-merge: push-guard --strip failed" strip-failed
MERGE_FLAG='-{1,2}[A-Za-z][A-Za-z0-9-]*(=[^[:space:];&|]+|[[:space:]]+[^-[:space:];&|][^[:space:];&|]*)?'
MERGE_BODY="gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+merge"
WORDS_PY='
import importlib.util, json, os, re, shlex, sys

spec = importlib.util.spec_from_file_location("push_guard", sys.argv[1])
pg = importlib.util.module_from_spec(spec)
spec.loader.exec_module(pg)
orig_handle = pg.handle

FLAG = r"-{1,2}[A-Za-z][A-Za-z0-9-]*(=[^\s;&|]+|\s+[^-\s;&|][^\s;&|]*)?"
MERGE_RE = re.compile(r"gh\s+pr(\s+" + FLAG + r")*\s+merge(\s|$)", re.M)
SUBST_LEAD = re.compile(r"(^|[;&|\n({])\s*(\$\([^()]*\)|`[^`]*`)(\s|$|[;&|)])")
SUBST_GH_PATH = re.compile(r"(^|[;&|\n({])\s*(\$\([^()]*\)|`[^`]*`)/(\S*/)?[Gg][Hh](\s|$)")
UNRES = re.compile(r"[$`*?\[{]")
CMD_UNRES = re.compile(r"[$`*?{]")
LEAD = {"builtin", "command", "exec"}
SKIP = set(pg.WRAP) | LEAD | {"env"}
INERT = {"echo", "printf", "which", "type", "whereis", "man", "grep", "rg", "cat", "ls", "test", "[", "cd", "mkdir", "rmdir", "rm", "cp", "mv", "touch", "chmod", "brew", "apt", "apt-get"}
gh_calls = []
REPO_FLAGS = ("-R", "--repo")
HELP_FLAGS = ("--help", "-h", "--version")
OPEN_ASK = ("ask", "gh pr has no subcommand word the gate can read (a substitution or stdin may supply it)", "merge-word-expansion")
GH_BUILTIN = set("alias api attestation auth browse cache codespace completion config copilot extension gist gpg-key help issue label licenses org preview project release repo ruleset run search secret ssh-key status variable workflow".split())
SHELL_NAMES = {"bash", "sh", "zsh", "dash", "ksh", "ash", "csh", "tcsh", "fish"}
STDIN_FILES = ("/dev/", "/proc/")
events, asks, opaque = [], [], []


def ask(msg, tag):
    asks.append((msg, tag))


def gh_aliases():
    base = os.environ.get("GH_CONFIG_DIR") or os.path.join(os.environ.get("XDG_CONFIG_HOME") or os.path.join(os.path.expanduser("~"), ".config"), "gh")
    try:
        lines = open(os.path.join(base, "config.yml")).read().splitlines()
    except FileNotFoundError:
        return set()
    names, inside = set(), False
    for line in lines:
        if re.match(r"aliases:\s*$", line):
            inside = True
        elif inside and re.match(r"\s+\S", line):
            m = re.match(r"\s+[\x22\x27]?([^:\x22\x27]+)[\x22\x27]?\s*:", line)
            if m:
                names.add(m.group(1))
        elif line.strip():
            inside = False
    return names


def classify(args):
    i = 0
    while i < len(args) and args[i].startswith("-"):
        if args[i] in HELP_FLAGS:
            return None
        i += 2 if args[i] in REPO_FLAGS else 1
    if i >= len(args):
        return OPEN_ASK
    if UNRES.search(args[i]):
        return ("ask", "the gh subcommand word holds a shell expansion", "gh-word-expansion")
    if args[i] not in GH_BUILTIN and args[i] != "pr":
        if args[i] in gh_aliases():
            return ("ask", "gh " + args[i] + " is an alias and may run pr merge", "gh-alias")
        return None
    if args[i] != "pr":
        return None
    j, takes = i + 1, False
    while j < len(args):
        a = args[j]
        if a.startswith("-"):
            if a in HELP_FLAGS:
                return None
            if a in REPO_FLAGS:
                j, takes = j + 2, False
            else:
                j, takes = j + 1, (a.startswith("--") and "=" not in a) or len(a) == 2
            continue
        if a == "merge":
            return ("merge", args, j)
        if UNRES.search(a) and not takes:
            return ("ask", "the word after gh pr holds a shell expansion", "merge-word-expansion")
        if not takes:
            return None
        j, takes = j + 1, False
    return OPEN_ASK


def merge_info(args, j):
    rest = args[j + 1:]
    num = rest[0] if rest and re.fullmatch(r"[0-9]+", rest[0]) else ""
    ref = next((a for a in rest if not a.startswith("-")), "")
    repo, pins, auto, k = "", [], False, 0
    while k < len(args):
        a = args[k]
        if a in REPO_FLAGS and k + 1 < len(args):
            repo = repo or args[k + 1]
            k += 1
        elif a.startswith("--repo="):
            repo = repo or a[7:]
        elif a.startswith("-R") and not a.startswith("--") and len(a) > 2:
            repo = repo or a[2:].lstrip("=")
        elif a == "--match-head-commit":
            pins.append(args[k + 1] if k + 1 < len(args) else "")
            k += 1
        elif a.startswith("--match-head-commit="):
            pins.append(a.split("=", 1)[1])
        elif a == "--auto" or a.startswith("--auto="):
            auto = True
        k += 1
    return {"num": num, "ref": ref, "repo": repo, "pins": pins, "auto": auto}


def do_gh(args, env, ctx, depth):
    gh_calls.append(1)
    r = classify(args)
    if r is None:
        return
    if r[0] == "ask":
        ask(r[1], r[2])
        return
    events.append(("merge", r[1], r[2], ctx.raw))


def lead_index(w):
    i = 0
    while i < len(w) and (pg.RE_ENV.match(w[i]) or w[i] in SKIP or w[i].startswith("-")):
        i += 1
    return i


def reads_stdin(args):
    skip = False
    for a in args:
        if skip:
            skip = False
        elif a in ("-s", "-"):
            return True
        elif a in ("-o", "+o", "--rcfile", "--init-file"):
            skip = True
        elif a.startswith("-") or a.startswith("+"):
            continue
        else:
            return a.startswith(STDIN_FILES)
    return True


def handle(w, ctx, depth):
    lead = w[:lead_index(w)]
    rest = w[len(lead):]
    if "command" in lead and any(x in ("-v", "-V") for x in lead):
        return
    if rest and os.path.basename(rest[0]) == "busybox":
        rest = rest[1:]
    if rest:
        base = os.path.basename(rest[0])
        if base.lower() == "gh" and base != "gh":
            do_gh(rest[1:], None, ctx, depth)
            return
        if base == "pushd":
            events.append(("pushd",))
        elif base == "cd":
            events.append(("cd", rest[1:]))
        literal_path = "/" in rest[0] and not CMD_UNRES.search(base)
        if CMD_UNRES.search(rest[0]) and not literal_path and rest[0] not in ("$", "`"):
            ask("the command word holds a shell expansion", "command-word-expansion")
        if base == "eval" and any(UNRES.search(x) for x in rest[1:]):
            ask("eval runs text the gate cannot read", "eval-expansion")
        if base in SHELL_NAMES:
            for k, a in enumerate(rest[1:], 1):
                if a.startswith("-") and not a.startswith("--") and "c" in a and k + 1 < len(rest) and UNRES.search(rest[k + 1]):
                    ask("a shell runs text the gate cannot read", "shell-expansion")
            runs_text = any(a.startswith("-") and not a.startswith("--") and "c" in a for a in rest[1:])
            if not runs_text and reads_stdin(rest[1:]):
                opaque.append("a shell reads commands from stdin")
        if base in ("source", ".") and len(rest) > 1 and rest[1].startswith(STDIN_FILES):
            opaque.append("a shell reads commands from stdin")
    before = len(gh_calls)
    orig_handle(w, ctx, depth)
    inert = rest and os.path.basename(rest[0]) in INERT
    if len(gh_calls) == before and not inert and any(os.path.basename(x) == "gh" for x in w):
        opaque.append("gh is run through a wrapper the gate cannot read")


def scan(cmd, ctx, depth):
    if depth > 6:
        raise ValueError("nesting too deep")
    cmd = pg.CUR_SUBST.sub(pg.CUR, cmd)
    for seg, cut in pg.split_segments(cmd):
        if depth < 6:
            for inner in re.findall(r"\$\(([^()]*)\)", seg) + re.findall(r"`([^`]*)`", seg):
                if inner.strip() and inner != seg:
                    scan(inner, ctx, depth + 1)
        words = shlex.split(pg.strip_redirects(seg))
        outer = (ctx.raw, ctx.cut)
        ctx.raw, ctx.cut = seg, cut
        handle(words, ctx, depth)
        ctx.raw, ctx.cut = outer


def cd_target(args):
    if args and args[0] == "--":
        args = args[1:]
    t = args[0] if args else ""
    if not t or t.startswith("-"):
        return "?unresolved"
    if t == "~" or t.startswith("~/"):
        return os.environ.get("HOME", "") + t[1:]
    return t


cmd = sys.stdin.read()
if SUBST_LEAD.search(cmd) or SUBST_GH_PATH.search(cmd):
    ask("a command substitution is the command word", "command-word-expansion")
pg.scan, pg.handle, pg.do_gh = scan, handle, do_gh
scan(cmd, pg.Ctx(sys.argv[2], False), 0)

merges, seen = [], set()
for idx, e in enumerate(events):
    key = (tuple(e[1]), e[3]) if e[0] == "merge" else None
    if key is not None and key not in seen:
        seen.add(key)
        merges.append((idx, e))
out = {"count": len(merges), "visible": sum(len(list(MERGE_RE.finditer(e[3]))) for _, e in merges), "ask": None, "tag": None, "opaque": opaque[0] if opaque else None}
if asks:
    out["ask"], out["tag"] = asks[0]
if merges:
    idx, e = merges[0]
    out.update(merge_info(e[1], e[2]))
    out["pushd"] = any(p[0] == "pushd" for p in events[:idx])
    out["cds"] = [cd_target(p[1]) for p in events[:idx] if p[0] == "cd"]
print(json.dumps(out))
'
printf '%s' "$cmd" | grep_drain -Eq "$MERGE_BODY([[:space:]]|\$)"
merge_rc=$?
[ "$merge_rc" -le 1 ] || decision ask "gate-self-merge: grep failed scanning for gh pr merge" scan-failed
raw_n=0
[ "$merge_rc" -ne 0 ] || raw_n=$(printf '%s' "$cmd" | grep -oE "$MERGE_BODY([[:space:]]|\$)" | wc -l | tr -d ' ')
start_dir=$(printf '%s' "$input" | jq -r '.cwd // empty')
[ -n "$start_dir" ] || start_dir=$PWD
tok=$(printf '%s' "$cmd" | python3 -I -c "$WORDS_PY" "$(dirname "$0")/push-guard.py" "$start_dir") || decision ask "gate-self-merge: could not read the command words, so a gh pr merge could be hidden in it" words-failed
tok_field() { printf '%s' "$tok" | jq -r "$1"; }
tok_ask=$(tok_field '.ask // empty')
[ -z "$tok_ask" ] || decision ask "gate-self-merge: $tok_ask: run one gh pr merge with a literal PR number and -R repo" "$(tok_field '.tag')"
tok_n=$(tok_field '.count')
tok_vis=$(tok_field '.visible')
mode=words
tok_opaque=$(tok_field '.opaque // empty')
if [ -n "$tok_opaque" ] && { [ "$tok_n" -gt 0 ] || [ "$raw_n" -eq 0 ]; }; then
  decision ask "gate-self-merge: $tok_opaque, so a gh pr merge could be hidden in it: run one gh pr merge with a literal PR number and -R repo" opaque-merge
fi
if [ "$tok_n" -eq 0 ]; then
  [ "$raw_n" -gt 0 ] || exit 0
  mode=text
  [ "$raw_n" -eq 1 ] || decision ask "one gh pr merge per command" multi-merge
else
  { [ "$tok_n" -eq 1 ] && [ "$raw_n" -le "$tok_vis" ]; } || decision ask "one gh pr merge per command" multi-merge
fi
pushd_seen=0
cds=""
if [ "$mode" = text ]; then
  seg=$(printf '%s' "$cmd" | grep -oE "$MERGE_BODY([[:space:]][^;&|]*)?" | awk 'NR == 1')
  after=$(printf '%s' "$seg" | sed -E "s/^gh[[:space:]]+pr([[:space:]]+$MERGE_FLAG)*[[:space:]]+merge//")
  num=$(printf '%s' "$after" | grep -oE '^[[:space:]]+[0-9]+' | grep -oE '[0-9]+' | awk 'NR == 1')
  ref=$(printf '%s' "$after" | tr -s ' \t' '\n' | grep -vE '^-|^$' | awk 'NR == 1')
  repo=$(printf '%s' "$seg" | grep -oE '(-R|--repo)[[:space:]=]+[^[:space:];&|]+' | awk 'NR == 1' | sed -E 's/^(-R|--repo)[[:space:]=]+//')
  has_auto=0
  printf '%s' "$seg" | grep -Eq -- '(^|[[:space:]])--auto([[:space:]=]|$)' && has_auto=1
  pin_count=$(printf '%s' "$seg" | grep -oE -- '--match-head-commit' | wc -l | tr -d ' ')
  pin_val=$(printf '%s' "$seg" | grep -oE -- '--match-head-commit[[:space:]=]+[^[:space:]]+' | awk 'NR == 1' | sed -E 's/^--match-head-commit[[:space:]=]+//')
  if [ -z "$repo" ]; then
    pre=$(printf "%s" "$cmd" | python3 -I -c 'import re,sys; print(re.split(r"gh\s+pr\b", sys.stdin.read(), maxsplit=1)[0])')
    printf '%s' "$pre" | grep_drain -Eq '(^|[;&|[:space:]])pushd[[:space:]]'
    [ "$?" -ne 1 ] && pushd_seen=1
    cds=$(printf '%s' "$pre" | grep -oE '(^|[;&|[:space:]])cd[[:space:]]+[^[:space:];&|]+' | sed -E 's/^[;&|[:space:]]*cd[[:space:]]+//' | sed -E "s/^['\"]//; s/['\"]\$//; s|^~|$HOME|")
  fi
else
  num=$(tok_field '.num')
  ref=$(tok_field '.ref')
  repo=$(tok_field '.repo')
  has_auto=$(tok_field 'if .auto then 1 else 0 end')
  pin_count=$(tok_field '.pins | length')
  pin_val=$(tok_field '.pins[0] // ""')
  [ "$(tok_field '.pushd')" = true ] && pushd_seen=1
  cds=$(tok_field '.cds[]?')
fi
if [ -z "$repo" ]; then
  [ "$pushd_seen" -eq 0 ] || decision ask "pushd with gh pr merge: pass -R owner/repo" pushd
  [ "$(printf '%s' "$cds" | grep -c .)" -le 1 ] || decision ask "several cd with gh pr merge: pass -R owner/repo" multi-cd
  dir=$start_dir
  if [ -n "$cds" ]; then
    case "$cds" in /*) dir=$cds ;; *) dir="$dir/$cds" ;; esac
  fi
  url=$(git -C "$dir" remote get-url origin 2>/dev/null)
  repo=$(printf '%s' "$url" | sed -nE 's#^(https://|ssh://)?([^@/]+@)?github\.com[:/]([^/]+/[^/]+)$#\3#p' | sed -E 's/\.git$//')
  [ -n "$repo" ] || decision ask "could not resolve the GitHub repo for gh pr merge in $dir: pass -R owner/repo" repo-unresolved
fi
ref_used=0
if [ -z "$num" ]; then
  [ -n "$ref" ] && ref_used=1 && num=$(gh pr view "$ref" -R "$repo" --json number -q .number 2>/dev/null)
fi
[ -n "$num" ] || decision ask "no PR number parsed: run one gh pr merge per command with a literal PR number and -R repo (no loops or shell variables) so REVIEWED + CI can be checked" no-pr-number
data=$(gh pr view "$num" -R "$repo" --json labels,statusCheckRollup,headRefOid 2>/dev/null)
[ -n "$data" ] || decision ask "gh pr view failed for #$num" gh-view-failed
rev=$(printf '%s' "$data" | jq -r '[.labels[].name | ascii_downcase] | index("reviewed") // empty')
rawchecks=$(printf '%s' "$data" | jq -c '[.statusCheckRollup[]? | {n:(.name // .context), w:((.workflowName // "") | tostring), r:([try ((.detailsUrl // "") | capture("/actions/runs/(?<i>[0-9]+)/").i | tonumber) catch empty] | .[0]), t:(.startedAt // .createdAt // ""), c:((.conclusion // .state // "") | ascii_upcase), s:((.status // "COMPLETED") | ascii_upcase)}]') || decision ask "could not parse checks for #$num" checks-parse
supersede_pairs=$(printf '%s' "$rawchecks" | jq -r '
  def green: .s == "COMPLETED" and (.c == "SUCCESS" or .c == "SKIPPED");
  . as $all
  | [.[] | select(.c == "CANCELLED" and .w != "" and .r != null) as $x
    | $all | map(select(.w == $x.w and .r != null and .r > $x.r)) | group_by(.r)[] | select(all(.[]; green)) | [$x.r, .[0].r]]
  | unique | .[] | "\(.[0]):\(.[1])"') || decision ask "could not parse checks for #$num" checks-parse
run_supersedes() {
  local old new head
  head=$(printf '%s' "$data" | jq -r '.headRefOid // empty') || return 1
  [ -n "$head" ] || return 1
  old=$(gh api "repos/$repo/actions/runs/$1" 2>/dev/null) || return 1
  new=$(gh api "repos/$repo/actions/runs/$2" 2>/dev/null) || return 1
  jq -n -e --argjson o "$old" --argjson n "$new" --arg h "$head" '$o.workflow_id != null and $n.status == "completed" and $n.conclusion == "success" and $n.workflow_id == $o.workflow_id and $n.head_sha == $h' >/dev/null 2>&1
}
superseded='[]'
for pair in $supersede_pairs; do
  old=${pair%%:*}
  new=${pair##*:}
  run_supersedes "$old" "$new" && superseded=$(printf '%s' "$superseded" | jq -c --argjson o "$old" --argjson n "$new" '. + [[$o, $n]]')
done
checks=$(printf '%s' "$rawchecks" | jq -c --argjson ok "$superseded" '
  map(. as $x | select(($x.c == "CANCELLED" and any($ok[]; .[0] == $x.r)) | not))
  | group_by(.n) | map(max_by(.t))') || decision ask "could not parse checks for #$num" checks-parse
total=$(printf '%s' "$checks" | jq 'length')
fail=$(printf '%s' "$checks" | jq '[.[] | select(.c=="FAILURE" or .c=="CANCELLED" or .c=="TIMED_OUT" or .c=="STARTUP_FAILURE" or .c=="ERROR" or .c=="ACTION_REQUIRED")] | length')
pend=$(printf '%s' "$checks" | jq '[.[] | select(.s!="COMPLETED" or .c=="" or .c=="PENDING" or .c=="EXPECTED")] | length')
CI_BOT='github-actions[bot]'
me=""
me_login() { gh api user 2>/dev/null | jq -r '.login // empty'; }
carries_label() { printf '%s' "$data" | jq -e --arg l "$1" '[.labels[].name | ascii_downcase] | index($l) != null' >/dev/null 2>&1; }
newest_reviewed_event() {
  local events
  events=$(gh api "repos/$repo/issues/$num/events?per_page=100" --paginate 2>/dev/null) || return 1
  printf '%s' "$events" | jq -s -c 'add // [] | map(select((.event == "labeled" or .event == "unlabeled") and ((.label.name // "") | ascii_downcase) == "reviewed")) | last | select(.event == "labeled") | {login: (.actor.login // ""), type: (.actor.type // ""), at: (.created_at // "")}'
}
label_after_head_checks() { printf '%s' "$rawchecks" | jq -e --arg at "$1" '[.[].t | select(. != "")] | min | . != null and $at >= .' >/dev/null 2>&1; }
pinned_to_head() {
  [ "$ref_used" = 0 ] || return 1
  local head
  head=$(printf '%s' "$data" | jq -r '.headRefOid // empty') || return 1
  [[ "$head" =~ ^[0-9a-f]{40}$ ]] || return 1
  [ "$has_auto" = 0 ] || return 1
  [ "$pin_count" -eq 1 ] || return 1
  [ "$pin_val" = "$head" ]
}
head_bound_review_ok() {
  pinned_to_head || return 1
  local head status
  head=$(printf '%s' "$data" | jq -r '.headRefOid // empty') || return 1
  [ -n "$me" ] || me=$(me_login) || return 1
  [ -n "$me" ] || return 1
  status=$(gh api "repos/$repo/commits/$head/statuses?per_page=100" 2>/dev/null) || return 1
  printf '%s' "$status" | jq -e --arg me "$me" --arg desc "^independent reviewer PASS on ${head:0:12} by [A-Za-z0-9_-]{6,64}\$" '[.[] | select(.context=="independent-review")] | sort_by(.id) | last | (.state=="success" and .creator.login==$me and .creator.type=="User" and ((.description // "") | test($desc)))' >/dev/null 2>&1
}
[ -n "$rev" ] || decision ask "PR #$num lacks REVIEWED label" not-reviewed
[ "${total:-0}" -gt 0 ] || decision ask "PR #$num has no CI checks" no-checks
[ "${fail:-1}" = "0" ] || decision ask "PR #$num has ${fail:-?} failing check(s)" failing-checks
[ "${pend:-1}" = "0" ] || decision ask "PR #$num has ${pend:-?} pending check(s); wait for CI" pending-checks
actor=$(newest_reviewed_event) || decision ask "PR #$num: could not read who applied REVIEWED (the label events call or its parse failed)" reviewed-provenance
[ -n "$actor" ] || decision ask "PR #$num: could not read who applied REVIEWED (no REVIEWED label event, or the newest one is not a label)" reviewed-provenance
actor_login=$(printf '%s' "$actor" | jq -r '.login')
actor_type=$(printf '%s' "$actor" | jq -r '.type')
actor_at=$(printf '%s' "$actor" | jq -r '.at')
needs_human=0
carries_label needs-human && needs_human=1
if [ "$actor_login" = "$CI_BOT" ] && [ "$actor_type" = Bot ]; then
  if [ "$needs_human" = 1 ]; then
    why="the PR carries needs-human"
  elif label_after_head_checks "$actor_at"; then
    pinned_to_head || decision ask "PR #$num: REVIEWED came from CI, but the merge must pin the head: add --match-head-commit <head> (the full sha of gh pr view $num --json headRefOid -q .headRefOid), exactly once, with no --auto" no-head-pin
    decision allow "PR #$num REVIEWED + CI green"
  else
    why="the label is older than the head's checks"
  fi
else
  me=$(me_login) || decision ask "PR #$num: could not read your gh login to check who applied REVIEWED" user-lookup-failed
  { [ -n "$me" ] && [ "$actor_login" = "$me" ] && [ "$actor_type" = User ]; } || decision ask "PR #$num: REVIEWED was applied by $actor_login ($actor_type): only $CI_BOT or your own login counts" reviewed-actor
  why="REVIEWED applied by $actor_login"
fi
head_bound_review_ok || decision ask "PR #$num: REVIEWED is not a CI label for this head ($why), so it needs an independent-review success on the head created by you with a reviewer id (review-pass), exactly one --match-head-commit <head> and no --auto" no-head-bound-review
decision allow "PR #$num REVIEWED + independent review bound to its head + CI green"

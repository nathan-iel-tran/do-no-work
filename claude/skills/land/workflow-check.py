#!/usr/bin/env python3
import json
import os
import re
import sys

PROTECTED = ("permissions", "secrets", "token", "runs-on", "pull_request_target",
             "workflow_run", "self-hosted", "environment")
BUILT = ("[", "format(", "join(", "tojson(", "fromjson(")
HUNK = re.compile(r"^@@ -(\d+)(?:,(\d+))? \+(\d+)(?:,(\d+))? @@")
USES = re.compile(r"""^\s*(?:-\s+)*["']?uses["']?\s*:(.*)$""")
USES_ANY = re.compile(r"""uses["']?\s*:""")
PINNED = re.compile(r"^([A-Za-z0-9_.-]+)/[A-Za-z0-9_.-]+(?:/[A-Za-z0-9_./-]+)?@[0-9a-f]{40}$")
IF_KEY = re.compile(r"""^\s*(?:-\s+)*["']?if["']?\s*:\s*(.*)$""")
BLOCK_OPEN = re.compile(r"(?:[:-]\s+|^)[|>][+-]?[1-9]?[+-]?$")
EXPR = re.compile(r"\$\{\{.*?\}\}")
NOEOL = "\\ No newline at end of file"


class Fail(Exception):
    pass


def need(ok, msg):
    if not ok:
        raise Fail(msg)


def clean(line, errs):
    out, i, n = [], 0, len(line)
    while i < n:
        c, prev = line[i], (line[i - 1] if i else " ")
        if c == "#" and prev in " \t":
            break
        if c in "\"'" and prev in " \t[{,:":
            j = i + 1
            while j < n and line[j] != c:
                if c == '"' and line[j] == "\\":
                    if line[j + 1:j + 2] in ("x", "u", "U"):
                        errs.append("escape sequence in a double-quoted scalar")
                    j += 1
                j += 1
                if c == "'" and line[j:j + 2] == "''":
                    j += 2
            if j >= n:
                errs.append("unclosed quote")
                break
            out.append("Q")
            i = j + 1
            continue
        out.append(c)
        i += 1
    return EXPR.sub("E", "".join(out))


def node_start(s, i):
    p = s[:i].rstrip()
    return p == "" or p[-1] in "[{,:" or p.replace("-", "").strip() == ""


def structure_errors(raw, cleaned, idx, errs):
    if "\t" in raw[:len(raw) - len(raw.lstrip(" \t"))]:
        errs.append("tab in indentation")
    if raw.startswith("%"):
        errs.append("directive")
    if re.match(r"^(---|\.\.\.)(\s|$)", raw) and not (idx == 0 and raw.startswith("---")):
        errs.append("extra document marker")
    depth = 0
    for ch in cleaned:
        depth += (ch in "[{") - (ch in "]}")
        if depth < 0:
            break
    if depth != 0:
        errs.append("unbalanced flow brackets")
    names = {"&": "anchor", "*": "alias", "!": "tag"}
    for m in re.finditer(r"[&*!?]|<<", cleaned):
        i, g = m.start(), m.group()
        if (i and cleaned[i - 1] not in " \t[{,") or not node_start(cleaned, i):
            continue
        if g in names:
            errs.append(names[g])
        elif g == "?" and cleaned[i + 1:i + 2] in ("", " "):
            errs.append("explicit key")
        elif g == "<<" and cleaned[i + 2:].lstrip().startswith(":"):
            errs.append("merge key")


def scan(text, errs, tag):
    lines = text.split("\n")
    if lines[-1] == "":
        lines.pop()
    recs, stack, block = [], [], None
    for idx, raw in enumerate(lines):
        indent = len(raw) - len(raw.lstrip(" "))
        rec = {"raw": raw, "kind": "blank", "indent": indent, "parent": None, "owner": None}
        recs.append(rec)
        if block is not None:
            if not raw.strip() or indent > block[0]:
                rec["owner"] = block[1]
                rec["kind"] = "block" if raw.strip() else "blank"
                continue
            block = None
        if not raw.strip():
            continue
        if raw.lstrip(" \t").startswith("#"):
            rec["kind"] = "comment"
            continue
        local = []
        cleaned = clean(raw, local)
        structure_errors(raw, cleaned, idx, local)
        errs.extend("%s line %d: %s" % (tag, idx + 1, e) for e in local)
        rec["kind"] = "struct"
        s = cleaned.strip()
        dash = re.match(r"-(\s|$)", s) is not None
        empty_key = not dash and s.endswith(":")
        while stack and (stack[-1][0] > indent or (stack[-1][0] == indent and not (dash and stack[-1][2]))):
            stack.pop()
        rec["parent"] = stack[-1][1] if stack else None
        stack.append((indent, idx, empty_key))
        if BLOCK_OPEN.search(s):
            lead = re.match(r"( *)((?:- +)*)", raw)
            col = len(lead.group(1)) + len(lead.group(2))
            if lead.group(2) and raw[col:col + 1] in ("|", ">"):
                col -= len(re.search(r"(- +)$", lead.group(2)).group(1))
            block = (col, idx)
    return recs


def up(recs, i):
    return recs[i]["owner"] if recs[i]["kind"] == "block" else recs[i]["parent"]


def chain(recs, i):
    out = [i]
    while up(recs, i) is not None:
        i = up(recs, i)
        out.append(i)
    return out


def apply_patch(entry, base, head):
    patch = entry.get("patch")
    need(isinstance(patch, str) and patch, "patch missing")
    need(patch.startswith("@@"), "patch does not start with a hunk header")
    need("\r" not in patch, "carriage return in the patch")
    lines = patch.split("\n")
    if lines[-1] == "":
        lines.pop()
    added, removed, pairs = [], [], []
    bi = hi = k = 0
    try:
        while k < len(lines):
            m = HUNK.match(lines[k])
            need(m, "unexpected patch line: " + lines[k][:60])
            os_, ns = int(m.group(1)), int(m.group(3))
            oc = 1 if m.group(2) is None else int(m.group(2))
            nc = 1 if m.group(4) is None else int(m.group(4))
            gap = (os_ if oc else os_ + 1) - 1 - bi
            need(gap >= 0 and hi + gap == (ns if nc else ns + 1) - 1, "hunk header out of order or offset")
            need(base[bi:bi + gap] == head[hi:hi + gap] and bi + gap <= len(base), "head differs from the base outside the patch")
            pairs += [(bi + g, hi + g) for g in range(gap)]
            bi, hi, so, sn, k = bi + gap, hi + gap, 0, 0, k + 1
            while k < len(lines) and not lines[k].startswith("@@"):
                t, s = lines[k][:1], lines[k][1:]
                if t in (" ", "-"):
                    need(base[bi] == s, "context or removed line does not match the base file")
                    if t == " ":
                        need(head[hi] == s, "context line does not match the head file")
                        pairs.append((bi, hi))
                        hi, sn = hi + 1, sn + 1
                    else:
                        removed.append(bi)
                    bi, so = bi + 1, so + 1
                elif t == "+":
                    need(head[hi] == s, "added line does not match the head file")
                    added.append(hi)
                    hi, sn = hi + 1, sn + 1
                else:
                    need(lines[k] == NOEOL, "unexpected patch line: " + lines[k][:60])
                k += 1
            need(so == oc and sn == nc, "hunk line count does not match its header")
    except IndexError:
        raise Fail("patch runs past the end of a file")
    need(base[bi:] == head[hi:], "head file differs from the base plus the patch")
    pairs += list(zip(range(bi, len(base)), range(hi, len(head))))
    need(len(added) == entry.get("additions"), "additions total %d does not match the entry" % len(added))
    need(len(removed) == entry.get("deletions"), "deletions total %d does not match the entry" % len(removed))
    return added, removed, pairs


def dynamic_runner(recs, job):
    for k in range(job + 1, len(recs)):
        if recs[k]["kind"] != "struct":
            continue
        if recs[k]["indent"] <= recs[job]["indent"]:
            break
        m = re.match(r"^\s*runs-on\s*:(.*)$", recs[k]["raw"], re.I)
        if m:
            v = re.sub(r"\s+#.*$", "", m.group(1)).strip()
            return v == "" or "${{" in v or v[0] in "|>"
    return False


def strategy_runner(recs, other, i):
    for j in chain(recs, i):
        if recs[j]["raw"].strip().lstrip("- ").lower().startswith("strategy") and recs[j]["parent"] is not None:
            job = recs[j]["parent"]
            text = recs[job]["raw"].strip()
            if dynamic_runner(recs, job):
                return True
            return any(r["raw"].strip() == text and r["indent"] == recs[job]["indent"] and dynamic_runner(other, o)
                       for o, r in enumerate(other))
    return False


def parse_uses(raw):
    m = USES.match(raw)
    if not m:
        return None
    v = m.group(1).strip()
    q = re.fullmatch(r"""(["'])([^"'\\]*)\1\s*(?:#.*)?""", v)
    return q.group(2) if q else re.sub(r"\s+#.*$", "", v)


def uses_errors(raw, owners, removed_ids):
    if not USES_ANY.search(raw):
        return []
    v = parse_uses(raw)
    m = PINNED.match(v) if v is not None else None
    if not m or ".." in v:
        return ["uses is not owner/repo@<40 hex>: " + raw.strip()[:60]]
    if m.group(1).lower() in owners or v.split("@")[0].lower() in removed_ids:
        return []
    return ["third-party action not already used in this file: " + v.split("@")[0]]


def expression_errors(raw):
    errs, pos = [], 0
    while True:
        a, b = raw.find("${{", pos), raw.find("}}", pos)
        if a == -1 and b == -1:
            break
        c = raw.find("}}", a + 3) if a != -1 else -1
        if (b != -1 and (a == -1 or b < a)) or c == -1:
            errs.append("expression split across lines")
            break
        if any(x in raw[a + 3:c].lower() for x in BUILT):
            errs.append("expression builds a name at run time")
        pos = c + 2
    m = IF_KEY.match(raw)
    if m and "${{" not in m.group(1) and any(x in m.group(1).lower() for x in BUILT):
        errs.append("expression builds a name at run time")
    return errs


def line_errors(recs, other, i, changed, is_head, owners, removed_ids):
    raw = recs[i]["raw"]
    if recs[i]["kind"] in ("blank", "comment"):
        return []
    errs = []
    low = " ".join(recs[j]["raw"].lower() for j in chain(recs, i))
    hit = [t for t in PROTECTED if t in low]
    if hit:
        errs.append("touches " + ", ".join(hit))
    if strategy_runner(recs, other, i):
        errs.append("changes a strategy whose runs-on is an expression or block value")
    if not changed:
        return errs
    if any(ord(c) > 127 for c in raw):
        errs.append("non-ASCII character")
    errs += expression_errors(raw)
    if is_head:
        errs += uses_errors(raw, owners, removed_ids)
    return errs


def reparented(brecs, hrecs, pairs):
    fwd, back = dict(pairs), {h: b for b, h in pairs}
    deep_b, deep_h = set(), set()
    for b, h in pairs:
        ub, uh = up(brecs, b), up(hrecs, h)
        if ub is None or uh is None:
            same = ub is None and uh is None
        else:
            same = fwd.get(ub) == uh or (ub not in fwd and uh not in back and brecs[ub]["indent"] == hrecs[uh]["indent"])
        if not same:
            deep_b.add(b)
            deep_h.add(h)
    return deep_b, deep_h


def check(entry, base_text, head_text, owner, first_party):
    if entry.get("status") not in ("added", "modified"):
        return ["status %s is not checked" % entry.get("status")]
    for text in (base_text, head_text):
        if "\r" in text or any(ord(c) < 32 and c not in "\n\t" for c in text):
            return ["carriage return or control character in a file"]
    errs = []
    brecs, hrecs = scan(base_text, errs, "base"), scan(head_text, errs, "head")
    try:
        added, removed, pairs = apply_patch(entry, [r["raw"] for r in brecs], [r["raw"] for r in hrecs])
    except Fail as f:
        return errs + [str(f)]
    owners = {"actions", "github", owner.lower()} | {o.lower() for o in first_party}
    removed_ids = {parse_uses(brecs[i]["raw"]).split("@")[0].lower() for i in removed
                   if "@" in (parse_uses(brecs[i]["raw"]) or "")}
    deep_b, deep_h = reparented(brecs, hrecs, pairs)
    for recs, other, rows, deep, tag in ((brecs, hrecs, set(removed), deep_b, "base"),
                                         (hrecs, brecs, set(added), deep_h, "head")):
        for i in sorted(rows | deep):
            errs += ["%s line %d: %s" % (tag, i + 1, e)
                     for e in line_errors(recs, other, i, i in rows, tag == "head", owners, removed_ids)]
    return errs


def main(argv):
    entry_path, base_path, head_path, owner = argv[1:5]
    first_party = [x for x in (argv[5] if len(argv) > 5 else "").split(",") if x]
    with open(entry_path, encoding="utf-8") as f:
        entry = json.load(f)
    base_text = ""
    if entry.get("status") != "added":
        if not os.path.isfile(base_path):
            print("base file unreadable")
            return 1
        with open(base_path, encoding="utf-8") as f:
            base_text = f.read()
    with open(head_path, encoding="utf-8") as f:
        head_text = f.read()
    errs = check(entry, base_text, head_text, owner, first_party)
    for e in errs:
        print(e)
    return 1 if errs else 0


if __name__ == "__main__":
    try:
        sys.exit(main(sys.argv))
    except Exception as exc:
        print("checker error: %s" % exc)
        sys.exit(1)

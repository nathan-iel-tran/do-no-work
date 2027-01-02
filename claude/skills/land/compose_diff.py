#!/usr/bin/env python3
import difflib
import re
import sys

NUMBER = r"(?:0|[1-9][0-9]{0,8})"
DURATION = r"(?:%s(?:ns|us|ms|s|m|h))+" % NUMBER
RETRIES = r"(?:0|[1-9][0-9]{0,2})"
DURATION_KEYS = "interval|start_period|start_interval|timeout"
TIMING_LINE = re.compile(
    r"^( +)(?:(?:%s): +%s|retries: +%s)$" % (DURATION_KEYS, DURATION, RETRIES),
    re.ASCII,
)
FORBIDDEN_TEXT = re.compile("[\x00-\x09\x0b-\x1f\x7f\u0085\u2028\u2029\ufeff]")
FILE_MARKER = re.compile(r"^(?:---|\.\.\.|%)")
KEY_LINE = re.compile(r"^( +)([A-Za-z_][A-Za-z0-9_]*):(?: +(.*?))?$")
SERVICE_LINE = re.compile(r"^[A-Za-z0-9_.-]+:$")
X_LINE = re.compile(r"^x-[A-Za-z0-9_.-]+:(?: +&([A-Za-z0-9_-]+))?$")
SEQ_ITEM = re.compile(r"^( +)- +(.+?)$")
QUOTED = re.compile(r"""^(?:"[^"\\]*"|'[^']*')(?:\s+#.*)?$""")
FLOW_SEQ = re.compile(r"^\[[^\[\]{}#]*\](?:\s+#.*)?$")
PLAIN_START = re.compile(r"^[^\s\[\]{}&*!|>%@`\"'#,?:-]")
COMMENT = re.compile(r"\s+#.*$")
HEALTHCHECK_LINE = re.compile(r"^healthcheck:(?: +&([A-Za-z0-9_-]+))?$")
ANCHOR = re.compile(r"&([A-Za-z0-9_-]+)")


class Refused(Exception):
    pass


def indent_of(line):
    return len(line) - len(line.lstrip(" "))


def skippable(line):
    stripped = line.strip()
    return stripped == "" or stripped.startswith("#")


def read(path):
    with open(path, "rb") as f:
        raw = f.read()
    try:
        text = raw.decode("utf-8")
    except UnicodeDecodeError:
        raise Refused("not UTF-8")
    if FORBIDDEN_TEXT.search(text):
        raise Refused("control character, tab, carriage return, BOM or Unicode line break")
    lines = text.split("\n")
    if any(FILE_MARKER.match(line) for line in lines):
        raise Refused("document marker")
    return lines


def chain_of(lines, i):
    bound = indent_of(lines[i])
    chain = []
    for j in range(i - 1, -1, -1):
        if skippable(lines[j]):
            continue
        ind = indent_of(lines[j])
        if ind < bound:
            chain.insert(0, (j, ind, lines[j].strip()))
            bound = ind
            if ind == 0:
                break
    if not chain or chain[0][1] != 0:
        raise Refused("no top-level parent")
    return chain


def healthcheck_parent(chain):
    names = [c[2] for c in chain]
    if len(chain) == 3 and names[0] == "services:" and SERVICE_LINE.match(names[1]) and HEALTHCHECK_LINE.match(names[2]):
        return chain[2]
    if len(chain) == 2 and X_LINE.match(names[0]) and HEALTHCHECK_LINE.match(names[1]):
        return chain[1]
    if len(chain) == 1 and X_LINE.match(names[0]):
        return chain[0]
    raise Refused("changed line is not in a service healthcheck or an x- anchor")


def simple_value(value):
    if value[0] == '"' or value[0] == "'":
        return bool(QUOTED.match(value))
    if value[0] == "[":
        return bool(FLOW_SEQ.match(value))
    if not PLAIN_START.match(value):
        return False
    plain = COMMENT.sub("", value)
    return "#" not in plain and ": " not in plain and not plain.endswith(":")


def check_subtree(lines, parent):
    start, parent_indent, _ = parent
    child_indent = None
    previous = None
    previous_empty_key = None
    for j in range(start + 1, len(lines)):
        line = lines[j]
        if skippable(line):
            continue
        ind = indent_of(line)
        if ind <= parent_indent:
            break
        if child_indent is None:
            child_indent = ind
        if ind == child_indent:
            m = KEY_LINE.match(line)
            if not m:
                raise Refused("healthcheck child is not a simple key line")
            value = m.group(3)
            if value is None or value == "":
                previous_empty_key = j
            elif not simple_value(value):
                raise Refused("healthcheck value is not simple")
            else:
                previous_empty_key = None
            previous = j
            continue
        m = SEQ_ITEM.match(line)
        if not m or ind <= child_indent or previous is None or not simple_value(m.group(2)):
            raise Refused("healthcheck nested line is not a simple list item")
        if previous_empty_key is None or (previous != previous_empty_key and not SEQ_ITEM.match(lines[previous])):
            raise Refused("list item is not directly under an empty key")
        previous = j
    return child_indent


def anchor_used_elsewhere(parent, texts):
    m = ANCHOR.search(parent[2])
    if not m:
        return False
    name = re.escape(m.group(1))
    use = re.compile(r"\*%s(?![A-Za-z0-9_-])" % name)
    allowed = re.compile(r"^ +healthcheck: +\*%s(?![A-Za-z0-9_-])(?:\s+#.*)?$" % name)
    for text in texts:
        for line in text.split("\n"):
            if use.search(line) and not allowed.match(line):
                return True
    return False


def judge(base, head):
    base_lines, head_lines = read(base), read(head)
    joined = ["\n".join(base_lines), "\n".join(head_lines)]
    chains = []
    for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, base_lines, head_lines, autojunk=False).get_opcodes():
        if op == "equal":
            continue
        hunk = []
        for lines, a, b in ((base_lines, i1, i2), (head_lines, j1, j2)):
            for i in range(a, b):
                if not TIMING_LINE.match(lines[i]):
                    raise Refused("changed line %d is not a healthcheck timing line" % (i + 1))
                chain = chain_of(lines, i)
                parent = healthcheck_parent(chain)
                child_indent = check_subtree(lines, parent)
                if indent_of(lines[i]) != child_indent:
                    raise Refused("changed line is not at the healthcheck child indent")
                if anchor_used_elsewhere(parent, joined):
                    raise Refused("the anchor is used other than as a healthcheck value")
                hunk.append([(c[1], c[2]) for c in chain])
        if any(c != hunk[0] for c in hunk):
            raise Refused("a hunk spans more than one parent")
        chains.append(hunk)
    return chains


def main():
    if sys.argv[1:] == ["--check"]:
        return 0
    if len(sys.argv) != 3:
        print("usage: compose_diff.py BASE HEAD", file=sys.stderr)
        return 2
    try:
        judge(sys.argv[1], sys.argv[2])
    except Refused as e:
        print("not a healthcheck timing change: %s" % e)
        return 1
    except (OSError, ValueError) as e:
        print("cannot read: %s" % e, file=sys.stderr)
        return 2
    return 0


if __name__ == "__main__":
    sys.exit(main())

#!/usr/bin/env python3
import fnmatch
import json
import os
import re
import signal
import sys
import time

MAX_RULE_BYTES = 64 * 1024
MAX_RULES = 100
MAX_PATTERN_CHARS = 512
MAX_INPUT_CHARS = 256 * 1024
REGEX_TIMEOUT_S = 0.025
TOTAL_BUDGET_S = 0.5
EVENTS = ("bash", "file")
ACTIONS = ("warn", "block")
FILE_TOOLS = ("Edit", "Write", "MultiEdit")


class RegexTimeout(Exception):
    pass


def _on_alarm(signum, frame):
    raise RegexTimeout()


BLOCK_SCALAR = re.compile(r"^[|>][+-]?[0-9]?$")
LOAD_ERRORS = (OSError, ValueError, re.error, OverflowError, RecursionError, UnicodeDecodeError)
HAS_TIMER = hasattr(signal, "setitimer") and hasattr(signal, "SIGALRM")


def parse_frontmatter(text):
    lines = text.replace("\r\n", "\n").lstrip("\ufeff").split("\n")
    if not lines or lines[0].strip() != "---":
        raise ValueError("no frontmatter")
    meta = {}
    for i, line in enumerate(lines[1:], start=1):
        if line.strip() == "---":
            return meta, "\n".join(lines[i + 1:]).strip()
        key, sep, value = line.partition(":")
        if sep and key.strip() and not line.startswith((" ", "#")):
            if BLOCK_SCALAR.match(value.strip()):
                raise ValueError("block scalars unsupported for " + key.strip())
            meta[key.strip()] = unquote(value.strip())
    raise ValueError("frontmatter is not closed")


def unquote(value):
    if len(value) >= 2 and value[0] == value[-1] and value[0] in "\"'":
        return value[1:-1]
    return value


def build_rule(path, text):
    meta, body = parse_frontmatter(text)
    if meta.get("enabled", "true").lower() == "false":
        return None
    for key in ("name", "event", "pattern"):
        if not meta.get(key):
            raise ValueError("missing " + key)
    if meta["event"] not in EVENTS:
        raise ValueError("unsupported event " + meta["event"])
    action = meta.get("action", "warn")
    if action not in ACTIONS:
        raise ValueError("unsupported action " + action)
    if len(meta["pattern"]) > MAX_PATTERN_CHARS:
        raise ValueError("pattern over %d chars" % MAX_PATTERN_CHARS)
    return {
        "name": meta["name"],
        "event": meta["event"],
        "action": action,
        "path": meta.get("path", ""),
        "regex": re.compile(meta["pattern"]),
        "message": meta.get("message") or body or meta["name"],
    }


def read_rule(path):
    if not os.path.isfile(path):
        raise ValueError("not a regular file")
    if os.path.getsize(path) > MAX_RULE_BYTES:
        raise ValueError("file over %d bytes" % MAX_RULE_BYTES)
    with open(path, encoding="utf-8-sig") as f:
        return build_rule(path, f.read())


def load_rules(rules_dir, diags):
    try:
        names = sorted(n for n in os.listdir(rules_dir) if n.endswith(".md"))
    except OSError as e:
        diags.append("rules-gate: cannot read %s: %s" % (rules_dir, e))
        return []
    rules = []
    for name in names[:MAX_RULES]:
        try:
            rule = read_rule(os.path.join(rules_dir, name))
        except LOAD_ERRORS as e:
            diags.append("rules-gate: skipped %s: %s" % (name, e))
            continue
        if rule:
            rules.append(rule)
    if len(names) > MAX_RULES:
        diags.append("rules-gate: skipped %d rule files over the limit of %d" % (len(names) - MAX_RULES, MAX_RULES))
    return rules


def edit_texts(ti, diags):
    parts = [ti.get("new_string"), ti.get("content")]
    edits = ti.get("edits") or []
    if not isinstance(edits, list):
        diags.append("rules-gate: ignored malformed edits in tool input")
        return [p for p in parts if isinstance(p, str)]
    for e in edits:
        if isinstance(e, dict):
            parts.append(e.get("new_string"))
        else:
            diags.append("rules-gate: ignored a malformed entry in edits")
    return [p for p in parts if isinstance(p, str)]


LINE_TOKEN = re.compile(r"""\\.|'[^']*'|"(?:\\.|[^"\\])*"|\$?\(\(.*?\)\)|<<<|<<(-?)[ \t]*(['"])(\w+)\2|.""")
QUOTED_OR_CHAR = re.compile(r"""\\.|'[^']*'|"(?:\\.|[^"\\])*"|.""", re.DOTALL)
BACKTICK_SPAN = re.compile(r"`(?:\\.|[^`\\])*`", re.DOTALL)


def heredoc_tag(line):
    for m in LINE_TOKEN.finditer(line):
        if m.group(3):
            return m.group(3), m.group(1) == "-"
    return None


def terminator_index(lines, start, tag):
    name, indented = tag
    for i in range(start, len(lines)):
        if (lines[i].lstrip("\t") if indented else lines[i]) == name:
            return i
    return None


def strip_heredocs(text):
    lines = text.split("\n")
    kept = []
    i = 0
    while i < len(lines):
        kept.append(lines[i])
        tag = heredoc_tag(lines[i])
        i += 1
        end = terminator_index(lines, i, tag) if tag else None
        if end is not None:
            i = end + 1
    return "\n".join(kept)


def unquote_backticks(match):
    token = match.group(0)
    if len(token) > 1 and token[0] in "'\"":
        return token[0] + BACKTICK_SPAN.sub("", token[1:-1]) + token[-1]
    return token


def normalise_bash(text):
    return QUOTED_OR_CHAR.sub(unquote_backticks, strip_heredocs(text))


def subject(payload, diags):
    tool = payload.get("tool_name", "")
    ti = payload.get("tool_input") or {}
    if tool not in ("Bash",) + FILE_TOOLS:
        return None, "", ""
    if not isinstance(ti, dict):
        diags.append("rules-gate: ignored a tool_input that is not an object")
        return None, "", ""
    if tool == "Bash":
        cmd = ti.get("command") or ""
        if not isinstance(cmd, str):
            diags.append("rules-gate: ignored a command that is not a string")
            return None, "", ""
        return "bash", cmd, ""
    path = ti.get("file_path")
    return "file", "\n".join(edit_texts(ti, diags)), path if isinstance(path, str) else ""


def path_applies(rule, file_path):
    if not rule["path"]:
        return True
    return fnmatch.fnmatch(file_path, rule["path"]) or fnmatch.fnmatch(os.path.basename(file_path), rule["path"])


def search(rule, text, diags):
    if HAS_TIMER:
        signal.setitimer(signal.ITIMER_REAL, REGEX_TIMEOUT_S)
    try:
        return rule["regex"].search(text) is not None
    except RegexTimeout:
        diags.append("rules-gate: rule %s timed out after %dms and was skipped" % (rule["name"], REGEX_TIMEOUT_S * 1000))
        return False
    finally:
        if HAS_TIMER:
            signal.setitimer(signal.ITIMER_REAL, 0)


def windows(text, diags):
    if len(text) <= MAX_INPUT_CHARS:
        return [text]
    diags.append("rules-gate: input over %d chars was truncated to its head and tail" % MAX_INPUT_CHARS)
    half = MAX_INPUT_CHARS // 2
    return [text[:half], text[-half:]]


def evaluate(rules, kind, text, file_path, diags):
    hits = []
    deadline = time.monotonic() + TOTAL_BUDGET_S
    chunks = windows(text, diags)
    if kind == "bash":
        chunks = [normalise_bash(c) for c in chunks]
    for rule in rules:
        if rule["event"] != kind or (kind == "file" and not path_applies(rule, file_path)):
            continue
        if time.monotonic() > deadline:
            diags.append("rules-gate: time budget spent, remaining rules were not run")
            break
        if any(search(rule, c, diags) for c in chunks):
            hits.append(rule)
    return hits


def render(hits, diags):
    out = {}
    if diags:
        out["systemMessage"] = "\n".join(diags)
    blocks = [h for h in hits if h["action"] == "block"]
    lines = ["rules-gate %s: %s" % (h["name"], h["message"]) for h in (blocks or hits)]
    if blocks:
        out["hookSpecificOutput"] = {
            "hookEventName": "PreToolUse",
            "permissionDecision": "deny",
            "permissionDecisionReason": "\n".join(lines),
        }
    elif hits:
        msg = "\n".join(lines)
        out["systemMessage"] = "\n".join(diags + [msg])
        out["hookSpecificOutput"] = {"hookEventName": "PreToolUse", "additionalContext": msg}
    return out


def read_payload():
    try:
        payload = json.load(sys.stdin)
    except ValueError:
        return None
    return payload if isinstance(payload, dict) else None


def main():
    payload = read_payload()
    if payload is None:
        return 0
    diags = []
    kind, text, file_path = subject(payload, diags)
    if kind is None:
        return finish([], diags)
    if HAS_TIMER:
        signal.signal(signal.SIGALRM, _on_alarm)
    else:
        diags.append("rules-gate: per-regex timeout unavailable on this platform; rules run under the total time budget only")
    rules = load_rules(sys.argv[1], diags)
    return finish(evaluate(rules, kind, text, file_path, diags), diags)


def finish(hits, diags):
    for d in diags:
        print(d, file=sys.stderr)
    out = render(hits, diags)
    if out:
        print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())

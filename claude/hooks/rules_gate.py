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


def parse_frontmatter(text):
    lines = text.split("\n")
    if not lines or lines[0].strip() != "---":
        raise ValueError("no frontmatter")
    meta = {}
    for i, line in enumerate(lines[1:], start=1):
        if line.strip() == "---":
            return meta, "\n".join(lines[i + 1:]).strip()
        key, sep, value = line.partition(":")
        if sep and key.strip() and not line.startswith((" ", "#")):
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
    if os.path.getsize(path) > MAX_RULE_BYTES:
        raise ValueError("file over %d bytes" % MAX_RULE_BYTES)
    with open(path, encoding="utf-8") as f:
        return build_rule(path, f.read())


def load_rules(rules_dir, diags):
    names = sorted(n for n in os.listdir(rules_dir) if n.endswith(".md"))
    rules = []
    for name in names[:MAX_RULES]:
        try:
            rule = read_rule(os.path.join(rules_dir, name))
        except (OSError, ValueError, re.error, UnicodeDecodeError) as e:
            diags.append("rules-gate: skipped %s: %s" % (name, e))
            continue
        if rule:
            rules.append(rule)
    if len(names) > MAX_RULES:
        diags.append("rules-gate: skipped %d rule files over the limit of %d" % (len(names) - MAX_RULES, MAX_RULES))
    return rules


def subject(payload):
    tool = payload.get("tool_name", "")
    ti = payload.get("tool_input") or {}
    if tool == "Bash":
        return "bash", ti.get("command") or "", ""
    if tool not in FILE_TOOLS:
        return None, "", ""
    parts = [ti.get("new_string"), ti.get("content")]
    parts += [e.get("new_string") for e in ti.get("edits") or []]
    text = "\n".join(p for p in parts if isinstance(p, str))
    return "file", text, ti.get("file_path") or ""


def path_applies(rule, file_path):
    if not rule["path"]:
        return True
    return fnmatch.fnmatch(file_path, rule["path"]) or fnmatch.fnmatch(os.path.basename(file_path), rule["path"])


def matches(rule, text, diags):
    signal.setitimer(signal.ITIMER_REAL, REGEX_TIMEOUT_S)
    try:
        return rule["regex"].search(text) is not None
    except RegexTimeout:
        diags.append("rules-gate: rule %s timed out after %dms and was skipped" % (rule["name"], REGEX_TIMEOUT_S * 1000))
        return False
    finally:
        signal.setitimer(signal.ITIMER_REAL, 0)


def evaluate(rules, kind, text, file_path, diags):
    hits = []
    deadline = time.monotonic() + TOTAL_BUDGET_S
    for rule in rules:
        if rule["event"] != kind or (kind == "file" and not path_applies(rule, file_path)):
            continue
        if time.monotonic() > deadline:
            diags.append("rules-gate: time budget spent, remaining rules were not run")
            break
        if matches(rule, text[:MAX_INPUT_CHARS], diags):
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
    kind, text, file_path = subject(payload)
    if kind is None:
        return 0
    signal.signal(signal.SIGALRM, _on_alarm)
    diags = []
    rules = load_rules(sys.argv[1], diags)
    hits = evaluate(rules, kind, text, file_path, diags)
    for d in diags:
        print(d, file=sys.stderr)
    out = render(hits, diags)
    if out:
        print(json.dumps(out))
    return 0


if __name__ == "__main__":
    sys.exit(main())

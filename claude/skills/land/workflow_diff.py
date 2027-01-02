#!/usr/bin/env python3
import difflib
import json
import re
import sys

import yaml

TRIGGER_KEYS = {"on", "if", "needs", "environment", "uses", "paths", "paths-ignore", "branches",
                "branches-ignore", "tags", "tags-ignore", "types", "runs-on", "continue-on-error", "tools-ref"}
REVIEW_KEYS = {"ref", "script"}
HOLD_KEYS = {"permissions", "secrets"}
SCOPE_KEYS = {"strategy", "env"}
HOLD_EVENTS = {"issue_comment", "workflow_run", "pull_request_target"}
GATE_WORDS = re.compile(r"reviewed|needs-human|review-pass|independent-review|claude-review", re.I)
USES_HOLD = re.compile(r"gate|review|merge|guard", re.I)
TOKEN_TEXT = re.compile(r"github\s*[._]?\s*token|actions_\w*token|id-token|\bsecrets\b|write-all|extraheader|\.git/config", re.I)
GITHUB_WHOLE = re.compile(r"(?<![\w.\-$'\"/])github(?!\s*\.\s*[A-Za-z_]|\w|-)", re.I)
LINE_BREAKS = re.compile("[\u2028\u2029\u0085]")
EXPR_OPEN = re.compile(r"\$\{\{")
GITHUB_WORD = re.compile(r"github", re.I)
DYNAMIC_READ = re.compile(r"matrix\.|\benv\.", re.I)
DYNAMIC = re.compile(r"\$\{\{|matrix\.|\benv\.", re.I)


class Loader(yaml.SafeLoader):
    pass


CORE_REPLACED = {"tag:yaml.org,2002:bool", "tag:yaml.org,2002:int", "tag:yaml.org,2002:float", "tag:yaml.org,2002:timestamp"}
Loader.yaml_implicit_resolvers = {
    ch: [(tag, rx) for tag, rx in rs if tag not in CORE_REPLACED]
    for ch, rs in yaml.SafeLoader.yaml_implicit_resolvers.items()
}
Loader.add_implicit_resolver("tag:yaml.org,2002:bool", re.compile(r"^(?:true|True|TRUE|false|False|FALSE)$"), list("tTfF"))
Loader.add_implicit_resolver("tag:yaml.org,2002:int", re.compile(r"^[-+]?[0-9]+$"), list("-+0123456789"))
Loader.add_implicit_resolver(
    "tag:yaml.org,2002:float", re.compile(r"^[-+]?(?:\.[0-9]+|[0-9]+(?:\.[0-9]*)?)(?:[eE][-+]?[0-9]+)?$"), list("-+0123456789.")
)
Loader.yaml_constructors = {
    tag: fn
    for tag, fn in yaml.SafeLoader.yaml_constructors.items()
    if tag in {None, "tag:yaml.org,2002:null", "tag:yaml.org,2002:str", "tag:yaml.org,2002:seq", "tag:yaml.org,2002:map"}
}
Loader.add_constructor("tag:yaml.org,2002:bool", lambda loader, node: loader.construct_scalar(node) in ("true", "True", "TRUE"))
Loader.add_constructor("tag:yaml.org,2002:int", lambda loader, node: int(loader.construct_scalar(node)))
Loader.add_constructor("tag:yaml.org,2002:float", lambda loader, node: float(loader.construct_scalar(node)))


def construct_mapping(loader, node, deep=False):
    seen = set()
    for key_node, _ in node.value:
        if key_node.tag == "tag:yaml.org,2002:merge":
            raise ValueError("merge key")
        key = loader.construct_object(key_node, deep=True)
        if key in seen:
            raise ValueError("duplicate key %r" % (key,))
        seen.add(key)
    return yaml.SafeLoader.construct_mapping(loader, node, deep)


Loader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, construct_mapping)


def load(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if LINE_BREAKS.search(text):
        raise ValueError("YAML 1.1 line break")
    tree = yaml.load(text, Loader=Loader)
    if not isinstance(tree, dict):
        raise ValueError("%s is not a mapping" % path)
    return tree


def leaves(chain, value):
    if isinstance(value, dict):
        if not value:
            yield chain, None
        for k, v in value.items():
            yield from leaves(chain + [str(k)], v)
    elif isinstance(value, list):
        if not value:
            yield chain, None
        for v in value:
            yield from leaves(chain, v)
    else:
        yield chain, value


def changes(chain, old, new):
    if old == new:
        return
    if isinstance(old, dict) and isinstance(new, dict):
        for k in list(old) + [k for k in new if k not in old]:
            if k not in new or k not in old:
                yield (chain + [str(k)], old.get(k), new.get(k), True)
            else:
                yield from changes(chain + [str(k)], old[k], new[k])
    elif isinstance(old, list) and isinstance(new, list):
        a = [json.dumps(x, sort_keys=True, default=str) for x in old]
        b = [json.dumps(x, sort_keys=True, default=str) for x in new]
        for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
            if op == "equal":
                continue
            if op == "replace" and i2 - i1 == j2 - j1:
                for x, y in zip(old[i1:i2], new[j1:j2]):
                    yield from changes(chain, x, y)
                continue
            for x in old[i1:i2]:
                yield (chain, x, None, True)
            for y in new[j1:j2]:
                yield (chain, None, y, True)
    else:
        yield (chain, old, new, False)


def judge(chain, old, new, structural, review_ctx):
    veto, hold = set(), set()
    pairs = list(leaves(chain, old)) + list(leaves(chain, new))
    if len(chain) == 2 and chain[0] == "jobs" and structural:
        veto.add("job added or removed")
    if len(chain) == 3 and chain[0] == "jobs" and chain[2] == "name":
        veto.add("job name")
    for path, value in pairs:
        keys = set(path)
        for k in keys & (TRIGGER_KEYS | SCOPE_KEYS):
            veto.add("under " + k + ":")
        if review_ctx:
            for k in keys & REVIEW_KEYS:
                veto.add("under " + k + ":")
        for k in keys & HOLD_KEYS:
            hold.add("under " + k + ":")
        if "workflow_call" in keys and "inputs" in keys:
            hold.add("reusable workflow inputs")
        if path and path[0] == "on":
            names = set(path[1:]) | ({value} if isinstance(value, str) else set())
            for e in names & HOLD_EVENTS:
                hold.add("trigger " + e)
        if not isinstance(value, str):
            continue
        if GATE_WORDS.search(value):
            veto.add("review gate name")
        if TOKEN_TEXT.search(value):
            hold.add("token or secrets")
        if (EXPR_OPEN.search(value) and GITHUB_WORD.search(value)) or (path and path[-1] == "if" and GITHUB_WHOLE.search(value)):
            hold.add("github context")
        if path and path[-1] == "uses":
            if USES_HOLD.search(value) or value.startswith("./") or "/./" in value:
                hold.add("gate, review, merge or guard action, or a local action")
        if keys & TRIGGER_KEYS and DYNAMIC.search(value):
            hold.add("expression, matrix or env value in a gate key")
    for k in chain:
        if TOKEN_TEXT.search(k):
            hold.add("token or secrets")
        if GATE_WORDS.search(k):
            veto.add("review gate name")
    return veto, hold


def gated_withs(tree):
    found = []
    if isinstance(tree, dict):
        uses = tree.get("uses")
        if isinstance(uses, str) and (USES_HOLD.search(uses) or uses.startswith("./") or "/./" in uses):
            found.append(json.dumps([uses, tree.get("with")], sort_keys=True, default=str))
        for v in tree.values():
            found += gated_withs(v)
    elif isinstance(tree, list):
        for v in tree:
            found += gated_withs(v)
    return sorted(found)


def reads_dynamic(tree):
    for path, value in leaves([], tree):
        if isinstance(value, str) and set(path) & TRIGGER_KEYS and "on" not in path[:1] and DYNAMIC_READ.search(value):
            return True
    return False


ACTION_NAME = re.compile(r"^[A-Za-z0-9_.-]+/[A-Za-z0-9_.-]+(/[A-Za-z0-9_.-]+)*$")
ACTION_REF = re.compile(r"^[A-Za-z0-9_.+/-]+$")


def action_bump(old, new):
    if not isinstance(old, str) or not isinstance(new, str):
        return False
    old_name, old_at, old_ref = old.partition("@")
    new_name, new_at, new_ref = new.partition("@")
    if not old_at or not new_at or old_name != new_name or old_ref == new_ref:
        return False
    if not ACTION_NAME.match(new_name) or {".", ".."} & set(new_name.split("/")):
        return False
    if USES_HOLD.search(new_name) or GATE_WORDS.search(new_name):
        return False
    return bool(ACTION_REF.match(old_ref) and ACTION_REF.match(new_ref))


def bump_only(old, new, step=False):
    if isinstance(old, dict) and isinstance(new, dict):
        if set(old) != set(new):
            return False
        for k in old:
            if k == "steps" and isinstance(old[k], list) and isinstance(new[k], list):
                same = len(old[k]) == len(new[k]) and all(bump_only(x, y, True) for x, y in zip(old[k], new[k]))
            elif step and k == "uses" and old[k] != new[k]:
                same = action_bump(old[k], new[k])
            else:
                same = bump_only(old[k], new[k], False)
            if not same:
                return False
        return True
    if isinstance(old, list) and isinstance(new, list):
        return len(old) == len(new) and all(bump_only(x, y, False) for x, y in zip(old, new))
    return type(old) is type(new) and old == new


def main_bump():
    try:
        base, head = load(sys.argv[2]), load(sys.argv[3])
    except Exception:
        return 2
    return 0 if bump_only(base, head) else 1


def main():
    if sys.argv[1:] == ["--check"]:
        return 0
    if sys.argv[1:2] == ["--bump"] and len(sys.argv) == 4:
        return main_bump()
    base, head = load(sys.argv[1]), load(sys.argv[2])
    review_ctx = "review" in json.dumps([base, head], default=str).lower() or "review" in (sys.argv[3] if len(sys.argv) > 3 else sys.argv[2]).lower()
    veto, hold = set(), set()
    scope_changed = False
    for chain, old, new, structural in changes([], base, head):
        v, h = judge(chain, old, new, structural, review_ctx)
        veto |= v
        hold |= h
        scope_changed = scope_changed or bool(set(chain) & SCOPE_KEYS)
    if gated_withs(base) != gated_withs(head):
        hold.add("inputs of a gate or local action")
    if scope_changed and (reads_dynamic(base) or reads_dynamic(head)):
        hold.add("a gate key reads matrix or env that changed")
    if hold:
        print("hold\t" + ", ".join(sorted(hold)))
    if veto:
        print("veto\t" + ", ".join(sorted(veto)))
    return 0


if __name__ == "__main__":
    sys.exit(main())

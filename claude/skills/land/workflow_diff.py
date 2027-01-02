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
TOKEN_TEXT = re.compile(r"github\s*[._]?\s*token|actions_\w*token|gh_token|id-token|\bsecrets\b|write-all|extraheader|\.git/config", re.I)
GITHUB_WHOLE = re.compile(r"(?<![\w.\-$'\"/])github(?!\s*\.\s*[A-Za-z_]|\w|-)", re.I)
LINE_BREAKS = re.compile("[\u2028\u2029\u0085]")
EXPR_OPEN = re.compile(r"\$\{\{")
GITHUB_WORD = re.compile(r"github", re.I)
DYNAMIC_READ = re.compile(r"matrix\.|\benv\.", re.I)
ENV_GATED_USES = re.compile(r"claude|anthropic|gitleaks|sandbox|egress|firewall|allowlist|allow-list", re.I)
UNSAFE_ENV = re.compile(r"skip|disable|bypass|ignore|no_verify|force|actions_allow_unsecure_commands", re.I)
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


STEP_LISTS = (["runs", "steps"],)


def is_steps_chain(chain):
    return chain in STEP_LISTS or (len(chain) == 3 and chain[0] == "jobs" and chain[2] == "steps")


def changes(chain, old, new, step=None):
    if old == new:
        return
    if isinstance(old, dict) and isinstance(new, dict):
        for k in list(old) + [k for k in new if k not in old]:
            if k not in new or k not in old:
                yield (chain + [str(k)], old.get(k), new.get(k), True, step)
            else:
                yield from changes(chain + [str(k)], old[k], new[k], step)
    elif isinstance(old, list) and isinstance(new, list):
        a = [json.dumps(x, sort_keys=True, default=str) for x in old]
        b = [json.dumps(x, sort_keys=True, default=str) for x in new]
        for op, i1, i2, j1, j2 in difflib.SequenceMatcher(None, a, b, autojunk=False).get_opcodes():
            if op == "equal":
                continue
            if op == "replace" and i2 - i1 == j2 - j1:
                for x, y in zip(old[i1:i2], new[j1:j2]):
                    pair = (x, y, len(chain)) if is_steps_chain(chain) and isinstance(x, dict) and isinstance(y, dict) else step
                    yield from changes(chain, x, y, pair)
                continue
            for x in old[i1:i2]:
                yield (chain, x, None, True, step)
            for y in new[j1:j2]:
                yield (chain, None, y, True, step)
    else:
        yield (chain, old, new, False, step)


def gated_uses(value):
    return isinstance(value, str) and bool(
        USES_HOLD.search(value) or ENV_GATED_USES.search(value) or value.startswith("./") or "/./" in value
    )


def step_env_exempt(chain, step):
    if step is None or len(chain) <= step[2] or chain[step[2]] != "env":
        return False
    old, new, _ = step
    if not all(isinstance(x.get("env", {}), dict) for x in (old, new)):
        return False
    return not gated_uses(old.get("uses")) and not gated_uses(new.get("uses"))


def judge(chain, old, new, structural, review_ctx, step=None):
    veto, hold = set(), set()
    env_exempt = step_env_exempt(chain, step)
    pairs = list(leaves(chain, old)) + list(leaves(chain, new))
    if len(chain) == 2 and chain[0] == "jobs" and structural:
        veto.add("job added or removed")
    if len(chain) == 3 and chain[0] == "jobs" and chain[2] == "name":
        veto.add("job name")
    for path, value in pairs:
        keys = set(path)
        for k in keys & (TRIGGER_KEYS | SCOPE_KEYS):
            if k == "env" and env_exempt:
                continue
            veto.add("under " + k + ":")
        if env_exempt and any(UNSAFE_ENV.search(str(n)) or str(n).upper() == "CONTINUE_ON_ERROR" for n in path[step[2] + 1:]):
            veto.add("under env: a skip, disable, bypass, ignore, no-verify or force key")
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
    for k in chain + [n for path, _ in pairs for n in path[len(chain):]]:
        if TOKEN_TEXT.search(str(k)):
            hold.add("token or secrets")
    for k in chain:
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


def main():
    if sys.argv[1:] == ["--check"]:
        return 0
    base, head = load(sys.argv[1]), load(sys.argv[2])
    review_ctx = "review" in json.dumps([base, head], default=str).lower() or "review" in (sys.argv[3] if len(sys.argv) > 3 else sys.argv[2]).lower()
    veto, hold = set(), set()
    scope_changed = False
    for chain, old, new, structural, step in changes([], base, head):
        v, h = judge(chain, old, new, structural, review_ctx, step)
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

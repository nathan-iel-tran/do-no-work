#!/usr/bin/env python3
import re
import sys

import yaml

import workflow_diff

TIMING = {"interval", "start_period", "start_interval", "timeout", "retries"}
DURATION = re.compile(r"^(?:\d+(?:\.\d+)?(?:ns|us|ms|s|m|h))+$")


class Loader(workflow_diff.Loader):
    pass


def check_keys(loader, node):
    seen = set()
    merges = 0
    for key_node, value_node in node.value:
        if key_node.tag == "tag:yaml.org,2002:merge":
            merges += 1
            if merges > 1:
                raise ValueError("duplicate merge key")
            check_merged(loader, value_node)
            continue
        key = loader.construct_object(key_node, deep=True)
        if key in seen:
            raise ValueError("duplicate key %r" % (key,))
        seen.add(key)


def check_merged(loader, value_node):
    items = value_node.value if isinstance(value_node, yaml.SequenceNode) else [value_node]
    for item in items:
        if isinstance(item, yaml.MappingNode):
            check_keys(loader, item)


def construct_mapping(loader, node, deep=False):
    check_keys(loader, node)
    return yaml.SafeLoader.construct_mapping(loader, node, deep)


Loader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, construct_mapping)


def typed(value):
    if isinstance(value, dict):
        return {(type(k).__name__, str(k)): typed(v) for k, v in value.items()}
    if isinstance(value, list):
        return [typed(v) for v in value]
    return (type(value).__name__, value)


def load(path):
    with open(path, encoding="utf-8") as f:
        text = f.read()
    if workflow_diff.LINE_BREAKS.search(text):
        raise ValueError("YAML 1.1 line break")
    tree = yaml.load(text, Loader=Loader)
    if not isinstance(tree, dict):
        raise ValueError("%s is not a mapping" % path)
    return typed(tree)


def timing_place(path):
    if path[-1] not in TIMING:
        return False
    if len(path) == 4 and path[0] == "services" and path[2] == "healthcheck":
        return True
    if not path[0].startswith("x-"):
        return False
    return len(path) == 2 or (len(path) == 3 and path[1] == "healthcheck")


def timing_value(key, leaf):
    if not isinstance(leaf, tuple):
        return False
    kind, value = leaf
    if kind != "int" and kind != "str":
        return False
    if key == "retries":
        return kind == "int" and value >= 0
    if kind == "int":
        return value == 0
    return bool(DURATION.fullmatch(value))


def other_changes(path, old, new):
    if old == new:
        return
    if isinstance(old, dict) and isinstance(new, dict):
        for k in list(old) + [k for k in new if k not in old]:
            sub = path + [k[1]]
            if k in old and k in new:
                yield from other_changes(sub, old[k], new[k])
            elif k[0] == "str" and timing_place(sub) and timing_value(sub[-1], old.get(k, new.get(k))):
                continue
            else:
                yield "/".join(sub)
        return
    if path and timing_place(path) and all(timing_value(path[-1], v) for v in (old, new)):
        return
    yield "/".join(path) or "(root)"


def main():
    if sys.argv[1:] == ["--check"]:
        return 0
    if len(sys.argv) != 3:
        print("usage: compose_diff.py BASE HEAD", file=sys.stderr)
        return 2
    try:
        base, head = load(sys.argv[1]), load(sys.argv[2])
    except (OSError, TypeError, ValueError, yaml.YAMLError) as e:
        print("cannot parse: %s" % e, file=sys.stderr)
        return 2
    other = list(other_changes([], base, head))
    if other:
        print("changes outside healthcheck timing: " + ", ".join(other[:5]))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

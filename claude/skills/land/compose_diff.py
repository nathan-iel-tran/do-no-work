#!/usr/bin/env python3
import re
import sys

import yaml

TIMING = {"interval", "start_period", "start_interval", "timeout", "retries"}
DURATION = re.compile(r"^(?:\d+(?:\.\d+)?(?:ns|us|ms|s|m|h))+$")


class Loader(yaml.SafeLoader):
    pass


def construct_mapping(loader, node, deep=False):
    seen = set()
    merges = 0
    for key_node, _ in node.value:
        if key_node.tag == "tag:yaml.org,2002:merge":
            merges += 1
            if merges > 1:
                raise ValueError("duplicate merge key")
            continue
        key = loader.construct_object(key_node, deep=True)
        if key in seen:
            raise ValueError("duplicate key %r" % (key,))
        seen.add(key)
    return yaml.SafeLoader.construct_mapping(loader, node, deep)


Loader.add_constructor(yaml.resolver.BaseResolver.DEFAULT_MAPPING_TAG, construct_mapping)


def load(path):
    with open(path, encoding="utf-8") as f:
        tree = yaml.load(f.read(), Loader=Loader)
    if not isinstance(tree, dict):
        raise ValueError("%s is not a mapping" % path)
    return tree


def timing_place(path):
    if path[-1] not in TIMING:
        return False
    if len(path) == 4 and path[0] == "services" and path[2] == "healthcheck":
        return True
    if not path[0].startswith("x-"):
        return False
    return len(path) == 2 or (len(path) == 3 and path[1] == "healthcheck")


def timing_value(key, value):
    if isinstance(value, bool):
        return False
    if key == "retries":
        return isinstance(value, int) and value >= 0
    if isinstance(value, int):
        return value == 0
    return isinstance(value, str) and bool(DURATION.match(value))


def other_changes(path, old, new):
    if old == new:
        return
    if isinstance(old, dict) and isinstance(new, dict):
        for k in list(old) + [k for k in new if k not in old]:
            sub = path + [str(k)]
            if k in old and k in new:
                yield from other_changes(sub, old[k], new[k])
            elif timing_place(sub) and timing_value(sub[-1], old.get(k, new.get(k))):
                continue
            else:
                yield "/".join(sub)
        return
    if path and timing_place(path) and all(
        timing_value(path[-1], v) for v in (old, new)
    ):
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
    except (OSError, ValueError, yaml.YAMLError) as e:
        print("cannot parse: %s" % e, file=sys.stderr)
        return 2
    other = list(other_changes([], base, head))
    if other:
        print("changes outside healthcheck timing: " + ", ".join(other[:5]))
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main())

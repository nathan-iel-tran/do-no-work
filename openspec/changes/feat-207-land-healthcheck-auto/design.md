## Context
`*runner*compose*` files are hold by name. The owner wants a PR that changes only healthcheck timing (the-factory #278) to be auto, without weakening the hold for anything else in a runner compose file, which can carry `privileged`, host mounts and the runner image.

## Decision: a text diff, not parsed YAML
An earlier design parsed both versions and compared trees. Each review round found another pair of spellings that the Python parser calls equal (or as strings) while Docker Compose's Go YAML library reads them as different values (`0443`, `0x10`, `.inf`, timestamps, `1_000`). Matching a second YAML implementation exactly is not realistic.

`compose_diff.py` therefore compares lines (`difflib`). Every changed line, on either side, must be exactly `<spaces><key>: <value>`:
- key `interval`, `start_period`, `start_interval` or `timeout`, value ASCII `<digits><unit>` groups (`ns|us|ms|s|m|h`), no leading zero except a lone `0`, at most nine digits a group;
- key `retries`, value one to three ASCII digits, no leading zero;
- no quote, no comment, no trailing space, no tab.

Anything else that differs makes the file hold, so parser disagreement cannot matter: the only text that changes is a plain number with a unit, which both parsers read as the same string.

## Where the changed line sits
The parent chain is found by indentation (nearest less-indented non-blank, non-comment line above): `services:` / service name / `healthcheck:`, or a top-level `x-*` line, or that line and its `healthcheck:` child. The changed line must sit at the indentation of the first child of that parent. Every line of the parent's mapping must be a simple key line (plain, single-line quoted or single-line flow-sequence value, or an empty key with single-line `- ` items directly under it), in both versions. This rules out a timing line wedged into a multi-line flow sequence, a block scalar or a multi-line quoted scalar of the healthcheck. The changed lines of one hunk must share one parent.

An anchor on the parent (`&name`) may be referenced only as `healthcheck: *name`; `<<: *name` or `labels: *name` would carry the timing keys somewhere else, so it is hold.

## Fail-closed list
Tabs, carriage returns, a BOM, other control characters, Unicode line breaks, a non-UTF-8 file, a document marker, a failed fetch, a missing merge base, a missing `python3`, and a path that is not a regular file at both refs (the git trees API, because the contents API follows symlinks). No YAML parser is used on this path, so PyYAML is not needed for it.

## Residual risk
A file that already holds a multi-line quoted scalar with lines that look like a `healthcheck:` mapping could be read differently than the indentation walk assumes. Such a file is unusual; the changed line would still have to be a plain timing line.

## Trade-off
A comment-only change or a key reorder is hold. That costs an owner yes and is accepted for the simpler rule.

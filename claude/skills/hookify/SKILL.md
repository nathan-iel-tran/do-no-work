---
name: hookify
description: Turn a correction from this conversation into an enforced rule file in claude/rules.d plus a failing-first test case. Use for /hookify or "make that a rule".
argument-hint: "[what to enforce]"
disable-model-invocation: true
---

# hookify

One correction becomes one markdown file in `claude/rules.d/` of the do-no-work checkout (`rules-gate` reads it from `~/.claude/rules.d/` once installed), plus a test case that fails on the real past instance. No new shell script.

## Steps

1. Find the correction. Use `$ARGUMENTS` if given, else the last thing the user corrected. Quote the exact command or edit that went wrong (the real past instance).
2. Check it is not already guarded: `grep -rn` the key words in `claude/hooks/` and `claude/rules.d/`. If a guard exists and missed it, fix that guard instead.
3. Pick the event and action.
   - `bash`: matches the Bash command. `file`: matches the new content of Edit, Write and MultiEdit; add `path` (a glob such as `*.sh`) to narrow it.
   - `block` when the command is always wrong or hangs. `warn` (default) when it is usually wrong but sometimes right.
   - `prompt` and `stop` events are not supported yet; say so and stop.
4. Write `claude/rules.d/<action>-<what>.md`:

```
---
name: block-pass-noninteractive
event: bash
pattern: (?:^|[;&|(]|\$\()\s*pass\s+(?:personal/|show\b)
action: block
message: One sentence that says what to do instead.
---

Optional body: the past instance, in one line.
```

   - `pattern` is a Python regex, written bare (no quotes, no escaping beyond regex). Anchor a command start with `(?:^|[;&|(]|\$\()\s*` so the same words in a commit message do not match. Max 512 characters.
   - The message is what Claude reads. Make it an instruction, not a complaint.
5. Add the test to `tests/rules_gate_test.sh` under "seed rules", before trusting the rule:
   - one `expect` for the real past instance (want `deny` or `warn`),
   - one or two near misses (want `none`): the same words in a commit message, a safe sibling command.
6. Run `bash tests/rules_gate_test.sh`. The new instance case must pass and a near miss must not fire. If the near miss fires, tighten the pattern.
7. Update the rule table in `docs/hooks.md` (`rules-gate` section) and add a `changelog.d` fragment if this ships in a PR.
8. Report the file path, the one-line pattern, and the test line.

## Rules

- Never weaken an existing rule to make a test pass.
- Never put credentials or personal data in a rule file; this repo is public.
- A rule that blocks something a person legitimately runs is a guard bug: prefer `warn` until the pattern is tight.

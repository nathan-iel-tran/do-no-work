## 1. Tiers
- [x] 1.1 Tests first: classify table, tier line, detector triggers, card parse and scope, timers, hold yes, routing-only failure
- [x] 1.2 `land.sh`: tier_of, detector, card and reply parsing, review evidence from the status, VETO-WAIT and HOLD-WAIT, `approvers` policy key
- [x] 1.3 Update the cases of `tests/land_test.sh` that assumed the allowlist
- [x] 1.4 Redesign after PR #252: hold beats veto, detector reads tools-ref, ref, script, permission levels and secrets, no `LAND_NOW`, `gh` errors fail the run, no default approver, PR state before the card
- [x] 1.5 `policy-merge.jq` accepts `approvers`

- [x] 1.6 Redesign after the second review: intent cards only from the PR author, the gh user or an approver, a veto survives a card edit, an empty gh login fails, an unreadable workflow patch is hold, `uses:` lines and trigger keys under `on:` are read, `github.token` and `GITHUB_TOKEN` are hold, only top-level workflow files skip the hold names
- [x] 1.7 Fail closed on what the detector cannot classify: `github` context leaks and any `token` are hold, a changed line is judged by its owning key (hunk, then base file, else hold), anchors, aliases and expressions in gate keys are hold, requirements filed under ADDED

## 2. Docs
- [x] 2.1 `claude/skills/land/SKILL.md`, `docs/skills.md`, `docs/config.md`
- [x] 2.2 `changelog.d/feat-183.md`
- [x] 1.8 Redesign after the fourth review: the detector compares the PyYAML trees of the merge base and the head instead of classifying diff lines; a missing parser, a fetch or parse failure and an added or removed workflow are hold; `dnw-doctor` and the install docs name PyYAML

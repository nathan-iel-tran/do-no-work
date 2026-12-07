## Why
Research in this setup is one background web agent inside `autobuild`, tuned for choosing features. A port, migration or non-trivial feature in any project needs more: existing behaviour mined into testable scenarios, real runs captured as fixtures, the target's conventions, and cited external research, all landing as a validated OpenSpec change. Pattern adapted from ECC (`affaan-m/ECC`, MIT): `spec-miner`, `prp-plan` explore, `deep-research`, `search-first`.

## What Changes
- New skill `research`: intake and ambiguity gate, source inventory, behaviour mining into Requirement/Invariant blocks with WHEN/THEN scenarios, fixtures from real runs, target exploration, cited external research, then an OpenSpec change validated with `--strict`.
- Works with no source too (new features): scenarios come from acceptance criteria and research. Generic across stacks; markdown only, no scripts.

## Impact
- New spec: `research-skill`.
- Files: `claude/skills/research/`, `docs/skills.md`, `docs/REFERENCE.md`, `README.md`, `changelog.d/feat-35.md`.
- Installed by both installers through the existing `claude/skills/<name>/` rule; no installer change.

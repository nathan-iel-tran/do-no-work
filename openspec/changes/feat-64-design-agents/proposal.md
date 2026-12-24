## Why
Code reviewers do not own how a UI looks or works, and the only design card, `designer`, is headless: it needs a run directory, a fenced `issue.md` and a `result.json`, so nobody can use it in a normal session. The owner approved two interactive design agents on 24 Dec 2026.

The first cards would still repeat the failures that cost the most rework: a direction built before the owner chose (one site's hero went through 7 directions), a build that drifted from the approved mockup, UI shipped without a look in a browser (at least 21 fix PRs within 48 hours of 6 UI feature PRs), and taste said once, not written, and said again. The owner's design-agent workflow (Part 1) turns those into card text: size the job, options before a direction build, a written taste log, a review loop capped at two rounds.

## What Changes
- **`ui-designer`** (`claude/agents/ui-designer.md`): builds or changes UI in an interactive session. Names the job's size first (tweak, feature or direction). A direction edits nothing: it returns 2-3 standalone mockups and one `options.png` at 390px and 1440px, then waits for the owner's pick, which goes to `design/refs/` and `DESIGN.md` `## Decisions`. Builds follow the repo's design files with one fix batch and one confirm round at 390x844 then 1440x900, compared with the approved reference. A direction build ends with `build-vs-ref.png` and "needs owner look".
- **`design-reviewer`** (`claude/agents/design-reviewer.md`): walks real tasks on the running page with fresh eyes and never edits the project. One reviewer for UX and UI. Reads `## Decisions` first, compares with the reference, gives each defect an ID and ends with `VERDICT: PASS` or `VERDICT: BLOCK`. A re-review checks only the listed findings, with no third round.
- **Owner decisions (24 Dec 2026):** a direction-size build waits for the owner's look before merge (the main session holds it; features and tweaks merge on REVIEWED + green without asking), and a broken line in `DESIGN.md` `## Decisions` is a medium defect and blocks, while unwritten taste never blocks.
- **One copy of the design rules**: the shared design rules stay in the headless `designer.md`, which does not change. `ui-designer.md` carries the same text and a test fails when they differ.
- **Third-party skills** from [MengTo/Skills](https://github.com/MengTo/Skills) (MIT), used when installed: `no-ai-design-slop` as the designer's quality gate and `audit-ai-design-slop` as the reviewer's removal checklist, loaded by size. They are not copied here; `docs/team.md` gives the source, licence, pinned commit and install step.
- Docs (`docs/skills.md` with the stage table and loop rules, `docs/REFERENCE.md`, `README.md`, `docs/install.md`), tests in `tests/design_agents_test.sh`, `changelog.d/feat-64.md`.

## Non-goals
- No new team role, dispatcher change, hook, CI gate or label.
- No edit to the headless `designer` card or its protocol.
- No separate UX and UI reviewers.
- No third-party skill in the headless `designer`, and no installer change for these skills: the installer cannot pin a commit.
- No browser install: the agents use a browser the host already has.
- Part 2 of the workflow (the autobuild skill and the owner's global instructions) is a separate change after the cards have run on a real job.

## Impact
- No guard hook, deny rule or `dnw-apply` alert file changes. The cards grant no tool a normal session lacks. `design-reviewer` has no Edit or Write but does have Bash, so "never edits" is an instruction to it, not an enforced limit; the card and the docs say so.
- Already-installed machines need only `dnw-apply`: both installers place every `claude/agents/*.md`.
- New capability spec `design-agents`.

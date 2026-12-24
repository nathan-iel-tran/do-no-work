## How the interactive designer relates to the headless one
A separate card, `ui-designer`. The headless `designer.md` stays byte for byte as it is.

- **Not a mode of `designer.md`.** Its safety rests on having one protocol: the prompt names a fence and a run directory, the issue is untrusted, a missing browser ends the run `blocked`. A branch for "a person is here" would be text an issue could try to argue itself into.
- **Not a shared reference file or skill.** A card cannot include a file, so the headless card would depend on a second installed piece at run time, and a missing one would drop its design rules without an error.
- **Shared lines, checked.** Section `## 2b. Design rules` in `designer.md` is the source: items 1-4 (project files first, `impeccable` as the one taste skill, motion skills, sites always animate) and the two bullets of item 5 (390px first with before screenshots; one fix batch, one confirm round, no further loop), the last one up to "Do not loop further". `ui-designer.md` holds the same text and `tests/design_agents_test.sh` compares it, so a change to one card alone fails CI. The rest of the section is the headless protocol (`blocked`, PR body, screenshot files). Everything the workflow adds sits outside those lines.

What differs stays in one card only. The owner's private `~/Github/personal-kb/reference/design-language.md` is a fallback in the two interactive cards and not in the headless one: that run reads text anyone can write and opens public PRs, so it is not pointed at private notes. The path is already named in `claude/CLAUDE.md.example`; the file's contents never enter this repo.

## Names and descriptions
The Agent tool picks by name and description. `ui-designer` starts "Use to design, build or change a UI", `design-reviewer` starts "Use to review a running page" and says it is not for code or design documents (`design.md` is a common file here). Each names the other for the opposite job. `designer` already says "Started by team-dispatch, not for interactive use".

## Tools
| Card | Tools | Why |
|---|---|---|
| `ui-designer` | Read, Edit, Write, Glob, Grep, Bash, Skill, `mcp__chrome-devtools` | Same as the headless card |
| `design-reviewer` | Read, Glob, Grep, Bash, Skill, `mcp__chrome-devtools` | No Edit or Write |

The reviewer needs Bash. It starts the page, and many sessions have no browser MCP tools (the server is not configured, or the host only enables it in some repos), so it must be able to drive an installed headless browser from a script. Bash can write files, so the no-edit rule is an instruction. Scripts and screenshots go to a new `mktemp -d` directory, and the reviewer compares `git status --porcelain` and `git diff HEAD` before and after. That catches most accidental changes, not ignored files. `impeccable` saves reports into the project by default, so the card allows only its read-only critique with no snapshot. A Bash allowlist hook like the chief's would enforce more, but hooks are out of scope.

Walking a real task on a live site could send or delete something real. The reviewer stops before such a step unless the page runs on local or fixture data, and lists the step as not checked.

Both cards use the `sonnet` alias, like the other cards. Neither has `memory`: the reviewer is meant to have fresh eyes.

## Size first
Most rework came from treating a direction as a feature (one site's hero went through 7 directions, and two PRs the day after launch fixed a build that had drifted from the approved mockup). The designer says the size in its first line and the size decides which stages run.

| Stage | Tweak | Feature | Direction |
|---|---|---|---|
| Read `## Decisions`, then refs | yes | yes | yes |
| 2-3 mockups, one `options.png`, owner picks, pick recorded | no | no | yes |
| Build, one fix batch, one confirm round | yes | yes | yes |
| `design-reviewer` on the running page, two rounds at most | no | yes | yes |
| Owner looks at `build-vs-ref.png` | no | no | yes |

A direction is never built before the owner picks. The owner is asked on a direction only, twice: the pick and one look at the build beside the reference. Everything else is shown, not asked. If the owner rejects every option the designer asks one question ("which is closest and what is wrong with it") instead of drawing a longer list.

## Owner look on a direction (decision of 24 Dec 2026)
A direction-size build waits for the owner's look before merge. The designer makes `build-vs-ref.png` (build beside the approved reference at 390x844 and 1440x900) and ends its report with "needs owner look". The main session holds the merge until the owner says yes; a no becomes a correction plus a `## Decisions` line. Features and tweaks merge on REVIEWED + green without asking. The hold is a docs rule for the main session, not a hook, label or CI gate: nothing in the dispatcher, hooks or workflows changes. The card text is the only enforcement point, and the card test fails if `build-vs-ref.png` or "needs owner look" is dropped.

## Taste log
Taste is written once, in the repo's `DESIGN.md` under `## Decisions`, as dated one-line rules in the owner's words, newest first. The designer reads it before anything else and adds a line only from what the owner said or picked, when it binds the next job too. A one-off nudge is not a rule, except that the owner's no at a direction look always gets its line. A tweak never creates a missing `DESIGN.md`; a feature or direction creates it with `impeccable document`. Cross-project rules are flagged in the report ("cross-project") for the main session to move to the owner's private design language file; that file's contents never enter this repo.

## Third-party skills
`impeccable` stays the one taste skill. `no-ai-design-slop` is a gate the designer runs its result through, and `audit-ai-design-slop` is a list the reviewer checks for things to remove; neither chooses a look. For one specific technique the designer may open one matching `SKILL.md` from the pinned library at `~/.local/share/skill-library/mengto-skills/agent-skills/`. Skills load by size so nothing is loaded in case: a tweak loads `impeccable` only, a feature adds the slop gates, motion skills load only when the change adds or alters motion, and the reviewer adds its audit skill for a feature, `impeccable`'s read-only critique for a direction and `review-animations` when motion changed.

- The order of authority is the repo's design files (a `## Decisions` line first), then the card, then the skill. Library text is reference, and a script in it is read before it is run.
- Both skills ask for reduced-motion support. The owner's rule wins: sites always animate.
- The audit skill has its own output table and P0-P3 scale. The reviewer's format and `VERDICT` line win.
- A skill that is missing never stops a run: the card says to name it as missing and go on.
- They are installed by hand from a pinned commit. `skills-upstream.txt` always takes the latest version, so they do not go there.

## Verdict
BLOCK means at least one real usability or accessibility defect (a person is stopped, misled, or cannot read or reach something), a broken written design rule, drift from the approved reference, or a page that could not be reviewed.

- **A broken `## Decisions` line blocks (decision of 24 Dec 2026).** Once the owner has written a rule down it is no longer taste, and blocking on it is what stops the owner saying it twice (reduced-motion opt-outs were added and removed 5+ times, and a hover rule had to be said twice). The reviewer reports it as a medium defect and cites the line.
- **Unwritten taste never blocks.** A preference no project file states is a taste note, at most 3, and the designer may ignore it.
- **Reference drift.** A behaviour or structure the approved reference has and the build lacks, which no `## Decisions` line explains, is a medium defect. One shipped build lost the approved mockup's hover parallax and needed a fix PR the next day.
- A page that could not be opened in a browser was not reviewed, so that also ends BLOCK, with `not reviewed` as the reason: a PASS nobody earned is worse.

## Loop
Round 1: the reviewer gets the size, the changed views, the reference and how to start the page, and reviews what changed plus one task that crosses it. On BLOCK the same designer gets the findings word for word and either fixes each or disputes it by citing a `DESIGN.md` line or the reference. Round 2: the same reviewer re-checks only those findings and what the fix touched, and may add a new finding only if it is high; where the designer cites a file the file wins and the finding is withdrawn. Still BLOCK means stop: each remaining finding is marked "defect" or "owner decision", an unfixed defect is reported with the PR held, and a dispute goes to the owner as two screenshots and one question whose answer becomes a `## Decisions` line. No third round. Who wins: a written project rule, then the approved reference, then the reviewer on anything measured, then the designer. The design verdict is evidence in the PR's `## Proof`, held to by the main session as a red check; it is not a CI gate or a label.

## Trial
The reviewer card's text runs as a fresh agent on a real page with fixture data (team-watch's page against its `design/refs/flow-line.html`) before the PR opens. The card is changed only for faults the trial shows, with at most one re-run. The designer card is tried with a direction prompt on a throwaway page in a temporary directory: it must name the size, write 2-3 mockups and `options.png`, and change no product file. Where a browser tool is unavailable the PR says so rather than faking a trial.

What the trials showed (24 Dec 2026, general-purpose agents given the card as their instructions, headless Chromium through the repo's Playwright because the session had no `chrome-devtools` tools):
- The reviewer on team-watch's page at an open PR head (fixture data, against `design/refs/flow-line.html`) ended `VERDICT: BLOCK` with 3 medium defects (a bottom sheet covering the selected job at 390px, focus stranded after Escape, a disconnected state dimmed below WCAG AA) and 3 low ones. It could not trigger live transitions from a static fixture, found `review-animations` refused by the Skill tool, and had no rule for a reference with no phone or light variant. The card now says to list an untriggerable transition under Not checked, to say so when a skill is refused, to judge a size or theme the reference lacks against the design files, and to sample a large walk and name what it skipped.
- The designer on a direction prompt named the size, wrote three standalone mockups and one `options.png`, left the throwaway repo clean, and ended an options round with "needs design-reviewer", which only fits a build. The card now ends an options round with its question for the owner and says a skill that cannot run is reported, with nothing downloaded to make it run.
- A second reviewer run on a throwaway page whose build broke a `## Decisions` line and lacked the reference's hover returned a medium defect citing the line, a medium defect for the missing hover, and BLOCK. Re-review with a dispute backed by a new Decisions line withdrew the finding and passed; with an unsupported dispute it kept the finding as "owner decision" and blocked; neither raised a new finding. The card now says a dispute citing no file withdraws nothing, defines "defect" and "owner decision", and asks for one status line per earlier ID.

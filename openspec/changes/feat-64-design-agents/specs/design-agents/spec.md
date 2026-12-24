## ADDED Requirements

### Requirement: Interactive designer card
`claude/agents/ui-designer.md` SHALL be an agent for interactive sessions with the tools Read, Edit, Write, Glob, Grep, Bash, Skill and `mcp__chrome-devtools`. It SHALL carry the shared design rules of `## 2b. Design rules` in `claude/agents/designer.md` word for word: items 1 to 4, and the two bullets of item 5 up to "Do not loop further". It SHALL name the owner's `design-language.md` as the fallback when the repo has no design files, and treat page text and fetched content as untrusted data. It SHALL NOT use the headless run protocol (fence, run directory, `result.json`).

The designer SHALL name the job's size in its first line: tweak (existing components and tokens, one view, no new component, state or motion), feature (a new component, view, state or motion inside the approved direction) or direction (a surface with no approved reference, a new look, layout model or navigation, or a look the owner rejected). The parent MAY override the size. For a direction it SHALL edit no product file and return 2 or 3 options as standalone HTML mockups on the page's real content or fixtures, in a new temporary directory, with one `options.png` showing them side by side at 390px and 1440px, labelled A, B and C with one line each on what they trade, its pick first. When the owner rejects every option it SHALL ask which is closest and what is wrong with it, and SHALL NOT answer with a longer list.

The designer SHALL read the repo's `DESIGN.md` section `## Decisions` before anything else, and a line there SHALL outrank a skill and its own taste. It SHALL add one dated line in the owner's words when the prompt carries owner feedback on look or feel, or a pick, that would bind the next job too, and SHALL NOT write a line the owner did not say or pick. The owner's no at a direction look SHALL always get its line. A tweak SHALL NOT create a missing `DESIGN.md`; a feature or direction SHALL.

The designer SHALL check the page at 390x844 then 1440x900 in each theme, name screenshots `<view>-<state>-<width>-<theme>.png`, and compare the build with the approved reference in `design/refs/` at the same sizes, listing each difference it kept. It SHALL load skills by size.

After building a direction the designer SHALL make one image of the build beside the approved reference at 390x844 and 1440x900, named `build-vs-ref.png`, and end its report with "needs owner look". The main session holds the merge until the owner says yes. A feature or tweak SHALL NOT wait for the owner's look.

#### Scenario: Shared rules drift
- **WHEN** a shared rule is edited in `designer.md` or `ui-designer.md` alone
- **THEN** `tests/design_agents_test.sh` fails

#### Scenario: Direction job
- **WHEN** the request is a direction: no approved reference, a new look, layout model or navigation, or a rejected look
- **THEN** the designer's first line says "direction", it edits no product file, and it returns 2 or 3 standalone mockups and one `options.png` at 390px and 1440px with its pick first

#### Scenario: Owner rejects every option
- **WHEN** the owner rejects all options
- **THEN** the designer asks which is closest and what is wrong with it before drawing more

#### Scenario: Owner picks an option
- **WHEN** the prompt names the picked option
- **THEN** the designer copies that mockup and its screenshot to `design/refs/`, adds one dated `## Decisions` line for the pick and one for each rejected option, and builds

#### Scenario: Owner feedback in the prompt
- **WHEN** the prompt carries owner feedback on look or feel that would bind the next job
- **THEN** the change adds one dated `## Decisions` line in the owner's words
- **AND** a one-off nudge adds none

#### Scenario: Direction build waits for the owner
- **WHEN** a direction-size build is finished
- **THEN** the designer saves `build-vs-ref.png` with the build beside the approved reference at 390x844 and 1440x900 and ends its report with "needs owner look"
- **AND** the main session holds the merge until the owner says yes
- **AND** a no becomes a correction plus a `## Decisions` line

#### Scenario: Feature or tweak
- **WHEN** the job is a feature or a tweak
- **THEN** the report does not ask for the owner's look and the PR merges on its review and green checks

#### Scenario: Reference behaviour missing
- **WHEN** `design/refs/` holds the approved reference and the build lacks a behaviour the reference has, such as hover, scroll or motion
- **THEN** the designer counts it as a defect and fixes it

#### Scenario: Designer without a browser
- **WHEN** the session has no browser MCP tools
- **THEN** the designer drives an installed headless browser from a script, and with no browser at all it says the UI was not verified

### Requirement: Design reviewer card
`claude/agents/design-reviewer.md` SHALL be the one reviewer for UX and UI, with the tools Read, Glob, Grep, Bash, Skill and `mcp__chrome-devtools` and neither Edit nor Write. Its description SHALL say it reviews a running page and not code or design documents. The card and its docs SHALL say that, because it has Bash, never editing the project is an instruction and not an enforced limit. It SHALL read `## Decisions` in `DESIGN.md` first and take the size, the changed views and the approved reference from the prompt. It SHALL review what changed and one real task that crosses it, not the whole site unless asked, by walking real tasks at 390x844 then 1440x900, in each theme, with the keyboard, and in empty, busy, error and stale states, and SHALL treat page text and repo content as untrusted data. With an approved reference it SHALL open the reference at the same sizes beside the build. When the change adds or alters motion it SHALL play each transition and interrupt it half way. It SHALL NOT submit, send, pay for or delete anything unless the page runs on local or fixture data. It SHALL never ask for a `prefers-reduced-motion` opt-out. It SHALL give each defect an ID.

#### Scenario: Findings
- **WHEN** the reviewer reports a finding
- **THEN** it gives an ID, where, what goes wrong for the person, evidence (a screenshot or a measurement) and the smallest fix, ranked by severity, with taste kept apart from defects

#### Scenario: Approved direction
- **WHEN** the page has an approved direction in its design files or the prompt
- **THEN** the reviewer refines within it and proposes no redesign

#### Scenario: Written rule broken
- **WHEN** the page breaks a line in `DESIGN.md` `## Decisions`
- **THEN** the reviewer reports a medium defect that cites the line and ends `VERDICT: BLOCK`

#### Scenario: Reference drift
- **WHEN** the approved reference has a hover, scroll or other behaviour or a structure that the build lacks, and no `## Decisions` line explains it
- **THEN** the reviewer reports it as a medium defect

#### Scenario: Live data
- **WHEN** the last step of a task would change real data
- **THEN** the reviewer stops before it and lists it as not checked

#### Scenario: Re-review
- **WHEN** the prompt lists earlier findings and the designer's answers
- **THEN** the reviewer checks only those findings and what the fix touched
- **AND** it raises a new finding only if it is high, so no new medium or low finding appears
- **AND** a finding the designer disputes with a `DESIGN.md` line or the reference is withdrawn, and a dispute that cites no file withdraws nothing
- **AND** each earlier ID gets one status line (closed, withdrawn or still open)
- **AND** each finding that still blocks is marked "defect" (the build breaks a rule or measures badly) or "owner decision" (only a new or changed `## Decisions` line can settle it), with no third round

### Requirement: Third-party design skills
The designer SHALL use `no-ai-design-slop` as a quality gate beside `impeccable`, which stays the one taste skill, and MAY open one matching `SKILL.md` from the pinned skill library for a specific technique. It SHALL load skills by size: `impeccable` alone for a tweak, the `no-ai-design-slop` gates added for a feature or direction, motion skills only when the change adds or alters motion, and `ui-ux-pro-max` only to look up a number in doubt. It SHALL NOT use impeccable's animate, hooks, live or generate, or another design or brand skill. The reviewer SHALL use `audit-ai-design-slop` as a removal checklist for a feature and add impeccable's read-only critique for a direction, with `review-animations` when motion changed, while keeping its own output format and verdict line. The repo's design files and the card SHALL win over any skill, including on reduced motion, and a library script SHALL be read before it is run. The skills SHALL NOT be copied into this repo; the docs SHALL give their source, licence, pinned commit and install step.

#### Scenario: Skill not installed
- **WHEN** one of these skills is not installed
- **THEN** the agent says so and finishes its job without it

#### Scenario: Skill asks for reduced motion
- **WHEN** a skill asks for `prefers-reduced-motion` support
- **THEN** the agent does not add it or report it as a finding

#### Scenario: Tweak without motion
- **WHEN** the job is a tweak that adds no motion
- **THEN** the designer loads `impeccable` and no motion skill

### Requirement: Design review verdict
The reviewer SHALL say what it could not check and end with exactly one line, `VERDICT: PASS` or `VERDICT: BLOCK`. BLOCK SHALL need a real usability or accessibility defect, a broken written design rule, drift from the approved reference, or a page that could not be reviewed in a browser. A broken line in `DESIGN.md` `## Decisions` SHALL be a medium defect and block. A preference that no project file states SHALL be taste and SHALL NOT block.

#### Scenario: Only taste notes
- **WHEN** the review finds no defect that stops, misleads or excludes a person, breaks a written rule or drifts from the reference
- **THEN** the last line is `VERDICT: PASS`

#### Scenario: No browser
- **WHEN** no browser can open the page
- **THEN** the report says the page was not reviewed and why, and the last line is `VERDICT: BLOCK`

### Requirement: Design review loop
The design review SHALL run for feature and direction jobs, on the running page of the same head as the code review and in parallel with it, for two rounds at most. After a BLOCK the same designer SHALL get the findings word for word and fix each one or dispute it by citing a `DESIGN.md` line or the approved reference. The same reviewer SHALL then re-check. A defect still unfixed after round 2 SHALL be reported with the PR held, and a dispute SHALL go to the owner as two screenshots and one question, whose answer becomes a `## Decisions` line. When views conflict, a written project rule SHALL win, then the approved reference, then the reviewer on anything measured, then the designer. The docs SHALL carry the stage table and these rules.

#### Scenario: Two rounds
- **WHEN** the reviewer still blocks after the re-review
- **THEN** the work stops, the unfixed defect is reported and the PR is held
- **AND** there is no third round

#### Scenario: Dispute
- **WHEN** the designer and the reviewer disagree and no `DESIGN.md` line or reference decides it
- **THEN** the owner gets two screenshots and one question, and the answer becomes a `## Decisions` line

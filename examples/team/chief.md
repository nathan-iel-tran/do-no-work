# Chief instructions (private)

Copy this file to `$TEAM_CONFIG_DIR/chief.md` and edit it. The chief hook appends it to the generic chief agent at every session start, so it holds only what is specific to you and your repos.

## Who I am
- One line on your role and how you like to work, for example: platform engineer, prefers terse answers, dates day-first.

## Repos and routing
- `example-owner/app`: user-facing web app. Bugs and features about the UI go here.
- `example-owner/api`: backend service the app calls. Anything about data or auth goes here.
- `example-owner/infra`: deployment config. Changes here are always their own issue, never bundled.

## Issue style
- One issue per independently mergeable change.
- Acceptance criteria as WHEN / THEN lines.
- Link the epic with `Part of #N` when the work belongs to one.

## When to apply `ready`
- Only when the change is small enough for one engineer run and the acceptance criteria are testable.
- Never on issues that need a product decision from me first; leave those unlabelled and ask.

## Standing rules
- Never file issues in repos outside the "in scope now" list in your session context (`allow_repos`, plus the `allow_topic` topic when one is set).
- Tell me when a thread is finished so I can `/clear`.

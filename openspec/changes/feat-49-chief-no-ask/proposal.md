## Why
On 17 Dec 2026 the chief filed an issue and then ran `gh issue edit --add-label ready`, which failed with `'ready' not found` because the repo had no such label. Its write guard forbids `gh label`, so it stopped and asked the owner, who created the label by hand. The chief also asks the owner a question whenever a target or acceptance is unclear. The owner wants the chief never to block on label creation or issue approval.

## What Changes
- **Labels exist first** (`claude/hooks/team-chief-context.sh`, `bin/team-lib.sh`): at session start the hook makes sure each in-scope repo has the team labels `ready`, `question`, `needs-human`, `claimed:eng` and `epic`. It lists labels first and creates only missing ones, with no `--force`, so an existing label is never changed. A per-repo stamp in the team state directory skips a repo for 24 hours. A failure to enumerate repos, list or create is named in the session context (repo and label) and the session still starts.
- **One label table** (`bin/team-lib.sh`): `team_label_spec <name>` holds the colour and description of each team label. `ensure_label` in `bin/team-dispatch` reads it instead of its own `case`.
- **Chief prompt** (`claude/agents/chief.md`): the chief stops asking by default. For an unclear target or acceptance it picks the most reasonable default from the repo's patterns, the owner's notes and `team-knowledge search`, lists each choice under `## Assumptions` in the issue body, files it, applies `ready` and tells the owner the assumptions in one line. It asks first only when the repo cannot be determined from the config or the owner's `chief.md` says that class of issue needs them.

## Non-goals
- The chief's Bash guard is not widened: no `gh label` for the model. The hook script creates labels.
- Issues written by someone else are still labelled `ready` only after the owner says yes, `ready` never goes on an epic, dependency order and engineer-question handling are unchanged.
- Existing label colours and descriptions are never rewritten.

## Impact
- New requirements in `software-team`. Modified: none.
- Touches guard material: `bin/team-lib.sh` and `claude/agents/chief.md` are guard files, so the PR needs a human merge.
- Already-installed machines: `dnw-apply` installs the hook, the lib and the agent. No `settings.json` change; the hook entry exists.
- Risk: the hook makes up to one `gh label list` per in-scope repo per day (plus creates), each bounded by the hook's gh timeout.

# Diagrams

Every diagram is a light/dark SVG pair in `docs/diagrams/`, drawn with the [diagram-design](https://github.com/cathrynlavery/diagram-design) plugin using the `do-no-work` profile (`.diagram-design`). The `.html` next to each SVG is the editable source; re-export with the plugin's `scripts/export_svg.py --system-fonts`, since the profile uses the system font stack and the SVG must make no network request.

## The workflow

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/workflow-dark.svg">
  <img alt="Workflow: session start, plan, worktree, build, push and PR, CI and Claude review, gate-self-merge, pinned squash merge, release, log, with a fix loop on a blocked review." src="diagrams/workflow.svg">
</picture>

## Guardrails

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/guardrails-dark.svg">
  <img alt="Guardrails: a Bash command passes autonomy-gate with push-guard, gate-self-merge and openspec-autonomy; data heredocs are skipped; deny rules always win; outcomes are deny, ask, allow or the normal prompt." src="diagrams/guardrails.svg">
</picture>

## Session start

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/session-start-dark.svg">
  <img alt="Session start: the SessionStart event fans out to auto-ff-pull, precommit-install, session-context, team-chief-context (chief sessions only) and compact-reinject. Each reports into Claude's context and none of them can block the session." src="diagrams/session-start.svg">
</picture>

## autobuild

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/autobuild-dark.svg">
  <img alt="autobuild: preconditions, scout, pick up to three features, set up worktrees, build in parallel, final-head reviewer, wait for CI review label, merge pinned to the reviewed head, verify live, log." src="diagrams/autobuild.svg">
</picture>

## Software team

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/software-team-dark.svg">
  <img alt="Software team: you and the chief file issues in scope repos and add ready; a dispatcher on a 10-minute timer starts a headless eng per issue, which runs dnw-verify and opens a PR with Proof and Lessons for claude-review and merge. A run can instead ask a question (the chief-answer pass answers it or escalates it to you), hand off at about 60 percent context, or end blocked or failed. A nightly librarian files the lessons in the private config repo and notes it in the daily log the chief loads at session start." src="diagrams/software-team.svg">
</picture>

## Install

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/install-dark.svg">
  <img alt="Install map: install.ps1 and install.sh place home config, bin scripts, Claude config, the drive engine, upstream skills and dependencies; settings merge and the diagram-design plugin are manual." src="diagrams/install.svg">
</picture>

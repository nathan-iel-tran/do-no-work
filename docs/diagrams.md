# Diagrams

Every diagram is a light/dark SVG pair in `docs/diagrams/`, drawn with the [diagram-design](https://github.com/cathrynlavery/diagram-design) plugin using the `do-no-work` profile (`.diagram-design`). The `.html` next to each SVG is the editable source; re-export with the plugin's `scripts/export_svg.py`.

## The workflow

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/workflow-dark.svg">
  <img alt="Workflow: session start, plan, worktree, build, push and PR, CI and Claude review, gate-self-merge, squash merge, release, log, with a fix loop on a blocked review." src="diagrams/workflow.svg">
</picture>

## Guardrails

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/guardrails-dark.svg">
  <img alt="Guardrails: a Bash command passes autonomy-gate with push-guard, gate-self-merge and openspec-autonomy; data heredocs are skipped; deny rules always win; outcomes are deny, ask, allow or the normal prompt." src="diagrams/guardrails.svg">
</picture>

## Session start

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/session-start-dark.svg">
  <img alt="Session start: the SessionStart event fans out to auto-ff-pull, precommit-install, session-context and compact-reinject. Each reports into Claude's context and none of them can block the session." src="diagrams/session-start.svg">
</picture>

## autobuild

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/autobuild-dark.svg">
  <img alt="autobuild: preconditions, scout, pick up to three features, set up worktrees, build in parallel, outside reviewer, wait for CI review label, merge, verify live, log." src="diagrams/autobuild.svg">
</picture>

## Install

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/install-dark.svg">
  <img alt="Install map: install.ps1 and install.sh place home config, bin scripts, Claude config, upstream skills and dependencies; settings merge and the diagram-design plugin are manual." src="diagrams/install.svg">
</picture>

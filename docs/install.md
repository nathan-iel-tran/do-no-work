# Install

How to install, what lands where, and how to keep private versions of files. [Back to the README](../README.md).

- [Install steps](#install-steps)
- [What it installs](#what-it-installs)
- [Staying up to date](#staying-up-to-date)
- [Personal overlay](#personal-overlay)

---

## Install steps

**macOS / Linux / WSL**

```bash
git clone https://github.com/nathan-iel-tran/do-no-work ~/Github/do-no-work  # public-safety: allow (public repo URL)
cd ~/Github/do-no-work && ./install.sh     # symlinks; --copy to copy, --no-deps to skip packages
```

**Windows (PowerShell)**

```powershell
git clone https://github.com/nathan-iel-tran/do-no-work $HOME\Github\do-no-work  # public-safety: allow (public repo URL)
cd $HOME\Github\do-no-work; powershell -ExecutionPolicy Bypass -File .\install.ps1
```

**Then wire the settings.** The installer never touches settings. Merge `hooks`, `permissions` and `statusLine` from [`claude/settings.example.json`](../claude/settings.example.json) into `~/.claude/settings.json` yourself.

| Platform note | Detail |
|---|---|
| Windows | Runs `install.sh --copy` through Git Bash. Claude Code on Windows runs hooks through Git Bash too, so the bash hooks work unchanged. Unless `-NoDeps`, it then runs `dnw-drive setup` through Git Bash and only warns if that fails |
| macOS | Shell config goes in both `~/.zshrc` and `~/.bash_profile` |
| Created if missing | `~/.claude/autonomy-level` (`full`; the "go less" and "go full" dial), `~/CLAUDE.md` from the template and `~/.gitconfig.local` from `GIT_NAME` and `GIT_EMAIL`. The shell rc line goes in `~/.bashrc` on Linux and WSL |
| Reruns | Identical files are left alone. Anything that differs is moved to `~/.dotfiles-backup/<timestamp>/` before it is replaced |
| Non-interactive | Set `GIT_NAME` and `GIT_EMAIL` |
| PyYAML | The [`land`](skills.md#land) workflow detector parses workflows with `python3` and PyYAML, which the installers do not add. Without it every workflow change is tier hold (the runner compose check needs only `python3`); `dnw-doctor` warns. Install with `pip3 install pyyaml`, or `python3 -m pip install --break-system-packages --no-user pyyaml` for Homebrew Python |

Flags and env for each installer: [`install.sh`](scripts.md#installsh), [`install.ps1`](scripts.md#installps1).

---

## What it installs

| Path | Installs to | What | Catalogue |
|---|---|---|---|
| `claude/hooks/` | `~/.claude/hooks/` | Guard, gate and context hooks | [hooks.md](hooks.md) |
| `claude/rules.d/` | `~/.claude/rules.d/` | One-file rules read by `rules-gate` | [hooks.md](hooks.md#rules-gate) |
| `claude/agents/` | `~/.claude/agents/` | `reviewer` read-only review subagent; `implementer` for one task with a pre-push review; `investigator` for a measured lane whose fixes go to foreground builders; `general-purpose` and `Explore`, which replace the Claude Code built-ins of those names with a smaller context (delete the file to get the built-in back); `ui-designer` and `design-reviewer` for UI work in a session; `chief`, `chief-answer`, `designer`, `eng`, `librarian`, `mechanic`, `miner`, `security` for the [software team](team.md) | [skills.md](skills.md#agents) |
| `claude/commands/` | `~/.claude/commands/` | `/log`, `/prune`, `/test`, `/review-pr`, `/deploy`, `/hc`, `/rollback` | [commands.md](commands.md) |
| `claude/skills/` | `~/.claude/skills/` | `autobuild`, `backlog`, `call`, `floor`, `hookify`, `land`, `research`, `tighten`, `wanderlog` | [skills.md](skills.md) |
| `claude/CLAUDE.md.example` | `~/CLAUDE.md` if you have none | Global instructions template | [config.md](config.md#claudemdexample) |
| `bin/` | `~/.local/bin/` | CLI scripts, plus the sourced libraries `team-lib.sh` and `team-authority.sh` (mode 644, never executed) | [scripts.md](scripts.md) |
| `drive/` | `~/.local/share/do-no-work/drive/` | The `dnw-drive` engine's source, `package.json` and lockfile; linked whole, or copied without `node_modules`. Its packages are built into a runtime outside the repo by `dnw-drive setup`. Never overlaid | [scripts.md](scripts.md#dnw-drive) |
| `guard/` | `~/.local/share/do-no-work/guard/` | The `gh` wrapper (`bin/gh`, put first on `PATH` by a line in the shell rc) and the `pre-push` guard. `./install.sh --guard-repos DIR` adds the hook shim to a repo, or to every repo directly under `DIR`; it is not done by default | [hooks.md](hooks.md#action-guard) |
| `home/` | home config | `gitconfig` (identity in `~/.gitconfig.local`), `gitignore_global`, oh-my-posh theme, `bashrc.d/dotfiles.sh` (brew, PATH, prompt, `pass`-backed secrets) | [config.md](config.md#other-files) |
| `skills-upstream.txt` | `npx skills add -g` | Third-party skills from their own repos, plus a commented list of recommended plugins | [config.md](config.md#skills-upstreamtxt) |

<picture>
  <source media="(prefers-color-scheme: dark)" srcset="diagrams/install-dark.svg">
  <img src="diagrams/install.svg" alt="Install map: install.ps1 and install.sh place home config, bin scripts, Claude config, the drive engine, upstream skills and dependencies; settings merge and the diagram-design plugin are manual">
</picture>

**Packages**, installed unless you pass `--no-deps`:

- System: `install.sh` runs `brew install git gh jq node uv gitleaks pre-commit oh-my-posh pass ffmpeg` (it installs Homebrew first on macOS; on Linux without Homebrew it only prints the list). `install.ps1` uses winget for Git, GitHub CLI, jq, Node LTS, uv, gitleaks, oh-my-posh and FFmpeg.
- npm: `chrome-devtools-mcp`, `@fission-ai/openspec` (pinned to 1.7.0, the version CI validates the specs with), `@charmland/crush`
- uv: `mcp-proxy`, `aider-chat`
- `dnw-drive setup`: the browser-driving runtime. It needs `node` 22.12 or later and `npm`. It installs the engine's pinned packages from `drive/package-lock.json` with `npm ci --ignore-scripts` into `${XDG_DATA_HOME:-~/.local/share}/do-no-work/drive-runtime`, then Chromium's headless shell (a download of roughly 110 to 140 MB). It never runs `sudo`. With `--no-deps` the installer skips it and prints `drive: run dnw-drive setup to drive a browser`; run it yourself when you want to drive a browser. A failure is logged and the install continues. See [`dnw-drive`](scripts.md#dnw-drive).

**Not automated:**

- `bombadil` (UI property testing)
- `herdr` (installs its own hook)
- the Parakeet model that `transcribe` expects at `~/parakeet`
- the [diagram-design](https://github.com/cathrynlavery/diagram-design) plugin (MIT), which drew the diagrams. Sources are in `docs/diagrams/`; the project profile is `.diagram-design`.

```bash
claude plugin marketplace add cathrynlavery/diagram-design
claude plugin install diagram-design@diagram-design
```

---

## Software team config

Optional. The [software team](team.md) reads a private config directory that this installer does not create, so it never lands in the repo:

```bash
mkdir -p ~/.config/do-no-work && cp -R examples/team ~/.config/do-no-work/team
```

Edit `config.json` (owners, allowed repos, `label_actors`), then follow [Set it up](team.md#set-it-up) for `claude setup-token`, the chief hook and `team-schedule install`; add a `knowledge` block to let the chief look up and update your notes ([Knowledge](team.md#knowledge)). The hooks and scripts find `team-lib.sh` in `~/.local/bin/`, which `install.sh` and `dnw-apply` fill with the rest of `bin/`.

---

## Staying up to date

- Run `dnw-doctor` after pulling to see drift and missing settings. See [`dnw-doctor`](scripts.md#dnw-doctor).
- After merges, Claude runs `dnw-apply`. It installs only merged, fast-forwarded main and DMs you when a guard hook changes. See [`dnw-apply`](scripts.md#dnw-apply).
- `dnw-apply --dry-run` prints the plan and writes nothing.
- When `drive/package-lock.json` changes and the machine already has a drive runtime, `dnw-apply` rebuilds it (`drive runtime: rebuilt <key>`). A machine that never ran `dnw-drive setup` is left alone. `dnw-doctor` reports a missing or stale runtime and never fails on it.
- `dnw-apply` installs the team scripts but no timers. On a machine with a team config, `dnw-doctor` (run at the end of `dnw-apply`) warns `team no next run for: <timers>` until `team-schedule install` has been run once; it is idempotent. On `cron` it only prints the lines, so the warning stays until you add them to your crontab.

---

## Personal overlay

The repo ships generic versions of some tools, such as a `/hc` that needs `$HOMESERVER` and a `call` skill without a name list. Put private versions in the overlay. They never enter the repo.

**Layout.** The overlay mirrors repo paths. Default root: `~/.config/do-no-work/overlay`. Set `DOTFILES_OVERLAY` to use another.

```
~/.config/do-no-work/overlay/
  claude/commands/hc.md          replaces the repo command
  claude/skills/call/SKILL.md    replaces that file; the skill's other files still come from the repo
  bin/mytool                     overlay-only files are installed too
  home/bashrc.d/local.sh         becomes ~/.config/dotfiles/local.sh
```

**How install uses it**

- An overlay file replaces the repo file at install time.
- Overlay-only files under `claude/hooks|rules.d|commands|agents|skills`, `bin` and `home/bashrc.d` are installed too.
- A skill the overlay touches is installed per file (overlay files plus the repo's other files). Untouched skills stay whole-dir links.
- `home/bashrc.d/local.sh` lands at `~/.config/dotfiles/local.sh`, which `dotfiles.sh` sources.
- `install.sh` and `dnw-doctor` both read the overlay through `scripts/install-manifest.sh`. Its third column, `origin`, is `repo` or `overlay`.
- Reruns keep your versions. The doctor reports `ok overlay N files`.
- To go back to the repo version, delete the overlay file and rerun the installer.

**Seeding from a backup.** If the first install already replaced your personal files, they are in the backup it made. Copy the ones that differ from the repo into the overlay:

```bash
./install.sh --seed-overlay-from ~/.dotfiles-backup/<timestamp>   # or --seed-overlay to read from $HOME
```

- Seeding exits without installing anything.
- It never overwrites an existing overlay file. Backup files with no repo path are skipped.
- It ends with `seeded: <path>` for every copied file and a reminder to delete any that are not really personal.

**What never gets overlaid.** An overlay file shadows the repo copy forever, so a stale copy silently reverts later fixes. A backup holds old versions of everything, so these paths are refused:

- anything under `claude/hooks/` (security hooks)
- test files: `tests/`, `*_test.*`, `test_*.py`, `*/tests/*`
- `claude/settings.example.json`, `claude/CLAUDE.md.example`, `install.sh`, `scripts/`, `.github/`

| When | What happens |
|---|---|
| Seeding | Each refused path prints `skip (not overlayable): <path>` |
| Install | The overlay file is ignored with a warning on stderr, and the repo file is used |
| Doctor | Prints `ignored: <path> (not overlayable)` |

The list lives in `scripts/overlay-lib.sh`.

**Provenance.** Each seeded file gets a row in `<overlay>/.provenance`: path, the repo file's blob SHA at that time, date.

- Install adds a row the first time it sees an overlay file that shadows a repo file.
- `dnw-doctor` warns `<path> shadows a repo file that changed since it was seeded (repo <old>..<new>)` when the repo copy has moved on, with `diff` and remove-it fixes.
- It also warns about overlay files it cannot place.
- Overlay files with no row (made before this existed) get one warning. `./install.sh --record-overlay` records them against the current repo and copies nothing.

Tests: `tests/overlay_test.sh`, `tests/overlay_safety_test.sh`. Source: [`scripts/install-manifest.sh`](../scripts/install-manifest.sh), [`install.sh`](../install.sh).

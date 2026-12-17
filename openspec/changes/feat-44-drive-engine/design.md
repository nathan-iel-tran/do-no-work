## Approach
One engine, many scenario files. Each repo's verify skill keeps what only that repo knows (how to launch and doctor its app, and which journeys prove its features) and hands the driving to `dnw-drive`, which does the same things the same way everywhere: open a real Chromium, walk the steps, fail on anything a user or the console would notice, capture screenshots at 390px then 1440px, compare them with committed baselines, run axe, keep a trace when something failed and write a summary a model can read without opening a browser. Exit codes decide; no model judges a result.

The same engine also runs one long-lived page for an agent that is exploring (open, snapshot, click by reference, screenshot), and turns what it did into a scenario draft. Exploring and replaying share the checks, so a console error found while exploring is the same problem a scenario would report.

Today the fleet has two hand-written CDP clients (about 250 lines each, copied between repos) that drive one homepage journey, and one deployable repo with no verify skill. They are the reference for what the engine must cover on day one (see Rollout).

## Decisions and sources
Every fact below was checked on 17 Dec 2026; sources are listed at the end with their dates.

- **Playwright as a library, not `@playwright/test`.** Playwright's docs steer end-to-end test suites to the runner [1]; this is a tool with its own CLI and JSON contract, not a test suite. The runner's extras are retries (which this design forbids), fixtures, reporters, config files and `toHaveScreenshot`; the library has everything else the engine needs: `page.screenshot` with `animations: 'disabled'`, `caret: 'hide'`, `mask`, `scale` [2]; `context.tracing.start/stop` [3]; `page.clock` (since 1.45) [4]; `page.ariaSnapshot({ mode: 'ai' })` with `[ref=eN]` references, `page.getByRef()` (1.64) and `locator.normalize()` (1.59) [4]. The one runner feature we rebuild is the screenshot comparison (below). Pinned version: `playwright` 1.66.0 (10 Dec 2026, Chromium 160.0.8195.19) [4][5].
- **Visual diff with `pixelmatch` and `pngjs`, not `toHaveScreenshot`.** `toHaveScreenshot` only exists inside the runner. Its behaviour is the model: capture until two consecutive screenshots match, then compare the last with the baseline, with pixelmatch at `threshold` 0.2 and, when neither `maxDiffPixels` nor `maxDiffPixelRatio` is set, a limit of 0 differing pixels [6]. The engine uses `pixelmatch` 8.0.0 (6 Oct 2026, ESM-only, OKLab/HyAB colour metric, default `threshold` 0.1) [7] and `pngjs` 7.0.0. pixelmatch 8 counts differently from Playwright's vendored copy, so thresholds are this engine's own and are stated in `drive.yaml`, not borrowed from Playwright docs.
- **Accessibility with `@axe-core/playwright` 4.14.1** (24 Nov 2026), which works with the plain library [8]. Tags `wcag2a`, `wcag2aa`, `wcag21a`, `wcag21aa` (Playwright's recommendation [9]) plus `wcag22aa` (in axe 4.14.1 it holds only `target-size`). `include` and `exclude` take one CSS selector each [8]. One analysis costs about 0.5 s.
- **YAML step lists, with a `.mjs` escape hatch.** A small fixed vocabulary of steps is what an agent writes reliably: there is one way to say each thing, the validator can name the file, line and key of every mistake, and a reviewer reads a scenario in a diff the way they read a checklist. Maestro's YAML flows are prior art for the same trade [10]. Raw JavaScript is allowed only as a module that exports one function, runs under the same checks and evidence rules, and can call the declarative steps; it exists for drags, pixel maths and the rare thing the vocabulary cannot say.
- **Our own session, not `@playwright/cli`.** Microsoft ships a session CLI for coding agents (`@playwright/cli` 0.1.26, 10 Dec 2026: `open`, `click`, `snapshot`, `screenshot`, sessions that idle out after an hour) [11]. We do not wrap it: it is pre-1.0, it would be a second vocabulary next to the scenario steps, and its sessions do not run our checks (console, CSP, HTTP, axe) or save to our scenario format. The session here is a thin layer over the same public APIs it uses (`ariaSnapshot({ mode: 'ai' })`, `getByRef`, `normalize`).
- **Chromium headless shell, explicit software WebGL.** `playwright install chromium --only-shell` fetches the headless shell only (about 138 MB compressed on Linux, 108 MB on macOS arm64, 132 MB on Windows) [12]. Chromium is deprecating the automatic SwiftShader fallback; the supported opt-in is `--use-gl=angle --use-angle=swiftshader-webgl --enable-unsafe-swiftshader` [13]. Playwright currently passes `--enable-unsafe-swiftshader` by default, but the engine passes all three itself so WebGL does not depend on Playwright's defaults. Tested in research: WebGL2 renders through SwiftShader in the headless shell; a WebGL canvas without `preserveDrawingBuffer` reads back blank through `drawImage`, while an element screenshot shows the real frame, so the not-blank check uses element screenshots.
- **CSP from the `securitypolicyviolation` event.** Console text differs by directive (an image block does not start with "Refused to") and a blocked `eval` reached neither the console nor CDP `Log.entryAdded` in testing, while a listener added with `addInitScript` saw every violation. Chrome also logs 4xx/5xx and CSP-blocked loads as console errors, so the engine folds those console lines into the HTTP or CSP problem instead of counting them twice.
- **Install outside the repo, pinned by lockfile.** `playwright` 1.66.0 has no postinstall and has not downloaded browsers on install since 1.38, so `npm ci --ignore-scripts` loses nothing and browsers come from an explicit `playwright install` [12]. `PLAYWRIGHT_BROWSERS_PATH` moves the browser cache [12]. In research, `npm ci` from a committed lockfile took 0.8 s warm and produced 19 MB of `node_modules`.
- **One browser, a context per scenario and viewport.** In research the headless shell launched in 272 ms cold and 45 ms warm; a new context, navigation, screenshot and close took 81-126 ms; eight scenarios took 835 ms in sequence and 355 ms in parallel contexts of one browser. A 60-second suite is dominated by the app and axe, not the browser.
- **No retries.** Playwright's own guidance is web-first assertions and auto-waiting actions (every action waits until its target is visible, stable, enabled and receives events) [14][15], and it classes a test that passes on retry as flaky [16]. The engine has no retry option at any level.

## File layout
In this repo:

```
drive/package.json              exact versions, "private": true, "type": "module", engines node >=22.12
drive/package-lock.json         lockfileVersion 3, committed
drive/src/cli.mjs               argument parsing and command dispatch
drive/src/runtime-deps.mjs      the only module that imports third-party packages (copied into the runtime)
drive/src/scenario/             load, validate, discover, config, values
drive/src/run/                  browser, contexts, steps, expectations, clock, modules, checks/, evidence/
drive/src/session/              daemon, client, protocol, snapshot, save
drive/src/summary/              summary.json and the text report
drive/test/                     node:test suites, a fixture site and fixture scenarios
bin/dnw-drive                   bash shim: node and runtime checks, `setup`, then `node drive/src/cli.mjs`
```

Installed:

```
~/.local/bin/dnw-drive                         from bin/ (existing rule)
~/.local/share/do-no-work/drive/               from drive/: the whole directory linked, or each file copied
${DNW_DRIVE_HOME:-${XDG_DATA_HOME:-~/.local/share}/do-no-work/drive-runtime}/
  deps/<key>/                                  package.json, package-lock.json, runtime-deps.mjs, node_modules/, READY
  browsers/                                    PLAYWRIGHT_BROWSERS_PATH
```

In a target repo (all under its verify skill, so `dnw-verify` and pstack's convention find it):

```
.claude/skills/verify-<app>/scenarios/<id>.yaml   one scenario per file; <id> is [a-z0-9][a-z0-9-]*
.claude/skills/verify-<app>/scenarios/<id>.mjs    escape hatch, same id rule
.claude/skills/verify-<app>/scenarios/_<name>.yaml fragment for `include`, never run alone
.claude/skills/verify-<app>/drive.yaml            optional config
.claude/skills/verify-<app>/drive-baselines/<id>/<viewport>-<shot>.png
.claude/skills/verify-<app>/drive-baselines/BASELINES.json
.claude/skills/verify-<app>/scripts/drive.sh      exec dnw-drive run --base-url ... --out ...
.verify-evidence/                                 gitignored evidence root (feat-41 convention)
```

Baselines are Linux-only (owner decision, 17 Dec 2026): the team host and CI run Linux, and WSL reports `linux`. Font rasterising differs between operating systems (Playwright's own snapshots carry a platform suffix for that reason), so a run on any other platform does not compare at all and says so (see "Screenshots and visual diff"). The directory name `drive-baselines` is fixed, with no option to move it, so that the glob `**/drive-baselines/**` finds every baseline in any repo: the review policy and the dispatcher key on it.

## Install and runtime
- **Shim.** `bin/dnw-drive` is bash (3.2, BSD tools). It needs `node` 22.12 or later (`require` of ES modules unflagged) and, for `setup`, `npm`. The engine directory is `$DNW_DRIVE_ENGINE`, else `~/.local/share/do-no-work/drive`. On Git Bash it converts every path it hands to `node` or `npm` with `cygpath -w`. `--help`, `--version` (prints `dnw-drive <engine version>`) and `setup` work without a runtime; every other command needs one.
- **Key.** The runtime key is the first 16 hex characters of the SHA-256 of `package-lock.json` followed by `src/runtime-deps.mjs` from the installed engine (`shasum -a 256`, or `sha256sum` where that is missing). `dnw-doctor` and `dnw-apply` compute it with the same code by sourcing `bin/dnw-drive`, whose functions are all `dd_*` and which runs its `main` only when executed. A runtime is ready when `deps/<key>/READY` exists. Any command other than `setup`, `--help` and `--version` without a ready runtime exits 2 with `dnw-drive: runtime missing for this engine (key <key>); run dnw-drive setup`.
- **`dnw-drive setup [--offline] [--no-browser]`.** Builds `deps/<key>.tmp.<pid>/` (copies of `package.json`, `package-lock.json`, `runtime-deps.mjs`), runs `npm ci --ignore-scripts --no-audit --no-fund` there (`--offline` adds `--offline`, which uses only the npm cache), then, unless `--no-browser`, runs the runtime's own Playwright CLI (`node deps/<key>/node_modules/playwright/cli.js install chromium --only-shell`) with `PLAYWRIGHT_BROWSERS_PATH=<runtime>/browsers`. It writes `READY` (one `key=value` line each for key, node version, Playwright version, browser revision, UTC date) last and renames the directory into place, so a half-built runtime is never ready. On a runtime that is already ready it skips `npm ci` and only re-runs the browser step (a no-op when the browser is present). It keeps the newest two `deps/*` entries and removes older ones, and removes `deps/*.tmp.<pid>` directories older than a day whose pid is gone (a killed build). Computing the key fails explicitly (non-zero, a message, no output) when the lockfile cannot be read or the hash tool is missing or gives no digest, with or without `pipefail`. It never runs `--with-deps` (that needs `sudo`); the doctor names missing system libraries instead. Exit 0 ready, 1 a step failed (its output is shown), 2 no `node`/`npm` or `node` too old.
- **Loading dependencies.** `cli.mjs` imports `deps/<key>/runtime-deps.mjs` by file URL; because that file sits next to `node_modules`, Node resolves its bare imports (`playwright`, `@axe-core/playwright`, `pixelmatch`, `pngjs`, `yaml`) there. No other engine file imports a package. The shim exports `DNW_DRIVE_DEPS` and `PLAYWRIGHT_BROWSERS_PATH`.
- **Browser override.** `DNW_DRIVE_CHROME=<path>` uses that executable (`executablePath`); `setup --no-browser` then skips the download. Playwright supports this only at the caller's risk, so the doctor prints the browser version and warns when it is not the revision Playwright 1.66.0 was built for.
- **Installers.** `install.sh` places `drive/` with the managed set. Unless `--no-deps`, after placing files it runs `~/.local/bin/dnw-drive setup` when `node` 22.12+ and `npm` exist, and logs and continues when that fails, like the other dependency steps; with `--no-deps` it prints `drive: run dnw-drive setup to drive a browser`. `install.ps1`, unless `-NoDeps`, runs the same setup through Git Bash after `install.sh --copy --no-deps` (Node LTS is already in its winget list) and warns on failure. `drive/` is not overlayable.
- **Updates.** `dnw-apply` runs `install.sh --no-deps`, so it rebuilds the runtime itself: after installing, when any `deps/*/READY` exists (the machine has opted in) and none exists for the new key, it runs `dnw-drive setup` and prints `drive runtime: rebuilt <key>` or `drive runtime: setup failed, run dnw-drive setup` (a warning; the apply's exit code stays the doctor's). `--dry-run` prints `would rebuild drive runtime: yes|no`. A machine that never ran setup is left alone.
- **Doctor.** `dnw-doctor` prints `ok drive runtime <key>`, or warns `drive runtime missing (run dnw-drive setup)` or `drive runtime stale`. `dnw-drive doctor` goes further: node version, runtime key, Playwright and browser versions, a headless launch, and a WebGL probe that prints the renderer string (`SwiftShader` expected) or `webgl unavailable`; exit 0 when all pass, 1 otherwise.
- **Offline.** After setup nothing the engine does reaches the network except the app under test and whatever that app loads.
- **Pins.** `drive/package.json` uses exact versions; `npm ci` enforces the lockfile's integrity hashes. A Playwright bump is its own PR, and every repo's baselines must be re-reviewed after it (the browser changes).

## CLI
```
dnw-drive setup [--offline] [--no-browser]
dnw-drive doctor
dnw-drive list [--skill <name>] [--dir <path>] [--json]
dnw-drive run --base-url <url> [--skill <name>] [--dir <path>] [--only <id>]... [--viewport <name>]...
              [--out <dir>] [--update-baselines] [--no-visual] [--trace retain-on-failure|on|off]
              [--jobs <n>] [--repeat <n>] [--timeout <seconds>] [--json]
dnw-drive trace <trace.zip>
dnw-drive baseline-diff [--base <ref>]
dnw-drive open <path|url> [--base-url <url>] [--session <name>] [--viewport <name>|<w>x<h>]
dnw-drive goto|snapshot|click|tap|fill|type|press|hover|select|check|uncheck|upload|scroll|wait|shot|a11y|viewport|problems
dnw-drive save <file> [--name <text>] [--feature <id>] [--force]
dnw-drive close [--session <name>]
dnw-drive sessions
```

- `--base-url` may also come from `DNW_DRIVE_BASE_URL`. Its host must be `127.0.0.1`, `::1` or `localhost` and its scheme `http` or `https`; anything else exits 2 with `refusing non-local base URL`. There is no flag to allow another host.
- Skill discovery is `dnw-verify`'s: the git repo of the current directory, `.claude/skills/verify-*/SKILL.md`, `--skill <name>` when there are several (exit 2 listing them without it). `--dir` names a scenario directory directly (fixtures, tests) and needs no skill. Outside a git repo, without `--dir` and `--out`, the exit is 2.
- `--out` defaults to `.verify-evidence/drive-<UTC YYYYmmddTHHMMSSZ>/` at the repo root. A verify skill passes its own run directory.
- `--jobs` defaults to `jobs` in `drive.yaml`, else the smaller of 4 and half the CPUs (at least 1). `--repeat <n>` runs every selected scenario n times and fails if any repetition failed; it is for proving a new scenario stable, never a retry, and the summary reports `runs` and `passed` per scenario. `--timeout` bounds the whole run (default 300 s).
- `dnw-drive trace` opens the runtime's trace viewer (`playwright show-trace`); headless agents read the trace path from the summary instead.

### Exit codes
| Code | Meaning |
|---|---|
| 0 | `run`: every selected scenario passed at every viewport and the summary was written. `list`: every scenario is valid. `doctor`, `setup`, session commands: done |
| 1 | `run`: a scenario failed (step, expectation, page check, a11y, visual difference, missing baseline, unstable shot, timeout) or is invalid. `list`: a scenario is invalid. `doctor`: a check failed. A session action failed (target not found, stale reference, condition not met) |
| 2 | Usage or environment: unknown flag, runtime missing or stale, node too old, non-local or unreachable base URL, browser launch failed, several skills and no `--skill`, `--update-baselines` refused (CI, inside `dnw-verify`, not Linux, with `--repeat` or `--no-visual`), uncommitted baseline changes for `baseline-diff`, no session |
| 3 | No scenarios: no verify skill, or a skill with no `scenarios/` files (and no `--dir`) |
| 130, 143, 129 | Interrupted: the browser and contexts are closed, the partial summary is written with `result` `interrupted` |

## Scenario format
A scenario file is a YAML mapping. Unknown keys anywhere are errors.

```yaml
name: Detail overlay opens and closes
feature: project-detail
steps:
  - goto: /
  - click: { role: button, name: "/Open .* details/", nth: 0 }
  - expect: { target: { role: dialog }, visible: true }
  - shot: overlay-open
  - press: Escape
    at: [desktop]
  - click: { role: button, name: Close details }
    at: [mobile]
  - expect: { target: { role: dialog }, visible: false }
  - expect: { target: { css: "button.row-btn" }, focused: true }
    at: [mobile]
  - shot: { name: closed, mask: [{ css: ".live-clock" }] }
```

Top-level keys: `name` (default: the file id), `feature` (feature-map id, for traceability), `viewports` (subset of the configured names; without it, every configured viewport not marked `default: false`; runs always follow the configured order), `clock` (ISO time: install Playwright's fake clock at that time, paused, before the first step), `timeout` (seconds per step, default from config) and `steps` (required, non-empty). A scenario with no `expect` and no `shot` step is invalid: it proves nothing.

Each step has exactly one action key plus optional modifiers `at` (viewport names the step runs at), `timeout` (seconds) and `note` (text for the report). Action keys and the extra keys each allows:

| Action | Value | Extra keys |
|---|---|---|
| `goto` | path starting with `/`, or a URL on the base origin | |
| `click` | locator | `button`, `modifiers`, `count` |
| `tap` | locator (mobile viewports only) | |
| `hover`, `check`, `uncheck` | locator | |
| `fill` | locator | `value` (required) |
| `select` | locator | `value` (string or list, required) |
| `upload` | locator | `files` (repo-relative paths, required) |
| `type` | text, typed into the focused element | |
| `press` | key name (`Escape`, `Control+A`) | `target` (locator to focus first) |
| `scroll` | `{to: locator}`, `{y: px}` or `{fraction: 0..1, of: locator}` | |
| `wait` | a condition | |
| `expect` | a condition (an assertion: counts as proof) | |
| `shot` | name, or `{name, target, full_page, mask, visual, threshold, max_diff_pixels, max_diff_pixel_ratio}` | |
| `a11y` | `true`, or `{within: css, exclude: [css]}` | |
| `advance` | milliseconds of fake time (`clock.runFor`); needs `clock` | |
| `media` | `{print: true}` or `{color_scheme: dark|light}` | |
| `include` | fragment file `_<name>.yaml` in the same directory | |

`scroll` with `fraction` scrolls with the mouse wheel until the element's scroll progress (`(scrollY - top) / (height - innerHeight)`) reaches the fraction, for scroll-driven animation.

**Locators.** A string is a Playwright selector (`page.locator()`, CSS by default). A mapping has exactly one of `role` (with optional `name`, `exact`), `label`, `placeholder`, `text`, `alt`, `title`, `testid` or `css`, plus optional `nth` (0-based) and `within` (a locator to search inside). A string value written `/pattern/flags` is a regular expression. Locators are strict: an action on a locator that matches several elements fails with the count and a hint to add `nth` or `within`.

**Conditions** (for `wait` and `expect`): `{target: locator, <property>: value}` with property `visible`, `text` (whole text, whitespace collapsed), `contains`, `count`, `attribute` (`{name: value}`, `null` for absent), `focused`, `enabled`, `checked`, `value` or `canvas` (`not-blank`); or `{url: path|regex}`, `{title: text|regex}`, `{no_horizontal_scroll: true}`, `{animations: finished}` (no running finite animation in `document.getAnimations()`), `{js: "<expression>"}` (polled until truthy). Conditions poll at 100, 250, 500, then every 1000 ms until the step timeout (10 s default), like Playwright's `expect.poll`.

**No wall-clock waits.** `sleep`, `wait: <number>` and `wait: {ms: ...}` are rejected with `no wall-clock waits: wait on a condition, or set clock and use advance`. Time passes only on the fake clock.

**Values.** `fill.value`, `type` and `select.value` may hold `${state:<name>}` (the contents of `.verify-evidence/.state/<name>`, a throwaway value the skill's `launch.sh` wrote; `<name>` is a plain file name) or `${env:<NAME>}` (only for names listed under `env` in `drive.yaml`). A missing value fails the step. Resolved values are replaced by `«state:<name>»` or `«env:<NAME>»` in the summary, the report and session output. `upload.files`, `include` and `${state:}` must resolve (after symlinks) inside the repo or the state directory.

**Validation.** `dnw-drive list` and every `run` validate all selected files first. An error reads `<repo-relative file>:<line>:<col>: <message>` and suggests the nearest valid key for a typo. An invalid scenario is reported with `result` `invalid` and fails the run; the other scenarios still run.

**Modules.** `<id>.mjs` exports `scenario` (the same top-level keys except `steps`) and a default `async function (t)`. `t` holds `page`, `context`, `viewport`, `url(path)`, `step(label, fn)` (a named step in the report), `run(steps)` (declarative steps, validated the same way), `shot(name, options)`, `expect(condition)` and `fail(message)`. The module cannot change context options or switch a check off; an exception it throws fails the step it is in.

## drive.yaml
Optional, in the skill directory. Every key has a default; unknown keys are errors.

```yaml
viewports:                       # ordered; runs follow this order
  - { name: mobile, width: 390, height: 844, mobile: true }    # mobile: isMobile + hasTouch
  - { name: desktop, width: 1440, height: 900 }
  - { name: below-break, width: 999, height: 900, default: false }   # only for scenarios that list it
context: { locale: en-US, timezone: UTC, color_scheme: light }
timeouts: { step: 10, scenario: 60 }
budget_seconds: 60
jobs: 4
visual: { threshold: 0.1, max_diff_pixels: 0, stable_ms: 3000 }
canvas: { min_colors: 8 }
a11y:
  tags: [wcag2a, wcag2aa, wcag21a, wcag21aa, wcag22aa]
  fail_on: [critical, serious]
  allow: [{ rule: color-contrast, target: ".hero-sub", reason: "..." }]
console: { fail_on: [error], allow: [{ text: "/pattern/", reason: "..." }] }
http: { allow: [{ url: "/optional-asset/*", status: 404, reason: "..." }] }
network: { block_external: false }
csp: { policy: "default-src 'self'; ..." }
env: [EXAMPLE_NAME]
```

Every `allow` entry needs a non-empty `reason`. Allowed problems are listed in the summary with their reason and hit count, and an entry that matched nothing in a full run is listed under `stale_allows` so the list only shrinks.

## Run model
1. Validate, resolve the base URL (exit 2 if it refuses connections), launch one browser with the WebGL flags.
2. For each selected scenario (a pool of `--jobs`), for each viewport in configured order (default 390x844 then 1440x900): a new context with the viewport, device scale factor 1, `isMobile`/`hasTouch` for mobile viewports, the configured locale, time zone and colour scheme, and `reducedMotion: 'no-preference'`. The engine never emulates reduced motion and the validator rejects a `media` step that asks for it.
3. Attach the page checks, start tracing (unless `--trace off`), install the clock if the scenario sets one, run the steps.
4. A failing step stops that scenario at that viewport; its remaining steps are `not-run`. The other viewport still runs, so a report shows whether a failure is width-specific.
5. Close the context, stopping the trace with a path when the scenario-viewport failed (or `--trace on`) and without one otherwise.
6. Write the summary, print the report, exit.

Each step is bounded by its timeout; a scenario-viewport by `timeouts.scenario`; the run by `--timeout`. The run reports its duration against `budget_seconds` (60 by default) and marks `over_budget`, which does not fail the run: speed depends on the machine. The engine's own fixture suite must finish under the budget in CI (see Testing).

## Page checks
Every page in the context (popups included) is watched from creation:

| Problem | Source | Fails by default |
|---|---|---|
| `console-error` | `console` messages of type `error` not folded into another problem | yes |
| `console-warning` | `console` type `warning` | no (listed); yes when `console.fail_on` has `warning` |
| `csp` | `securitypolicyviolation` events (an init script reports `violatedDirective`, `blockedURI`, `sourceFile`, `lineNumber`, `disposition`); `requestfailed` with `csp` and matching console lines fold into it | yes, report-only violations included |
| `uncaught-exception` | `pageerror` | yes |
| `http-error` | `response` with status 400 or more, any origin | yes |
| `request-failed` | `requestfailed` other than `csp`; `net::ERR_ABORTED` is listed as aborted and does not fail | yes |
| `crash` | page `crash` | yes |
| `dialog` | an `alert`, `confirm` or `prompt` (dismissed) | yes |
| `off-origin` | a top-level navigation away from the base origin (aborted) | yes |

Each problem records the scenario, viewport, the step index running when it happened, and its text or URL. Problems are deduplicated by kind and text within a scenario-viewport, with a count.

**CSP policy injection.** Many sites set their CSP in the production server's config, so a local static server sends none and no violation can happen. When `csp.policy` is set, a document response from the base origin that has no `Content-Security-Policy` header gets that policy added (through `context.route`); a policy the server sends is never changed. The summary notes `csp: server`, `csp: injected (<n> documents)` or `csp: none (no policy, violations cannot occur)`.

**External requests.** Requests to other origins are allowed and counted (`network.external`). `network.block_external: true` aborts them, listing each as `blocked-external`, which does not fail.

## Accessibility
At every `shot` and every `a11y` step the engine runs axe with the configured tags (inside `within` when given). A violation whose impact is in `a11y.fail_on` (default `critical`, `serious`) and that no `allow` entry matches (by rule, and target selector when given) fails the scenario-viewport. Other violations and `incomplete` results are listed, not failed. Results are deduplicated by rule and target per scenario-viewport and written to `a11y.json` beside the shots.

## Screenshots and visual diff
- **Capture.** Wait for `document.fonts.ready`, then capture with `animations: 'disabled'` (finite CSS animations and transitions jump to their end, infinite ones reset and resume after the capture), `caret: 'hide'`, `scale: 'css'` and `mask` (locators painted `#FF00FF`). Repeat the capture after 0, 100, 250, 500, then every 1000 ms until two consecutive captures are pixel-identical or `visual.stable_ms` (3000) has passed; the second case is `unstable` (both captures kept) and fails unless the shot has `visual: false`. Motion is untouched between captures: the site animates as it ships, and is frozen only for the instant of the picture. JavaScript-driven animation is frozen only by the scenario's fake clock, by masking, or by `visual: false`.
- **Files.** Evidence: `<out>/<id>/<viewport>/<NN>-<shot>.png` (NN is the shot's order). Baseline: `<skill>/drive-baselines/<id>/<viewport>-<shot>.png` (by name, so adding a shot does not shift the others). A shot name is `[a-z0-9][a-z0-9-]*`, unique within its scenario.
- **Compare.** Decode both with `pngjs`; different sizes are `size-mismatch`. Otherwise pixelmatch with `threshold` (0.1) and anti-aliased pixels excluded; the shot passes when the differing pixels are at most the limit: `max_diff_pixels` and `max_diff_pixel_ratio × pixels` when both are set (the smaller), whichever one is set, else 0. On a failure the engine writes `<NN>-<shot>.expected.png` and `<NN>-<shot>.diff.png` beside the capture.
- **Statuses.** `match`, `diff`, `missing-baseline`, `size-mismatch`, `unstable`, `skipped` (`visual: false`, `--no-visual`, or not Linux), `created`, `updated`, `not-updated`. A missing baseline fails, with the hint `no baseline: review <capture> and run dnw-drive run --update-baselines --only <id>`.
- **Version note.** `BASELINES.json` records the engine, Playwright and browser versions that wrote the set. When a shot differs and the browser version differs from the running one, the report says so.
- **Not Linux.** On any platform other than `linux` the engine compares nothing, automatically: every shot is `skipped`, the summary's `visual` field is `skipped: <platform> (baselines are Linux-only)`, and the report prints `visual: skipped on <platform> (baselines are Linux-only)` right under its first line, on a pass as well as a failure. Captures, page checks and axe still run. A receipt carries the same field, so a macOS pass never reads as a visual pass.
- **`--no-visual`** does the same on Linux, with `visual` `skipped: --no-visual` and the matching report line. It does not fail the run.
- The summary's top-level `visual` field is always one of `compared`, `skipped: --no-visual` or `skipped: <platform> (baselines are Linux-only)`.

## Baseline updates
`dnw-drive run --update-baselines` is the only writer of baselines.
- It refuses with exit 2 when `CI` is non-empty, when `DNW_VERIFY_RUN` is set (inside a `dnw-verify` run), on any platform other than `linux` (`baselines are Linux-only; update them on Linux`), with `--repeat` above 1 and with `--no-visual`.
- It runs the scenarios normally and, for each scenario-viewport whose steps and page and a11y checks all passed, writes the capture of each shot whose baseline is missing (`created`) or differs (`updated`); a baseline within tolerance is not rewritten. Shots of a scenario-viewport that failed anything else are `not-updated`, because a baseline must never record a broken page.
- For every `updated` shot it first keeps the old baseline as `<NN>-<shot>.before.png` and writes `<NN>-<shot>.diff.png` beside the capture (the after image); a `created` shot has only the after image. The summary's `baselines_written` entries are `{baseline, status, before, after, diff, diff_pixels}`.
- It never deletes a baseline. After a full run (no `--only`, no `--viewport`) baselines that no shot produced are listed under `orphan_baselines` for a person to remove.
- It rewrites `drive-baselines/BASELINES.json`, lists every file written in the summary and the report, and exits 0 only when nothing else failed.
- The unattended engineer may run it (owner decision, 17 Dec 2026). What keeps that honest is not the engine: a PR that adds, changes, renames or deletes anything under `**/drive-baselines/**` must list each change with before, after and diff evidence (below), the dispatcher rejects an engineer PR that does not, and the review policy never lets an AI approve such a PR (see "Baseline changes need a human").

## Baseline change report
`dnw-drive baseline-diff [--base <ref>]` describes what a branch did to baselines, from git rather than from what anyone says they ran. `<ref>` defaults to `origin/HEAD`; the comparison is from the merge base of `<ref>` and `HEAD` to `HEAD`, committed changes only. It exits 2 when files under `drive-baselines/` have uncommitted changes (the report must match the PR) or git fails. For every path matching `**/drive-baselines/**` that changed, it writes the old file as `before`, the new one as `after` and, for a PNG present on both sides with the same size, a pixelmatch `diff` image with its pixel count, under `.verify-evidence/drive-baseline-diff-<UTC stamp>/`, and prints a Markdown block on stdout for the PR body:

```
## Baselines changed
| Baseline | Change | Pixels | Before | After | Diff |
|---|---|---|---|---|---|
| `.claude/skills/verify-app/drive-baselines/home/mobile-open.png` | modified | 1904 | `.verify-evidence/drive-baseline-diff-20261217T020304Z/01-before.png` | `.../01-after.png` | `.../01-diff.png` |
| `.claude/skills/verify-app/drive-baselines/home/desktop-new.png` | added | - | - | `.../02-after.png` | - |
```

Change is `added`, `modified`, `deleted` or `renamed from <path>`; a size change prints `size changed` instead of a pixel count. With no baseline change it prints `no baseline changes` and nothing else. Exit 0 whenever the report was produced. Anyone can rerun it on the PR branch to get the same table.

## Baseline changes need a human
A PR that touches `**/drive-baselines/**` is never approved by an AI. Two places enforce that, neither in the engine:
- **Dispatcher.** When `team-dispatch` finalises an engineer run with a PR, it lists the PR's changed files (`gh pr diff <url> --name-only`). If any matches `*/drive-baselines/*`, the body must hold a `## Baselines changed` heading and name every such path; otherwise the run is `failed` with reason `missing baselines section` (or `cannot read PR files: <error>`), which adds `needs-human` to the issue, as a missing `## Lessons` section does today.
- **Review policy (follow-up PR after feat-40).** feat-40 adds a built-in `human_floor` glob list to `scripts/claude-review-lib/default-policy.json`, with reason `human_floor` and no AI approval from either pass. `**/drive-baselines/**` joins that list (`glob_match_nocase`, where `*` crosses `/`), so such a PR always ends `needs-human` with the baseline paths named. feat-40 owns `scripts/claude-review-*`, so this is WP10: one small PR after feat-40's WP1 merges, itself a floor PR that a human merges.

## WebGL and canvas
The browser launches with `--use-gl=angle --use-angle=swiftshader-webgl --enable-unsafe-swiftshader`. `canvas: not-blank` takes an element screenshot of the target and passes when it holds at least `canvas.min_colors` (8) distinct colours; reading pixels back from a WebGL canvas is unreliable without `preserveDrawingBuffer`, and the element screenshot is what the user sees. A page whose canvas animates is captured with the canvas masked and checked with `canvas: not-blank`, or the canvas shot sets `visual: false`. Headless timing says nothing about real GPU performance and the report never claims it does.

## Traces and network
- `--trace retain-on-failure` (default): every context records a trace (screenshots and DOM snapshots, no sources) and keeps it as `<out>/<id>/<viewport>/trace.zip` only when that scenario-viewport failed. `on` keeps every trace (Playwright calls tracing every test "very performance heavy" [15]); `off` records none. In research a trace with screenshots and snapshots was 586 KB and took 71 ms to stop.
- Every scenario-viewport writes `network.json`: method, path (full URL for other origins), status, resource type, duration in ms, failure text, and whether it was external. No HAR is recorded; the trace holds full network detail for failures.
- Traces record typed text, so a value from `${state:...}` can appear in one. Traces stay in the gitignored evidence directory; nothing uploads them.

## Output
`<out>/summary.json`:

```json
{
  "schema": "dnw-drive/summary@1",
  "result": "fail",
  "exit": 1,
  "engine": {"version": "1.0.0", "playwright": "1.66.0", "browser": "chromium-headless-shell 160.0.8195.19", "platform": "linux"},
  "skill": ".claude/skills/verify-app",
  "base_url": "http://127.0.0.1:41237",
  "commit": "3f9c2e1a...", "dirty": false,
  "started": "2026-12-17T01:02:03Z", "ended": "2026-12-17T01:02:44Z",
  "seconds": 41.2, "budget_seconds": 60, "over_budget": false,
  "options": {"update_baselines": false, "no_visual": false, "trace": "retain-on-failure", "jobs": 4, "repeat": 1},
  "visual": "compared",
  "csp": "injected (9 documents)",
  "counts": {"scenarios": 9, "passed": 8, "failed": 1, "invalid": 0, "shots": 34, "visual_failed": 1,
             "problems": 0, "a11y_violations": 0, "baselines_written": 0},
  "scenarios": [
    {"id": "home-detail", "file": ".claude/skills/verify-app/scenarios/home-detail.yaml", "feature": "project-detail",
     "result": "fail", "runs": 1, "passed_runs": 0,
     "viewports": [
       {"name": "mobile", "width": 390, "height": 844, "result": "pass", "seconds": 3.9,
        "steps": [{"n": 1, "line": 4, "action": "goto", "status": "ok", "ms": 310}],
        "shots": [{"name": "overlay-open", "path": ".verify-evidence/drive-20261217T010203Z/home-detail/mobile/01-overlay-open.png",
                   "visual": "match", "diff_pixels": 0, "limit": 0, "baseline": ".claude/skills/verify-app/drive-baselines/home-detail/mobile-overlay-open.png"}],
        "problems": [], "a11y": {"violations": [], "path": ".verify-evidence/drive-20261217T010203Z/home-detail/mobile/a11y.json"},
        "network": ".verify-evidence/drive-20261217T010203Z/home-detail/mobile/network.json", "trace": null},
       {"name": "desktop", "result": "fail",
        "failure": {"kind": "visual", "step": 7, "line": 15, "message": "closed: 1904 pixels differ (limit 0)"},
        "trace": ".verify-evidence/drive-20261217T010203Z/home-detail/desktop/trace.zip"}
     ]}
  ],
  "allowed": [{"kind": "http", "rule": "/optional-asset/*", "reason": "...", "hits": 2}],
  "stale_allows": [],
  "baselines_written": [],
  "orphan_baselines": [],
  "notes": []
}
```

Scenarios are sorted by id, viewports by configured order, steps by number; every path is relative to the repo root; times are the only values that change between identical runs. The text report (stdout, or stderr with `--json`, which prints the summary on stdout) is failures first and bounded:

```
drive: FAIL  9 scenarios (8 pass, 1 fail)  41.2s (budget 60s)
  FAIL home-detail  desktop  shot closed (line 15): 1904 pixels differ (limit 0)
       diff: .verify-evidence/drive-20261217T010203Z/home-detail/desktop/02-closed.diff.png
       trace: .verify-evidence/drive-20261217T010203Z/home-detail/desktop/trace.zip
  ok   home-mobile  mobile  3 shots
  ...
summary: .verify-evidence/drive-20261217T010203Z/summary.json
```

At most 20 failure blocks print; the rest are counted with a pointer to the summary.

## Interactive session
For exploring before a scenario exists. `dnw-drive open <path> --base-url <url>` starts a session when none is running: a detached Node process holding one browser, one context (same options and checks as a run, default viewport `mobile`) and one page, listening on a Unix socket in a per-user directory of mode 0700 under `$TMPDIR` (a named pipe on Windows), with a random token from the session file (mode 0600) required on every request. Session state lives under `${XDG_STATE_HOME:-~/.local/state}/do-no-work/drive-sessions/<repo hash>-<name>/`; evidence under `.verify-evidence/drive-session-<name>-<UTC stamp>/`. `--session <name>` (default `default`) allows several. The session stops on `close`, after 15 idle minutes (`DNW_DRIVE_SESSION_IDLE` seconds), or when its browser crashes; it removes its socket and state when it stops.

- `snapshot [--depth <n>]` prints the page's accessibility tree from `page.ariaSnapshot({ mode: 'ai' })`, with `[ref=eN]` references, after a header line (`url`, `title`, viewport, problem count). Output is capped at 400 lines with a count of what was cut.
- Every action takes a target: a reference from the latest snapshot (`e12`) or a locator flag set (`--role button --name "Save"`, `--label`, `--text`, `--testid`, `--css`, `--nth`). References resolve with `page.getByRef()` against the latest snapshot only; a reference from an older snapshot, or after a navigation, exits 1 with `stale ref e12: take a new snapshot`. Nothing guesses.
- Each action prints one line (`ok click e12 (button "Open details")  url: /  problems: 0 (+0)`), and any new problems after it, so console errors show up the moment they happen. `--snapshot` on an action prints a fresh snapshot after it.
- `shot <name>` writes a capture (same capture rules, no baseline compare) and runs axe; `a11y` runs axe alone; `problems [--clear]` lists the problems so far; `viewport` switches size (390 then 1440 is the expected order).
- `save <file>` writes the successful actions as a scenario draft: refs become locators through `locator.normalize()`, mapped to the scenario's locator forms (role and name, label, test id, text, placeholder, CSS, `nth`); a locator that cannot be expressed fails `save` naming the action. Shots become `shot` steps, a `wait` becomes a `wait`. Snapshots, `problems` and `a11y` are not recorded. The draft is validated before it is written, never overwrites without `--force`, and the command reminds the caller that a scenario needs `expect` steps for the behaviour it proves.
- `close` stops the session and prints the evidence path and problem total.

## dnw-verify integration
- A verify skill's `scripts/drive.sh` is a few lines: source the skill's `env.sh` and `exec dnw-drive run --base-url "<base url>" --out "<run dir>/drive"`. Because the out directory is under `.verify-evidence/`, feat-41's runner copies the screenshots, diffs, traces and `summary.json` before cleanup.
- `dnw-verify` exports `DNW_VERIFY_RUN=<stamp>` to every step script, which makes `dnw-drive` refuse `--update-baselines` inside a receipt run.
- After evidence collection `dnw-verify` reads every `summary.json` under the kept evidence whose `schema` starts with `dnw-drive/`, in path order, and adds a `drive` list to the receipt: `{summary, result, visual, scenarios, passed, failed, shots, visual_failed, problems, a11y_violations, seconds}` per summary. A summary with an unknown schema version or bad JSON is listed with `result` `unreadable`. Any entry whose `result` is not `pass` fails the receipt even when the drive script exited 0, so a skill cannot swallow the engine's exit code. The printed summary gains `drive: PASS  9 scenarios, 34 shots, 0 problems, 0 a11y  (<summary path>)` per entry, with `, visual <visual value>` (for example `, visual skipped: darwin (baselines are Linux-only)`) after the shot count whenever `visual` is not `compared`, so a receipt from a Mac says it compared nothing. A `summary.json` with another schema is ignored.
- `dnw-verify --up [--skill <name>]` runs `launch` and `doctor` (each with the usual timeout, logs under `.claude/team/verify/up-<stamp>/`), reads the base URL from the last `READY url=<url>` token in launch's output (the convention both existing skills print), writes `.claude/team/verify/up.json` (skill, base URL, start time) and prints `up: <url>`. A failed launch or doctor, or no `READY url=`, runs cleanup and exits 1. `--up` while `up.json` exists exits 2. `dnw-verify --down` runs cleanup, removes `up.json` and exits with cleanup's status (1 when nothing is up). A `--feature` run while `up.json` exists exits 2 with `app is up from --up; run dnw-verify --down first`, so a receipt always launches from scratch.

## Engineer
- `bin/team-dispatch`'s default allowlist gains `Bash(dnw-drive:*)`, making exactly two `dnw-` entries (`dnw-verify`, `dnw-drive`) and still none that names a skill path or script. As with `dnw-verify`, this is not containment: the engineer already has `npm` and `npx`.
- `claude/agents/eng.md` gains a step before the receipt: when the repo has a verify skill, run `dnw-verify --up`, explore the changed feature with `dnw-drive` against the printed URL, add or extend a scenario under the skill's `scenarios/` that proves the change (starting from `dnw-drive save` if useful), make `dnw-drive list` pass and `dnw-drive run --only <id>` pass, `dnw-drive close`, `dnw-verify --down`, commit, then run the receipt. Never weaken a scenario, an `allow` list or a tolerance to get a pass. An intended visual change: `dnw-drive run --update-baselines --only <id>` (Linux only), commit the PNGs alone with a message saying why; after the receipt, run `dnw-drive baseline-diff` and paste its `## Baselines changed` block into the PR body. The PR will end `needs-human`; that is expected, not a failure to fix.
- `team-dispatch`'s finalisation adds the baselines check from "Baseline changes need a human" next to the `## Lessons` check.
- The `eng.md` body stays under the 120-line limit the agents test enforces.

## Flake control
- No retries anywhere; `--repeat` exists to prove a scenario stable before it is committed.
- Actions auto-wait for actionability; conditions poll until their timeout; time moves only on the fake clock.
- Every scenario-viewport gets a fresh context, a fixed viewport, device scale factor 1, a fixed locale, time zone and colour scheme. Fonts are awaited before every capture and captures must be stable twice in a row.
- A failure keeps its trace, so the fix starts from evidence: a missing condition, a mask for a dynamic region, or a real bug.

## Safety
- Loopback base URLs only; top-level navigation off the base origin is aborted and fails. An app that itself talks to a production backend from localhost is the skill's problem: its `doctor` must prove isolation (one existing skill already refuses to run unless its database is the throwaway container), and the rollout WPs require that.
- No credentials in scenarios. `${state:}` reads only throwaway values that `launch.sh` wrote; `${env:}` reads only names the skill lists. The engine never reads `.env*` files.
- `.mjs` scenarios are repo code run with the engine's privileges, the same trust as the repo's own tests.
- Paths from scenarios (`include`, `upload.files`, `${state:}`) must resolve inside the repo or the state directory; ids and shot names are restricted to `[a-z0-9-]` before they become file names.
- The engine and its fixtures carry nothing about any particular site; the rollout lives in each target repo.

## Testing
- `drive/test/*.test.mjs` run with `node --test` against a fixture site served on port 0 by `drive/test/fixtures/serve.mjs` (static pages plus per-route headers: a clean page, a console error, a CSP header and a blocked load, an injected-CSP case, an `eval` violation, a 404 asset, a 500 response, an uncaught exception, an `alert`, an image with no `alt`, a finite and an infinite CSS animation, a scroll-driven element, a WebGL canvas, a page whose pixels change on a query parameter, and a form). Real headless Chromium from the runtime; no other network.
- `tests/drive_install_test.sh` (bash, fake `node` and `npm` on `PATH`) covers the shim, key, `setup` arguments and atomic `READY`, staleness, `cygpath` on a faked `MINGW` `uname`, and the installers. `tests/drive_engine_test.sh` runs `node --test drive/test/` with `DNW_DRIVE_ENGINE` set to the checkout and `DNW_DRIVE_HOME` set to a built runtime; when no runtime exists it prints `SKIP drive engine: no runtime (run dnw-drive setup)` and exits 0, except under `CI`, where that is a `FAIL`.
- CI: the Ubuntu and macOS test jobs set up Node (pinned action), restore `DNW_DRIVE_HOME` from a cache keyed by `drive/package-lock.json`, run `bin/dnw-drive setup` with `DNW_DRIVE_ENGINE=drive`, then the usual `./tests/run-all.sh`. The Windows job, after `install.ps1 -NoDeps`, runs `dnw-drive setup`, `dnw-drive doctor` and the fixture smoke scenario through Git Bash. A test asserts the fixture suite finishes under 60 s.
- Each suite uses port 0 and its own temporary directories, so `run-all.sh`'s parallel suites never collide.
- Visual comparison and baseline-update tests run on the Ubuntu job; the macOS job asserts the automatic skip (shots `skipped`, the report line, the `visual` field) and the `--update-baselines` refusal. The platform test is a pure function, so both branches are also unit-tested everywhere without an override variable.

## Rollout
After WP5, WP7 and WP8 one work package per target repo, each a PR in that repo, under that repo's rules. The three are private, so this public plan names them by archetype; the owner has the mapping. In each: scenarios under the verify skill, `drive.sh` calling the engine, Linux baselines under `drive-baselines/` created with `--update-baselines` and reviewed by the owner in the PR (which ends `needs-human` by design), the existing per-repo CDP drive and screenshot scripts deleted once every check they made is covered by a scenario (one way to drive), the feature map's "Driving it" sections pointing at scenario ids, a `dnw-verify --feature` receipt in the PR's Proof, and the whole suite under 60 s. The concrete scenario lists are in `tasks.md`.

## Owner decisions (17 Dec 2026)
1. The unattended engineer may run `--update-baselines`. Any PR that adds or changes a baseline image ends `needs-human` and is never approved by an AI: baselines live only under the fixed glob `**/drive-baselines/**`, the engineer's PR body lists every changed baseline with before, after and diff evidence (`dnw-drive baseline-diff`), the dispatcher fails an engineer run whose PR does not, and the review policy puts the glob on feat-40's human floor (WP10, a separate PR after feat-40 merges).
2. Baselines are Linux-only. On macOS (and any other non-Linux platform) visual comparison is skipped automatically and every output says so: the report line, the summary's `visual` field and the receipt's `drive` line. It never passes silently as compared.

## Assumptions to confirm on the first live runs
- `dnw-drive setup` through Git Bash on Windows (not tested in research; the CI Windows job is the first proof).
- WebGL through SwiftShader in the macOS arm64 headless shell.
- Baselines written on one Linux host match on another Linux host with the same pinned browser (WSL and the team host), with the default zero-pixel limit. If not, the fix is a stated tolerance in `drive.yaml`, recorded in the rollout PR, not a silent one.
- Each rollout repo's full suite under 60 s on the owner's machine.

## Threats
- **An agent accepts its own regression** by updating baselines: the update is never automatic, is refused in CI, inside `dnw-verify` and off Linux, must be listed in the PR body with before, after and diff evidence, and puts the PR on the review policy's human floor, so no AI pass can approve it.
- **A baseline hidden outside the glob**: the engine reads and writes baselines only under `<skill>/drive-baselines/`, with no setting to move them, so every image it compares against is under the glob the dispatcher and the review policy check.
- **A drive script hides a failure** (`dnw-drive run ... || true`): the receipt fails on any drive summary that is not `pass`.
- **Allow lists grow to hide problems**: every entry needs a reason, hits are counted, unused entries are reported, and the list sits in a reviewed file.
- **Secrets in evidence**: values from `${state:}` are redacted from the summary and report but can appear in traces; traces stay local and are never committed or uploaded.
- **Prod by accident**: loopback only, no override; isolation behind the app is the skill's `doctor`'s job.
- **Supply chain**: exact pins, a committed lockfile with integrity hashes, `--ignore-scripts`, browsers from Playwright's CDN pinned by the Playwright version.

## Tradeoffs
- **YAML plus `.mjs` over JavaScript only**: less expressive, but one checkable vocabulary for agents and reviewers; the module hatch covers the rest and is visible in a diff as code.
- **Own visual diff over the runner**: about 200 lines to own, versus pulling in the runner's config, retries and reporters for one assertion.
- **Own session over `@playwright/cli`**: more code here, but one set of checks and one save format; worth revisiting once that CLI reaches 1.0.
- **Headless shell over full Chromium**: faster launch and a smaller download; it cannot show a window, and `dnw-drive trace` covers after-the-fact viewing.
- **Linux-only baselines in git without LFS**: one set to review per visual change, reviewable in a PR, but a Mac run proves no pixels and every visual change adds PNG bytes to history; viewport-sized shots by default (`full_page` is opt-in) keep that bounded.
- **Node in a bash repo**: the owner chose Playwright; the cost is confined to `drive/` and a runtime outside the repo, and the installers keep working without it (`--no-deps`).

## Sources
1. Playwright, "Library" (playwright.dev/docs/library), accessed 17 Dec 2026.
2. Playwright, `Page.screenshot` options in `playwright-core` 1.66.0 `types.d.ts`, released 10 Dec 2026.
3. Playwright, "Tracing" (playwright.dev/docs/api/class-tracing), accessed 17 Dec 2026.
4. Playwright release notes (playwright.dev/docs/release-notes): 1.45 clock, 1.59 `page.ariaSnapshot`, `locator.normalize`, 1.64 `page.getByRef` and refs in `ai` mode, 1.66 browser versions; accessed 17 Dec 2026.
5. npm registry, `playwright` 1.66.0, published 10 Dec 2026.
6. Playwright, `PageAssertions.toHaveScreenshot` (playwright.dev/docs/api/class-pageassertions), accessed 17 Dec 2026; comparator defaults read from `playwright-core` 1.66.0 source.
7. mapbox/pixelmatch v8.0.0 release (github.com/mapbox/pixelmatch/releases/tag/v8.0.0), 6 Oct 2026.
8. npm registry and README, `@axe-core/playwright` 4.14.1, published 24 Nov 2026; `axe-core` 4.14.1, 16 Nov 2026.
9. Playwright, "Accessibility testing" (playwright.dev/docs/accessibility-testing), accessed 17 Dec 2026.
10. Maestro, "Maestro Flows" (docs.maestro.dev/maestro-flows), accessed 17 Dec 2026.
11. npm registry and package README, `@playwright/cli` 0.1.26, published 10 Dec 2026.
12. Playwright, "Browsers" (playwright.dev/docs/browsers), accessed 17 Dec 2026; `playwright install chromium --dry-run` and download sizes checked against Playwright's CDN the same day.
13. Chromium, "SwiftShader" (chromium.googlesource.com/chromium/src/+/main/docs/gpu/swiftshader.md), accessed 17 Dec 2026.
14. Playwright, "Actionability" (playwright.dev/docs/actionability), accessed 17 Dec 2026.
15. Playwright, "Best practices" (playwright.dev/docs/best-practices), accessed 17 Dec 2026.
16. Playwright, "Retries" (playwright.dev/docs/test-retries), accessed 17 Dec 2026.

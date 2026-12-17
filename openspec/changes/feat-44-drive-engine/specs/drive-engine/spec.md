## ADDED Requirements

### Requirement: Runtime outside the repo
`dnw-drive setup` SHALL build the engine's runtime in `${DNW_DRIVE_HOME:-${XDG_DATA_HOME:-~/.local/share}/do-no-work/drive-runtime}/deps/<key>/`, where `<key>` is the first 16 hex characters of the SHA-256 of the installed engine's `package-lock.json` followed by its `src/runtime-deps.mjs`: it SHALL copy `package.json`, `package-lock.json` and `runtime-deps.mjs` into a temporary sibling directory, run `npm ci --ignore-scripts --no-audit --no-fund` there (adding `--offline` for `setup --offline`), install Chromium's headless shell with that runtime's own Playwright CLI into `<runtime>/browsers` (`PLAYWRIGHT_BROWSERS_PATH`) unless `--no-browser` is given, write `READY` last and only then move the directory into place. It SHALL keep the two newest `deps/*` entries and remove older ones, and remove `deps/*.tmp.<pid>` directories older than a day whose process is gone. It SHALL never run `--with-deps` or `sudo`. It SHALL exit 2 when `node` is missing or older than 22.12 or `npm` is missing, and 1 when a step failed. No tracked file in the repo SHALL be under a `node_modules` directory. Every command other than `setup`, `--help` and `--version` SHALL exit 2 with `runtime missing for this engine (key <key>); run dnw-drive setup` when `deps/<key>/READY` does not exist. `DNW_DRIVE_CHROME` SHALL replace the downloaded browser with the named executable.

#### Scenario: Setup from the lockfile
- **WHEN** `dnw-drive setup` runs with a fake `npm` and `node` on `PATH`
- **THEN** `npm` receives `ci --ignore-scripts --no-audit --no-fund` in a directory holding copies of `package.json` and `package-lock.json`, the browser install runs with `PLAYWRIGHT_BROWSERS_PATH` set to `<runtime>/browsers` and `--only-shell`, and `deps/<key>/READY` exists afterwards

#### Scenario: Setup on a ready runtime
- **WHEN** `dnw-drive setup` runs and `deps/<key>/READY` already exists
- **THEN** `npm` is not run, the browser step runs once (unless `--no-browser`), and the exit is 0

#### Scenario: Failed setup is not ready
- **WHEN** `npm ci` exits 1
- **THEN** `setup` exits 1, no `deps/<key>/` directory holds a `READY` file and `dnw-drive list` still exits 2 naming `dnw-drive setup`

#### Scenario: Engine changed under an old runtime
- **WHEN** the installed `package-lock.json` changes after a successful setup
- **THEN** `dnw-drive run` exits 2 with the new key in the message and launches no browser

#### Scenario: Old node
- **WHEN** `node --version` reports 20.18.0
- **THEN** `dnw-drive setup` exits 2 naming the required version and runs no `npm`

#### Scenario: Git Bash paths
- **WHEN** `uname` reports `MINGW64_NT` and `setup` runs
- **THEN** every path passed to `npm` and `node` was converted with `cygpath -w`

### Requirement: Local base URLs only
`dnw-drive run` and `dnw-drive open` SHALL take the base URL from `--base-url` or `DNW_DRIVE_BASE_URL` and SHALL exit 2 with `refusing non-local base URL` unless its scheme is `http` or `https` and its host is `127.0.0.1`, `::1` or `localhost`. There SHALL be no option that allows another host. A base URL that refuses connections SHALL exit 2 before any scenario runs. A top-level navigation away from the base origin during a run or session SHALL be aborted and recorded as an `off-origin` problem.

#### Scenario: Production URL refused
- **WHEN** `dnw-drive run --base-url https://example.com` runs
- **THEN** it exits 2 with `refusing non-local base URL` and launches no browser

#### Scenario: App not running
- **WHEN** the base URL is `http://127.0.0.1:<port>` and nothing listens on that port
- **THEN** it exits 2 naming the URL, and no summary claims a scenario ran

#### Scenario: Link leaves the origin
- **WHEN** a scenario clicks a link to another origin
- **THEN** the navigation is aborted, the scenario-viewport fails with an `off-origin` problem naming the URL, and the run exits 1

### Requirement: Scenario discovery
`dnw-drive list` and `dnw-drive run` SHALL find scenarios in `.claude/skills/verify-*/scenarios/` of the git repo containing the current directory, for a skill directory that holds a `SKILL.md`, or in the directory given by `--dir`. A scenario is a file `<id>.yaml`, `<id>.yml` or `<id>.mjs` with `<id>` matching `[a-z0-9][a-z0-9-]*`; files whose names start with `_` are fragments and SHALL NOT run on their own. With several verify skills and no `--skill <name>` the command SHALL exit 2 listing them. With no verify skill, or a skill without scenario files, it SHALL exit 3. `--only <id>` SHALL select scenarios by id and SHALL exit 2 for an id that does not exist.

#### Scenario: Scenarios listed
- **WHEN** `.claude/skills/verify-app/scenarios/` holds `home.yaml`, `gallery.mjs` and `_login.yaml`
- **THEN** `dnw-drive list` prints `home` and `gallery`, not `_login`, and exits 0

#### Scenario: No scenarios
- **WHEN** the repo has a verify skill with no `scenarios/` directory
- **THEN** `dnw-drive run --base-url http://127.0.0.1:<port>` exits 3

#### Scenario: Unknown id
- **WHEN** `--only checkout` names no scenario
- **THEN** the command exits 2 naming `checkout` and listing the ids it found

### Requirement: Scenario validation
The engine SHALL validate every selected scenario before running any: a YAML scenario SHALL be a mapping with only the keys `name`, `feature`, `viewports`, `clock`, `timeout` and `steps`; each step SHALL hold exactly one action key from the design's vocabulary plus only that action's extra keys and the modifiers `at`, `timeout` and `note`; a locator SHALL hold exactly one locator kind; a scenario with no `expect` and no `shot` step SHALL be invalid; `sleep`, a numeric `wait` and `wait.ms` SHALL be rejected with `no wall-clock waits: wait on a condition, or set clock and use advance`; `advance` without `clock` and a `media` step asking for reduced motion SHALL be invalid. Each error SHALL be printed as `<repo-relative file>:<line>:<col>: <message>` and SHALL suggest the closest valid key for an unknown key. `dnw-drive list` SHALL exit 1 when any scenario is invalid. In `run`, an invalid scenario SHALL be reported with result `invalid`, SHALL fail the run, and SHALL NOT stop valid scenarios from running.

#### Scenario: Typo in a key
- **WHEN** a step is `click: { rol: button, name: Save }`
- **THEN** `list` prints `<file>:<line>:<col>: unknown locator key 'rol' (did you mean 'role'?)` and exits 1

#### Scenario: Sleep rejected
- **WHEN** a step is `wait: 1500`
- **THEN** the error text is `no wall-clock waits: wait on a condition, or set clock and use advance`

#### Scenario: Two actions in one step
- **WHEN** a step holds both `click` and `fill`
- **THEN** the error names both keys and the step's line

#### Scenario: Scenario that proves nothing
- **WHEN** a scenario has only `goto` and `click` steps
- **THEN** it is invalid with `a scenario needs at least one expect or shot step`

#### Scenario: Invalid scenario beside valid ones
- **WHEN** one of three scenarios is invalid and `run` executes
- **THEN** the other two run, the summary lists the third with result `invalid` and its errors, and the run exits 1

### Requirement: Viewports and motion
Each scenario SHALL run once per selected viewport in the configured order, by default `mobile` (390x844, `isMobile`, `hasTouch`) then `desktop` (1440x900); a scenario without `viewports` SHALL run at every configured viewport not marked `default: false`. Each run SHALL use a new browser context with device scale factor 1, the configured locale, time zone and colour scheme, and `reducedMotion` set to `no-preference`. The engine SHALL never emulate `prefers-reduced-motion: reduce`. A step with `at` SHALL run only at the named viewports. A failing step SHALL stop its scenario at that viewport, mark the remaining steps `not-run`, and SHALL NOT stop the scenario's other viewports.

#### Scenario: Default order
- **WHEN** a scenario sets no `viewports` and no `drive.yaml` exists
- **THEN** the summary lists `mobile` 390x844 before `desktop` 1440x900 for it, and every shot exists for both

#### Scenario: Opt-in viewport
- **WHEN** `drive.yaml` adds `below-break` (999x900) with `default: false`, one scenario lists `viewports: [below-break, desktop]` and another lists none
- **THEN** the first runs at `desktop` then `below-break` in configured order, and the second runs at `mobile` and `desktop` only

#### Scenario: Motion stays on
- **WHEN** a fixture page reports `matchMedia('(prefers-reduced-motion: reduce)').matches` into the DOM
- **THEN** it is `false` at both viewports

#### Scenario: Width-specific failure
- **WHEN** a step fails only at `mobile`
- **THEN** the `mobile` entry is `fail` with that step's number and line, its later steps are `not-run`, and the `desktop` entry still ran all steps

### Requirement: Steps wait on conditions
Actions SHALL wait for their target to be actionable and `wait` and `expect` conditions SHALL poll (100, 250, 500, then every 1000 ms) until true or the step's timeout (10 s by default, `timeout` on the step or scenario, `timeouts.step` in `drive.yaml`). An action on a locator matching more than one element SHALL fail naming the count. A scenario with `clock` SHALL install Playwright's fake clock at that time, paused, before its first step, and `advance` SHALL move it with `clock.runFor`. The engine SHALL have no retry option and SHALL never re-run a failed step or scenario. `--repeat <n>` SHALL run each selected scenario n times, report `runs` and `passed_runs`, and fail the scenario when any run failed.

#### Scenario: Late element
- **WHEN** a fixture page adds a button 700 ms after load and the scenario clicks it with the default timeout
- **THEN** the step passes

#### Scenario: Ambiguous locator
- **WHEN** `click: { css: "button" }` matches 9 buttons
- **THEN** the step fails with a message naming 9 matches and suggesting `nth` or `within`

#### Scenario: Fake clock
- **WHEN** a scenario sets `clock: 2026-01-01T00:00:00Z` and a fixture page shows a banner after a 5 s timer
- **THEN** the banner is absent until `advance: 5000` and present after it, with no real five-second wait

#### Scenario: Repeat exposes a flake
- **WHEN** a scenario passes on two of three runs with `--repeat 3`
- **THEN** its summary entry has `runs` 3 and `passed_runs` 2, its result is `fail`, and the run exits 1

### Requirement: Page checks
For every page in a scenario's context the engine SHALL record as problems: console messages of type `error`; `securitypolicyviolation` events (enforced and report-only), collected by an init script; uncaught exceptions (`pageerror`); page crashes; dialogs (dismissed); responses with status 400 or more from any origin; failed requests other than `net::ERR_ABORTED`, which SHALL be listed as aborted without failing. Console lines that repeat a recorded HTTP failure or CSP violation SHALL be folded into that problem, not counted twice. Console warnings SHALL be listed and SHALL fail only when `console.fail_on` includes `warning`. Any problem not matched by an `allow` entry SHALL fail its scenario-viewport. Each `allow` entry SHALL require a non-empty `reason`; the summary SHALL list allowed problems with their reason and hit count, and list as `stale_allows` the entries that matched nothing in a run of every scenario and viewport.

#### Scenario: Console error
- **WHEN** a fixture page calls `console.error('boom')`
- **THEN** the scenario-viewport fails with a `console-error` problem whose text is `boom`, naming the step that was running

#### Scenario: CSP violation without a console line
- **WHEN** a fixture page served with `script-src 'self'` calls `eval`
- **THEN** a `csp` problem names the `script-src` directive and the run exits 1

#### Scenario: Missing asset counted once
- **WHEN** a page loads an image that answers 404
- **THEN** there is exactly one problem, `http-error` with status 404 and the path, and no separate `console-error` for it

#### Scenario: Allowed with a reason
- **WHEN** `drive.yaml` allows status 404 for `/optional/*` with a reason and a page requests `/optional/a.png`, which answers 404
- **THEN** the scenario passes and the summary's `allowed` list holds that entry with its reason and `hits` 1

#### Scenario: Allow without a reason
- **WHEN** an `allow` entry has no `reason`
- **THEN** validation fails naming the entry's line

#### Scenario: Unused allow
- **WHEN** an allow entry matches nothing in a full run
- **THEN** it is listed under `stale_allows`

### Requirement: CSP policy injection
When `csp.policy` is set in `drive.yaml`, the engine SHALL add it as a `Content-Security-Policy` header to document responses from the base origin that carry no such header, and SHALL NOT change a policy the server sent. The summary SHALL state `csp: server`, `csp: injected (<n> documents)` or `csp: none (no policy, violations cannot occur)`.

#### Scenario: Local static server without a policy
- **WHEN** the fixture server sends no CSP, `csp.policy` is `img-src 'self'` and a page loads an image from another origin
- **THEN** a `csp` problem names `img-src` and the summary says `csp: injected`

#### Scenario: Server policy wins
- **WHEN** the server sends its own CSP and `csp.policy` is also set
- **THEN** the document keeps the server's header and the summary says `csp: server`

### Requirement: Accessibility checks
At every `shot` step and every `a11y` step the engine SHALL run axe-core through `@axe-core/playwright` with the configured tags (default `wcag2a`, `wcag2aa`, `wcag21a`, `wcag21aa`, `wcag22aa`), limited to `within` when given. A violation whose impact is in `a11y.fail_on` (default `critical` and `serious`) and that no `a11y.allow` entry matches SHALL fail the scenario-viewport; other violations and incomplete results SHALL be listed without failing. Results SHALL be written to `a11y.json` beside that viewport's shots and deduplicated by rule and target.

#### Scenario: Image without alt text
- **WHEN** a fixture page has an `img` with no `alt` and the scenario takes a shot
- **THEN** the scenario-viewport fails naming rule `image-alt` and the image's selector, and `a11y.json` holds the violation

#### Scenario: Moderate issue listed
- **WHEN** the only violation has impact `moderate`
- **THEN** the scenario passes and the violation is listed in the summary

### Requirement: Stable screenshots with motion left on
A `shot` SHALL wait for `document.fonts.ready` and capture with `animations: 'disabled'`, `caret: 'hide'`, `scale: 'css'` and the shot's masks, repeating the capture after 0, 100, 250, 500 and then every 1000 ms until two consecutive captures are pixel-identical or `visual.stable_ms` (default 3000) has passed; the latter SHALL be status `unstable`, keep both captures and fail unless the shot sets `visual: false`. Animations SHALL be frozen only during the capture and SHALL keep running between captures. Captures SHALL be written to `<out>/<id>/<viewport>/<NN>-<shot>.png`, viewport-sized unless `full_page` is set.

#### Scenario: Infinite animation
- **WHEN** a fixture page runs an infinite CSS rotation and the scenario takes two shots 0 and 2 s of fake time apart
- **THEN** both shots are stable and identical, and the element's `getAnimations()[0].playState` is `running` between them

#### Scenario: Never settles
- **WHEN** a script changes a pixel on every animation frame and the shot has no mask
- **THEN** the shot is `unstable` with both captures kept, and the scenario fails

### Requirement: Visual comparison against Linux baselines
Baselines SHALL live only at `<skill>/drive-baselines/<id>/<viewport>-<shot>.png`, with no setting to move them. On Linux (`process.platform` `linux`), each shot whose `visual` is not `false` SHALL be compared with its baseline using pixelmatch with the configured `threshold` (default 0.1) and anti-aliased pixels excluded, and SHALL pass when the number of differing pixels is at most the limit: the smaller of `max_diff_pixels` and `max_diff_pixel_ratio` times the pixel count when both are set, the one that is set, otherwise 0. A different image size SHALL be `size-mismatch`. A missing baseline SHALL be `missing-baseline` and fail with a hint naming `--update-baselines`. On a failure the engine SHALL write `<NN>-<shot>.expected.png` and `<NN>-<shot>.diff.png` beside the capture. On any other platform the engine SHALL compare nothing, mark every shot `skipped`, set the summary's `visual` field to `skipped: <platform> (baselines are Linux-only)` and print `visual: skipped on <platform> (baselines are Linux-only)` directly under the report's first line, whether the run passes or fails. `--no-visual` SHALL do the same on Linux with `skipped: --no-visual`. Neither skip SHALL fail the run. The summary's `visual` field SHALL be `compared` only when comparisons ran.

#### Scenario: Matching baseline
- **WHEN** on Linux the baseline equals the capture
- **THEN** the shot is `match` with `diff_pixels` 0 and the summary's `visual` is `compared`

#### Scenario: One changed pixel
- **WHEN** on Linux the fixture page changes one pixel's colour and no limit is configured
- **THEN** the shot is `diff`, `.expected.png` and `.diff.png` exist beside the capture, and the run exits 1

#### Scenario: Stated tolerance
- **WHEN** `drive.yaml` sets `visual.max_diff_pixels: 50` and 12 pixels differ
- **THEN** the shot is `match`, and the summary records `diff_pixels` 12 and `limit` 50

#### Scenario: Run on macOS
- **WHEN** the run is on `darwin` and a baseline differs from the capture
- **THEN** every shot is `skipped`, the second report line is `visual: skipped on darwin (baselines are Linux-only)`, the summary's `visual` says the same, page and accessibility checks still ran, and the visual difference does not fail the run

#### Scenario: Explicit skip on Linux
- **WHEN** `--no-visual` is given on Linux
- **THEN** the summary's `visual` is `skipped: --no-visual` and the report says so

### Requirement: Explicit baseline updates
Only `dnw-drive run --update-baselines` SHALL write baselines. It SHALL exit 2 without running when `CI` is non-empty, when `DNW_VERIFY_RUN` is set, on any platform other than Linux (with `baselines are Linux-only; update them on Linux`), with `--repeat` above 1, or with `--no-visual`. It SHALL write a shot's capture as its baseline only when every step, page check and accessibility check of that scenario-viewport passed, and only when the baseline is missing (`created`) or differs beyond the limit (`updated`); shots of a failed scenario-viewport SHALL be `not-updated`. For each `updated` shot it SHALL keep the previous baseline as `<NN>-<shot>.before.png` and write `<NN>-<shot>.diff.png` beside the capture, and each `baselines_written` entry in the summary SHALL hold `baseline`, `status`, `before`, `after`, `diff` and `diff_pixels`. It SHALL never delete a baseline; after a run of every scenario and viewport it SHALL list baselines no shot produced under `orphan_baselines`. It SHALL rewrite `drive-baselines/BASELINES.json` with the engine, Playwright and browser versions, list every written file in the summary and report, and exit 0 only when nothing else failed. A run without the flag SHALL never write under `drive-baselines/`.

#### Scenario: Refused in CI
- **WHEN** `CI=true` and `--update-baselines` is given
- **THEN** the command exits 2 and no file under `drive-baselines/` changes

#### Scenario: Refused inside a receipt run
- **WHEN** `DNW_VERIFY_RUN` is set and `--update-baselines` is given
- **THEN** the command exits 2

#### Scenario: Refused off Linux
- **WHEN** `--update-baselines` is given on `darwin`
- **THEN** the command exits 2 with `baselines are Linux-only; update them on Linux` and launches no browser

#### Scenario: Update keeps before, after and diff
- **WHEN** a shot's baseline differs and the scenario otherwise passed
- **THEN** the baseline now holds the capture, `.before.png` holds the old baseline's bytes, `.diff.png` exists, and the summary's entry has status `updated` with all three paths and the pixel count

#### Scenario: Broken page not recorded
- **WHEN** a scenario-viewport has a console error and a changed shot
- **THEN** that shot is `not-updated`, its baseline is unchanged and the run exits 1

#### Scenario: Unchanged baseline untouched
- **WHEN** a capture matches its baseline within the limit
- **THEN** the baseline file's bytes and modification time are unchanged

#### Scenario: Plain run writes nothing
- **WHEN** a run without the flag has missing and differing baselines
- **THEN** `git status` shows no change under `drive-baselines/`

### Requirement: Baseline change report
`dnw-drive baseline-diff [--base <ref>]` SHALL report every committed change between the merge base of `<ref>` (default `origin/HEAD`) and `HEAD` to a path matching `**/drive-baselines/**`: for each it SHALL write the old file as `before`, the new file as `after` and, for a PNG present on both sides with the same size, a pixelmatch `diff` image, under `.verify-evidence/drive-baseline-diff-<UTC stamp>/`, and SHALL print a Markdown block headed `## Baselines changed` with one table row per path giving the path, the change (`added`, `modified`, `deleted`, `renamed from <path>`), the differing pixel count (or `size changed`, or `-`) and the before, after and diff paths (or `-`). With no change it SHALL print `no baseline changes`. It SHALL exit 2 when a file under `drive-baselines/` has uncommitted changes or a git command fails, and 0 whenever the report was produced. It SHALL need no browser.

#### Scenario: One modified, one added
- **WHEN** a branch modifies one baseline and adds another, both committed
- **THEN** the output starts `## Baselines changed`, has a `modified` row with a pixel count and three existing evidence paths and an `added` row with only an `after` path, and the exit is 0

#### Scenario: Deleted baseline
- **WHEN** a branch deletes a baseline
- **THEN** its row says `deleted` with a `before` path only

#### Scenario: Uncommitted change
- **WHEN** a baseline is modified but not committed
- **THEN** the command exits 2 naming the file and prints no table

#### Scenario: Nothing changed
- **WHEN** the branch touches no baseline
- **THEN** the output is `no baseline changes` and the exit is 0

### Requirement: Canvas and WebGL
The browser SHALL launch with `--use-gl=angle`, `--use-angle=swiftshader-webgl` and `--enable-unsafe-swiftshader`. The condition `canvas: not-blank` SHALL take an element screenshot of its target and pass when it holds at least `canvas.min_colors` (default 8) distinct colours. `dnw-drive doctor` SHALL create a WebGL context, print the renderer string, and fail when no context can be created.

#### Scenario: WebGL scene renders
- **WHEN** a fixture page draws a multicoloured WebGL scene without `preserveDrawingBuffer`
- **THEN** `canvas: not-blank` passes

#### Scenario: Blank canvas
- **WHEN** the canvas is cleared to one colour
- **THEN** `canvas: not-blank` fails naming the colour count and the minimum

#### Scenario: Doctor probe
- **WHEN** `dnw-drive doctor` runs on a machine with a ready runtime
- **THEN** it prints a `webgl` line with the renderer string and exits 0

### Requirement: Traces and network log
With `--trace retain-on-failure` (the default) every context SHALL record a Playwright trace with screenshots and snapshots, keep it as `<out>/<id>/<viewport>/trace.zip` only when that scenario-viewport failed, and discard it otherwise; `--trace on` SHALL keep every trace and `--trace off` SHALL record none. Every scenario-viewport SHALL write `network.json` listing each request's method, path (full URL for other origins), status, resource type, duration, failure text and whether it was external. `network.block_external: true` SHALL abort requests to other origins and list them as `blocked-external` without failing.

#### Scenario: Trace kept on failure only
- **WHEN** one scenario passes and another fails at `desktop`
- **THEN** only the failing scenario's `desktop` directory holds `trace.zip`, and the summary's `trace` field points at it

#### Scenario: Network log
- **WHEN** a page fetches `/api/items` and an image from another origin
- **THEN** `network.json` lists both with their statuses and marks the image `external`

### Requirement: Summary and exit codes
`dnw-drive run` SHALL write `<out>/summary.json` with `schema` `dnw-drive/summary@1` and the fields in the design (result, exit, engine versions, skill, base URL, commit, dirty, times, budget, options, `visual`, csp, counts, per-scenario and per-viewport steps, shots, problems, a11y, network, trace and failure, allowed, stale allows, baselines written, orphan baselines, notes), sorted deterministically, with every path relative to the repo root and `${state:}` and `${env:}` values replaced by their names. `--out` SHALL default to `.verify-evidence/drive-<UTC YYYYmmddTHHMMSSZ>/`. It SHALL print a failures-first text report of at most 20 failure blocks that ends with the summary path; `--json` SHALL print the summary on stdout and the report on stderr. It SHALL exit 0 when every selected scenario passed at every viewport, 1 when any failed or was invalid, 2 for usage and environment errors, 3 when there are no scenarios, and 130, 143 or 129 on `INT`, `TERM` or `HUP` after closing the browser and writing the summary with `result` `interrupted`. A run longer than `budget_seconds` (default 60) SHALL set `over_budget` and say so in the report without changing the exit code.

#### Scenario: Passing run
- **WHEN** every scenario passes
- **THEN** the exit is 0, the first report line starts `drive: PASS`, `summary.json` has `result` `pass`, and every path in it exists relative to the repo root

#### Scenario: Secret value redacted
- **WHEN** a scenario fills `${state:admin.key}` and the step fails
- **THEN** neither the summary, the report nor the session output contains the key's contents, and they show `«state:admin.key»`

#### Scenario: Interrupted
- **WHEN** the run receives `TERM` during a scenario
- **THEN** no browser process it started is left, `summary.json` has `result` `interrupted`, and the exit is 143

### Requirement: JavaScript scenario modules
A scenario file `<id>.mjs` SHALL export `scenario` (the YAML top-level keys except `steps`) and a default async function that receives `page`, `context`, `viewport`, `url`, `step`, `run`, `shot`, `expect` and `fail`. It SHALL run in the same context, with the same page checks, accessibility checks, capture and comparison rules and summary entries as a YAML scenario; `run` SHALL validate declarative steps exactly like a YAML file. An exception thrown by the module SHALL fail the step it occurred in, and the module SHALL have no means to switch a check off.

#### Scenario: Drag in a module
- **WHEN** a module drags the second list item above the first with `page.mouse` and calls `run([{ expect: { target: { css: "li:first-child" }, text: "Second" } }])`
- **THEN** the expectation appears as a step in the summary and passes

#### Scenario: Module cannot hide a console error
- **WHEN** a module's page logs `console.error`
- **THEN** the scenario-viewport fails exactly as a YAML scenario would

### Requirement: Values and paths from scenarios
`${state:<name>}` SHALL read only `.verify-evidence/.state/<name>` with `<name>` a plain file name, and `${env:<NAME>}` SHALL read only names listed under `env` in `drive.yaml`; a missing value SHALL fail its step. `include`, `upload.files` and `${state:}` SHALL resolve, after symlinks, inside the repo or the state directory, or fail validation. Scenario ids and shot names SHALL match `[a-z0-9][a-z0-9-]*`. The engine SHALL NOT read `.env` files.

#### Scenario: Unlisted variable
- **WHEN** a scenario uses `${env:API_TOKEN}` and `drive.yaml` does not list it
- **THEN** validation fails naming `API_TOKEN` and the step's line

#### Scenario: Path escape
- **WHEN** `upload.files` names `../../outside.png`
- **THEN** validation fails naming the path

### Requirement: Interactive session
`dnw-drive open` SHALL start a session when none with that name exists for the repo: a detached process holding one browser context (the run's context options and page checks) and one page, reachable only through a socket in a per-user directory of mode 0700 (a named pipe on Windows) with a per-session token stored in a file of mode 0600. The commands `goto`, `snapshot`, `click`, `tap`, `fill`, `type`, `press`, `hover`, `select`, `check`, `uncheck`, `upload`, `scroll`, `wait`, `shot`, `a11y`, `viewport`, `problems` and `close` SHALL act on it. `snapshot` SHALL print the accessibility tree from `page.ariaSnapshot({ mode: 'ai' })` with `[ref=eN]` references under a header with the URL, title, viewport and problem count, capped at 400 lines. A target SHALL be a reference from the latest snapshot, resolved with `page.getByRef()`, or a locator given by flags; a reference from an older snapshot or from before a navigation SHALL exit 1 with `stale ref <ref>: take a new snapshot`. Each action SHALL print one result line with the problem count and any new problems. A session SHALL stop on `close`, after 15 idle minutes (`DNW_DRIVE_SESSION_IDLE` seconds), or when its browser crashes, removing its socket and state. Commands with no running session, other than `open` and `sessions`, SHALL exit 2.

#### Scenario: Explore by reference
- **WHEN** an agent runs `open / --base-url <fixture>`, `snapshot`, then `click e3` for the button the snapshot labelled `e3`
- **THEN** the click acts on that button and prints `ok click e3 (button "<name>")` with the problem count

#### Scenario: Stale reference
- **WHEN** the agent navigates and then uses a reference from the snapshot taken before the navigation
- **THEN** the command exits 1 with `stale ref`, and nothing is clicked

#### Scenario: Problems as they happen
- **WHEN** a click makes the page log a console error
- **THEN** that action's output names the new `console-error`, and `problems` lists it

#### Scenario: No orphan browser
- **WHEN** the session is idle for longer than `DNW_DRIVE_SESSION_IDLE`
- **THEN** its process and browser have exited and its socket file is gone

### Requirement: Scenario drafts from a session
`dnw-drive save <file>` SHALL write the session's successful actions as a YAML scenario, converting each reference with `locator.normalize()` to a role-and-name, label, placeholder, test id, text, CSS or `nth` locator, and SHALL fail naming the action when a locator cannot be expressed in the scenario format. Shots SHALL become `shot` steps; snapshots, `problems` and `a11y` calls SHALL NOT be recorded. The draft SHALL pass validation before it is written, SHALL NOT overwrite an existing file without `--force`, and SHALL never contain a reference or a coordinate.

#### Scenario: Draft from exploration
- **WHEN** the agent opened `/`, clicked a button by reference, took shot `open` and ran `save scenarios/detail.yaml`
- **THEN** the file holds `goto: /`, a `click` with the button's role and name, and `shot: open`, and `dnw-drive list` accepts it

#### Scenario: Existing file kept
- **WHEN** `scenarios/detail.yaml` exists and `save` runs without `--force`
- **THEN** it exits 1 and the file is unchanged

### Requirement: Engine doctor
With a ready runtime, `dnw-drive doctor` SHALL print one line each for the node version, the runtime key, the Playwright version, the browser executable and version (warning when `DNW_DRIVE_CHROME` names a browser other than the revision Playwright was built for), a headless launch, and the WebGL renderer, and SHALL exit 0 when every check passed and 1 otherwise. Without one it SHALL exit 2 like every other command that needs the runtime.

#### Scenario: Healthy machine
- **WHEN** the runtime is ready and the browser launches with WebGL
- **THEN** every line is `ok` and the exit is 0

#### Scenario: Missing runtime
- **WHEN** no runtime is ready
- **THEN** `dnw-drive doctor` exits 2 with the `dnw-drive setup` message, like every other command that needs the runtime

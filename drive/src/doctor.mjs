import { readFile } from 'node:fs/promises';
import path from 'node:path';

export const WEBGL_ARGS = ['--use-gl=angle', '--use-angle=swiftshader-webgl', '--enable-unsafe-swiftshader'];

const MIN_MAJOR = 22;
const MIN_MINOR = 12;
const SHELL = 'chromium-headless-shell';
const NAME_WIDTH = 10;

export function nodeVersionOk(version) {
  const match = /^v?(\d+)\.(\d+)/.exec(version);
  if (!match) return false;
  const major = Number(match[1]);
  const minor = Number(match[2]);
  return major > MIN_MAJOR || (major === MIN_MAJOR && minor >= MIN_MINOR);
}

export function missingLibraries(text) {
  const found = [];
  const patterns = [/error while loading shared libraries: (lib[^\s:]+)/g, /^\s*(lib[\w.+-]+\.so[\w.]*)\s*$/gm];
  for (const pattern of patterns) {
    for (const match of text.matchAll(pattern)) {
      if (!found.includes(match[1])) found.push(match[1]);
    }
  }
  return found;
}

function createReport(write) {
  let failed = false;
  return {
    line(status, name, detail) {
      if (status === 'fail') failed = true;
      write(`${status.padEnd(4)} ${name.padEnd(NAME_WIDTH)} ${detail}`);
    },
    note(text) {
      write(`${' '.repeat(5 + NAME_WIDTH + 1)}${text}`);
    },
    failed: () => failed,
  };
}

async function readJson(file) {
  return JSON.parse(await readFile(file, 'utf8'));
}

async function runtimeFacts(depsDir) {
  const modules = path.join(depsDir, 'node_modules');
  const pkg = await readJson(path.join(modules, 'playwright', 'package.json'));
  const registry = await readJson(path.join(modules, 'playwright-core', 'browsers.json'));
  const shell = registry.browsers.find((entry) => entry.name === SHELL);
  if (!shell) throw new Error(`${SHELL} is not listed in playwright-core's browsers.json`);
  return { playwright: pkg.version, expected: shell.browserVersion };
}

function launchHints(message) {
  const hints = [];
  const libraries = missingLibraries(message);
  if (libraries.length > 0) {
    hints.push(`missing system libraries: ${libraries.join(' ')}; install them with your package manager`);
  }
  if (message.includes("Executable doesn't exist")) {
    hints.push('the browser is not downloaded: run dnw-drive setup');
  }
  return hints;
}

async function launch(chromium, env) {
  const options = { headless: true, args: WEBGL_ARGS };
  if (env.DNW_DRIVE_CHROME) options.executablePath = env.DNW_DRIVE_CHROME;
  return chromium.launch(options);
}

function reportBrowser(report, browser, env, facts) {
  const version = browser.version();
  const label = env.DNW_DRIVE_CHROME || SHELL;
  if (version === facts.expected) {
    report.line('ok', 'browser', `${label} ${version}`);
    return;
  }
  report.line('warn', 'browser', `${label} ${version} (Playwright ${facts.playwright} is built for ${facts.expected})`);
}

async function rendererOf(browser) {
  const page = await browser.newPage();
  return page.evaluate(() => {
    const gl = document.createElement('canvas').getContext('webgl2') ?? document.createElement('canvas').getContext('webgl');
    if (!gl) return null;
    const info = gl.getExtension('WEBGL_debug_renderer_info');
    return gl.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : gl.RENDERER);
  });
}

async function reportWebgl(report, browser) {
  const renderer = await rendererOf(browser);
  if (renderer) report.line('ok', 'webgl', renderer);
  else report.line('fail', 'webgl', 'unavailable');
}

async function reportLaunch(report, deps, env, facts) {
  let browser;
  try {
    browser = await launch(deps.chromium, env);
  } catch (error) {
    const lines = String(error.message).split('\n');
    report.line('fail', 'launch', lines[0]);
    for (const hint of launchHints(error.message)) report.note(hint);
    report.line('fail', 'webgl', 'not checked: the browser did not launch');
    return;
  }
  try {
    reportBrowser(report, browser, env, facts);
    report.line('ok', 'launch', 'headless');
    await reportWebgl(report, browser);
  } finally {
    await browser.close();
  }
}

export async function runDoctor(deps, env, write, options = {}) {
  const report = createReport(write);
  const nodeVersion = options.nodeVersion ?? process.versions.node;
  if (nodeVersionOk(nodeVersion)) report.line('ok', 'node', nodeVersion);
  else report.line('fail', 'node', `${nodeVersion} (22.12 or later is required)`);
  const depsDir = env.DNW_DRIVE_DEPS;
  report.line('ok', 'runtime', path.basename(depsDir));
  let facts;
  try {
    facts = await runtimeFacts(depsDir);
  } catch (error) {
    report.line('fail', 'playwright', `cannot read the runtime: ${error.message}`);
    report.note('run dnw-drive setup');
    return 1;
  }
  report.line('ok', 'playwright', facts.playwright);
  await reportLaunch(report, deps, env, facts);
  return report.failed() ? 1 : 0;
}

export async function doctorCommand({ args, env, deps, out, err }) {
  if (args.length > 0) {
    err(`dnw-drive: doctor takes no arguments (got ${args.join(' ')})`);
    return 2;
  }
  return runDoctor(deps, env, out);
}

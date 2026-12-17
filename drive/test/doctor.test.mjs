import { test } from 'node:test';
import assert from 'node:assert/strict';
import { mkdir, mkdtemp, writeFile } from 'node:fs/promises';
import { tmpdir } from 'node:os';
import path from 'node:path';
import { WEBGL_ARGS, missingLibraries, nodeVersionOk, runDoctor } from '../src/doctor.mjs';

const RUNTIME_ID = 'abcdef0123456789';
const SWIFTSHADER = 'ANGLE (Google, Vulkan 1.3.0 (SwiftShader Device (Subzero)), SwiftShader driver)';

async function runtimeDir({ playwright = '1.66.0', browserVersion = '160.0.8195.19' } = {}) {
  const root = await mkdtemp(path.join(tmpdir(), 'dnw-doctor-'));
  const deps = path.join(root, 'deps', RUNTIME_ID);
  await mkdir(path.join(deps, 'node_modules', 'playwright'), { recursive: true });
  await mkdir(path.join(deps, 'node_modules', 'playwright-core'), { recursive: true });
  await writeFile(path.join(deps, 'node_modules', 'playwright', 'package.json'), JSON.stringify({ version: playwright }));
  await writeFile(
    path.join(deps, 'node_modules', 'playwright-core', 'browsers.json'),
    JSON.stringify({ browsers: [{ name: 'chromium-headless-shell', revision: '1259', browserVersion }] }),
  );
  return deps;
}

function fakeChromium({ version = '160.0.8195.19', renderer = SWIFTSHADER, launchError = null } = {}) {
  const seen = { launches: [], closed: 0 };
  const chromium = {
    async launch(options) {
      seen.launches.push(options);
      if (launchError) throw launchError;
      return {
        version: () => version,
        newPage: async () => ({ evaluate: async () => renderer }),
        close: async () => {
          seen.closed += 1;
        },
      };
    },
  };
  return { chromium, seen };
}

async function doctor({ chromium, env = {}, nodeVersion = '24.1.0', options = {} }) {
  const deps = await runtimeDir(options);
  const lines = [];
  const code = await runDoctor({ chromium }, { DNW_DRIVE_DEPS: deps, ...env }, (line) => lines.push(line), { nodeVersion });
  return { code, lines, text: lines.join('\n') };
}

test('nodeVersionOk accepts 22.12 and later only', () => {
  assert.equal(nodeVersionOk('22.12.0'), true);
  assert.equal(nodeVersionOk('v24.1.0'), true);
  assert.equal(nodeVersionOk('25.8.1'), true);
  assert.equal(nodeVersionOk('22.11.9'), false);
  assert.equal(nodeVersionOk('20.18.0'), false);
  assert.equal(nodeVersionOk('garbage'), false);
  assert.equal(nodeVersionOk(''), false);
});

test('missingLibraries lists each shared library once, in order', () => {
  const text = [
    'error while loading shared libraries: libnss3.so: cannot open shared object file',
    'error while loading shared libraries: libatk-1.0.so.0: cannot open shared object file',
    'error while loading shared libraries: libnss3.so: cannot open shared object file',
  ].join('\n');
  assert.deepEqual(missingLibraries(text), ['libnss3.so', 'libatk-1.0.so.0']);
  assert.deepEqual(missingLibraries('Target page, context or browser has been closed'), []);
});

test('a healthy machine prints ok lines and exits 0', async () => {
  const { chromium, seen } = fakeChromium();
  const { code, lines } = await doctor({ chromium });
  assert.equal(code, 0);
  assert.match(lines[0], /^ok +node +24\.1\.0$/);
  assert.match(lines[1], new RegExp(`^ok +runtime +${RUNTIME_ID}$`));
  assert.match(lines[2], /^ok +playwright +1\.66\.0$/);
  assert.match(lines[3], /^ok +browser +chromium-headless-shell 160\.0\.8195\.19$/);
  assert.match(lines[4], /^ok +launch +headless$/);
  assert.match(lines[5], /^ok +webgl +ANGLE .*SwiftShader/);
  assert.equal(lines.length, 6);
  assert.equal(seen.launches.length, 1);
  assert.deepEqual(seen.launches[0].args, WEBGL_ARGS);
  assert.equal(seen.launches[0].headless, true);
  assert.equal('executablePath' in seen.launches[0], false);
  assert.equal(seen.closed, 1);
});

test('the three software WebGL flags are passed', () => {
  assert.deepEqual(WEBGL_ARGS, ['--use-gl=angle', '--use-angle=swiftshader-webgl', '--enable-unsafe-swiftshader']);
});

test('a node older than 22.12 fails the node line', async () => {
  const { chromium } = fakeChromium();
  const { code, lines } = await doctor({ chromium, nodeVersion: '20.18.0' });
  assert.equal(code, 1);
  assert.match(lines[0], /^fail +node +20\.18\.0 .*22\.12/);
});

test('DNW_DRIVE_CHROME is passed as the executable and a different version warns', async () => {
  const { chromium, seen } = fakeChromium({ version: '150.0.7000.1' });
  const { code, lines } = await doctor({ chromium, env: { DNW_DRIVE_CHROME: '/opt/chrome/chrome' } });
  assert.equal(code, 0);
  assert.equal(seen.launches[0].executablePath, '/opt/chrome/chrome');
  assert.match(lines[3], /^warn +browser +\/opt\/chrome\/chrome 150\.0\.7000\.1 .*160\.0\.8195\.19/);
});

test('DNW_DRIVE_CHROME at the expected version is ok', async () => {
  const { chromium } = fakeChromium();
  const { code, lines } = await doctor({ chromium, env: { DNW_DRIVE_CHROME: '/opt/chrome/chrome' } });
  assert.equal(code, 0);
  assert.match(lines[3], /^ok +browser +\/opt\/chrome\/chrome 160\.0\.8195\.19$/);
});

test('no WebGL context fails the webgl line', async () => {
  const { chromium, seen } = fakeChromium({ renderer: null });
  const { code, lines } = await doctor({ chromium });
  assert.equal(code, 1);
  assert.match(lines[5], /^fail +webgl +unavailable$/);
  assert.equal(seen.closed, 1);
});

test('a launch that cannot load shared libraries names them', async () => {
  const error = new Error(
    'browserType.launch: Target closed\n[pid=1][err] error while loading shared libraries: libnss3.so: cannot open shared object file\n' +
      '[pid=1][err] error while loading shared libraries: libatk-1.0.so.0: cannot open shared object file',
  );
  const { chromium } = fakeChromium({ launchError: error });
  const { code, text } = await doctor({ chromium });
  assert.equal(code, 1);
  assert.match(text, /^fail +launch +browserType\.launch: Target closed$/m);
  assert.match(text, /missing system libraries: libnss3\.so libatk-1\.0\.so\.0/);
  assert.match(text, /^fail +webgl +not checked/m);
  assert.doesNotMatch(text, /sudo|with-deps/);
});

test('a browser that was never downloaded points at setup', async () => {
  const error = new Error("browserType.launch: Executable doesn't exist at /x/chrome-headless-shell\nrun npx playwright install");
  const { chromium } = fakeChromium({ launchError: error });
  const { code, text } = await doctor({ chromium });
  assert.equal(code, 1);
  assert.match(text, /run dnw-drive setup/);
});

test('an unreadable Playwright install fails its line with the reason', async () => {
  const { chromium } = fakeChromium();
  const lines = [];
  const code = await runDoctor({ chromium }, { DNW_DRIVE_DEPS: path.join(tmpdir(), 'dnw-doctor-missing', RUNTIME_ID) }, (l) => lines.push(l), {
    nodeVersion: '24.1.0',
  });
  assert.equal(code, 1);
  assert.match(lines.join('\n'), /^fail +playwright +cannot read .*ENOENT/m);
});

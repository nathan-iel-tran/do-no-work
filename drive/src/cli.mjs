import path from 'node:path';
import { pathToFileURL } from 'node:url';

const COMMANDS = {
  doctor: async () => (await import('./doctor.mjs')).doctorCommand,
};

const io = {
  out: (line) => process.stdout.write(`${line}\n`),
  err: (line) => process.stderr.write(`${line}\n`),
};

function loadDeps(env) {
  return import(pathToFileURL(path.join(env.DNW_DRIVE_DEPS, 'runtime-deps.mjs')).href);
}

async function main(argv, env) {
  const [name, ...args] = argv;
  if (!name || !Object.hasOwn(COMMANDS, name)) {
    io.err(`dnw-drive: unknown command: ${name ?? ''} (see dnw-drive --help)`);
    return 2;
  }
  if (!env.DNW_DRIVE_DEPS) {
    io.err('dnw-drive: DNW_DRIVE_DEPS is not set; run the engine through the dnw-drive command');
    return 2;
  }
  const command = await COMMANDS[name]();
  return command({ args, env, deps: await loadDeps(env), out: io.out, err: io.err });
}

try {
  process.exitCode = await main(process.argv.slice(2), process.env);
} catch (error) {
  io.err(`dnw-drive: internal error: ${error.stack ?? error}`);
  process.exitCode = 2;
}

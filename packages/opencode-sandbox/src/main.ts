import { type ChildProcess, spawn } from "node:child_process";
import { readdirSync, readFileSync, rmSync } from "node:fs";
import { constants } from "node:os";
import { delimiter, join, resolve } from "node:path";
import { createFolder, findOpencode } from "./folder.ts";
import { stopProcesses } from "./processes.ts";
import { exitOf, type Launch, startServer } from "./server.ts";

interface Options {
  readonly setup: string | undefined;
  readonly serve: boolean;
  readonly keep: boolean;
  readonly command: string;
  readonly args: readonly string[];
}

const report = (message: string): void => console.error(`opencode-sandbox: ${message}`);
const messageOf = (error: unknown): string => (error instanceof Error ? error.message : String(error));

function parseOptions(given: readonly string[]): Options | undefined {
  const rest = [...given];
  let setup: string | undefined;
  let serve = false;
  let keep = false;
  while (rest[0]?.startsWith("--")) {
    const option = rest.shift();
    if (option === "--serve") serve = true;
    else if (option === "--keep") keep = true;
    else if (option === "--setup" && rest[0]) setup = resolve(rest.shift() ?? "");
    else return undefined;
  }
  const [command, ...args] = rest;
  return command === undefined ? undefined : { setup, serve, keep, command, args };
}

async function run({ setup, serve, command, args }: Options, folder: string, launch: Launch): Promise<number> {
  if (setup !== undefined && (await exitOf(launch(process.execPath, [setup], { stdio: "inherit" }))) !== 0)
    throw new Error("the setup failed");
  if (serve) await startServer(folder, launch);
  const child = launch(command, args, { stdio: "inherit" });
  try {
    const end = await exitOf(child);
    return typeof end === "number" ? end : 128 + constants.signals[end];
  } catch (error) {
    report(`cannot run ${command}: ${messageOf(error)}`);
    return 127;
  }
}

function firstLine(file: string): string {
  try {
    return readFileSync(file, "utf8").split("\n")[0]?.trim() ?? "";
  } catch {
    return "";
  }
}

function pidsFromFiles(folder: string): readonly number[] {
  return readdirSync(folder)
    .filter((name) => name.endsWith(".pid"))
    .flatMap((name) => {
      const file = join(folder, name);
      const line = firstLine(file);
      if (/^[1-9]\d*$/.test(line)) return [Number(line)];
      report(`${file} holds no process identifier`);
      return [];
    });
}

async function cleanUp(folder: string, keep: boolean, running: ReadonlySet<ChildProcess>): Promise<void> {
  const started = new Set([...running].flatMap((child) => child.pid ?? []));
  try {
    const left = await stopProcesses(folder, { started, named: new Set(pidsFromFiles(folder)) });
    if (left.size > 0) report(`could not stop: ${[...left].join(" ")}`);
  } finally {
    if (keep) report(`kept ${folder}`);
    else rmSync(folder, { recursive: true, force: true, maxRetries: 3 });
  }
}

async function main(): Promise<number> {
  const options = parseOptions(process.argv.slice(2));
  if (options === undefined) {
    report("usage: main.ts [--setup <file>] [--serve] [--keep] <command...>");
    return 2;
  }
  const path = process.env.PATH ?? "";
  const realOpencode = findOpencode(path);
  if (realOpencode === undefined) {
    report("opencode is not on PATH");
    return 1;
  }

  const interruption = new AbortController();
  const interrupted = new Promise<number>((resolve) => {
    for (const name of ["SIGHUP", "SIGINT", "SIGTERM"] as const)
      process.on(name, () => {
        interruption.abort();
        resolve(128 + constants.signals[name]);
      });
  });

  const folder = createFolder(realOpencode);
  const environment = {
    ...process.env,
    TRACKER_SANDBOX: folder,
    PATH: [join(folder, "bin"), path].join(delimiter),
  };
  const running = new Set<ChildProcess>();
  const launch: Launch = (command, args, options) => {
    interruption.signal.throwIfAborted();
    const child = spawn(command, args, { ...options, env: environment });
    running.add(child);
    child.once("exit", () => running.delete(child));
    return child;
  };

  const finished = run(options, folder, launch).catch((error: unknown) => {
    if (!interruption.signal.aborted) report(messageOf(error));
    return 1;
  });
  const status = await Promise.race([interrupted, finished]);
  try {
    await cleanUp(folder, options.keep, running);
  } catch (error) {
    report(`the clean-up of ${folder} failed: ${messageOf(error)}`);
    return status === 0 ? 1 : status;
  }
  return status;
}

process.exit(await main());

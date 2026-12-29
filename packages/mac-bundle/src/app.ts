import { type ChildProcess, spawn } from "node:child_process";
import { constants } from "node:os";
import { assembleBundle, type Dependencies } from "./bundle.ts";
import type { Configuration } from "./parts.ts";

export type Exit = number | NodeJS.Signals;

export interface App {
  readonly exit: Promise<Exit>;
  readonly stop: (signal: NodeJS.Signals) => void;
}

export interface Host {
  readonly start: (executable: string) => App;
  readonly onInterrupt: (handler: (signal: NodeJS.Signals) => void) => void;
}

const exitStatus = (exit: Exit): number => (typeof exit === "number" ? exit : 128 + constants.signals[exit]);

function launchExecutable(executable: string): App {
  const child: ChildProcess = spawn(executable, [], { stdio: "inherit" });
  const exit = new Promise<Exit>((resolve, reject) => {
    child.once("error", reject);
    child.once("exit", (code, signal) => resolve(code ?? signal ?? 1));
  });
  return { exit, stop: (signal) => child.kill(signal) };
}

export const systemHost: Host = {
  start: launchExecutable,
  onInterrupt: (handler) => {
    for (const name of ["SIGHUP", "SIGINT", "SIGTERM"] as const) process.on(name, () => handler(name));
  },
};

export async function runApp(
  configuration: Configuration,
  appFolder: string,
  dependencies: Dependencies,
  host: Host,
): Promise<number> {
  const { executablePath } = assembleBundle(configuration, appFolder, dependencies);
  let app: App | undefined;
  let interruption: NodeJS.Signals | undefined;
  host.onInterrupt((signal) => {
    app?.stop(interruption === undefined ? signal : "SIGKILL");
    interruption ??= signal;
  });
  app = host.start(executablePath);
  const exit = await app.exit;
  return interruption === undefined ? exitStatus(exit) : exitStatus(interruption);
}

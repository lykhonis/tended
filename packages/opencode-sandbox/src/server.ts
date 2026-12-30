import type { ChildProcess, SpawnOptions } from "node:child_process";
import { randomBytes } from "node:crypto";
import { once } from "node:events";
import { closeSync, openSync, readFileSync, writeFileSync } from "node:fs";
import { createServer } from "node:net";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { registerServer, writeServerFile } from "./server-file.ts";

const startMilliseconds = 30_000;
const pollMilliseconds = 200;

export type Launch = (command: string, args: readonly string[], options: SpawnOptions) => ChildProcess;

export async function exitOf(child: ChildProcess): Promise<number | NodeJS.Signals> {
  return new Promise((resolve, reject) => {
    child.once("error", reject);
    child.once("exit", (code, signal) => resolve(signal ?? code ?? 0));
  });
}

async function freePort(): Promise<number> {
  const probe = createServer().listen(0, "127.0.0.1");
  await once(probe, "listening");
  const address = probe.address();
  probe.close();
  if (address === null || typeof address === "string") throw new Error("no free port on 127.0.0.1");
  return address.port;
}

export async function startServer(folder: string, launch: Launch): Promise<void> {
  const opencode = join(folder, "bin", "opencode");
  const log = join(folder, "server.log");
  const port = await freePort();
  const address = { url: `http://127.0.0.1:${port}`, password: randomBytes(24).toString("hex") };
  writeServerFile(folder, address);

  const output = openSync(log, "w");
  const server = launch(opencode, ["serve", "--hostname", "127.0.0.1", "--port", String(port)], {
    stdio: ["ignore", output, output],
  });
  closeSync(output);
  let ended = false;
  const markEnded = () => {
    ended = true;
  };
  exitOf(server).then(markEnded, markEnded);
  writeFileSync(join(folder, "server.pid"), `${server.pid}\n`);

  const deadline = performance.now() + startMilliseconds;
  while (!ended && performance.now() < deadline) {
    const request = launch(opencode, ["api", "session.list"], {
      stdio: "ignore",
      timeout: Math.ceil(deadline - performance.now()),
      killSignal: "SIGKILL",
    });
    if ((await exitOf(request)) === 0) return registerServer(folder, address, server.pid);
    if (!ended) await sleep(pollMilliseconds);
  }
  process.stderr.write(readFileSync(log));
  throw new Error(`the server did not answer within ${startMilliseconds / 1000} s, or stopped`);
}

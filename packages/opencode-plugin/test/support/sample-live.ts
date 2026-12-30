import { randomBytes } from "node:crypto";
import { existsSync } from "node:fs";
import { join } from "node:path";
import { setTimeout as sleep } from "node:timers/promises";
import { openSpool, systemFiles } from "../../src/spool.ts";
import { sandboxFolder } from "./model-setup.ts";
import { playSessions } from "./sample-sessions.ts";

const playMilliseconds = 30 * 60_000;
const appStartMinutes = 10;

const support = join(sandboxFolder(), "app-support");
// The app is built after the setup, and makes this file at its start.
const appLock = join(support, "app.lock");
const waitEndsAt = Date.now() + appStartMinutes * 60_000;
while (!existsSync(appLock)) {
  if (Date.now() > waitEndsAt) throw new Error(`the app made no ${appLock} within ${appStartMinutes} minutes`);
  await sleep(500);
}

const spool = openSpool({
  directory: join(support, "spool"),
  part: "server",
  processID: process.pid,
  now: Date.now,
  randomBytes,
  files: systemFiles,
});
await playSessions({ now: Date.now, write: spool.write }, AbortSignal.timeout(playMilliseconds));
spool.close();

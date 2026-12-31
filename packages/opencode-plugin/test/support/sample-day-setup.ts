import { fork } from "node:child_process";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import manifest from "../../package.json" with { type: "json" };
import { copyPlugin } from "../../tools/copy-plugin.ts";
import { sandboxFolder, setUp, writeJSON } from "./model-setup.ts";

const minute = 60_000;
const hour = 60 * minute;

const activeMinutesOfTenByHalfHour = [
  1, 3, 6, 8, 10, 10, 7, 9, 10, 5, 2, 0, 0, 3, 6, 9, 10, 10, 8, 4, 7, 9, 5, 2, 0, 0, 3, 6, 9, 7, 4, 2,
];

function startOfWork(now: Date): number {
  const midnight = new Date(now).setHours(0, 0, 0, 0);
  const seven = new Date(now).setHours(7, 0, 0, 0);
  const earlyEnoughToShowSomething = now.getTime() - 6 * hour;
  return Math.max(midnight, Math.min(seven, earlyEnoughToShowSomething));
}

function inputMinutes(now: Date): readonly number[] {
  const start = startOfWork(now);
  return activeMinutesOfTenByHalfHour.flatMap((active, halfHour) =>
    Array.from({ length: 30 }, (_, index) => ({ at: start + (halfHour * 30 + index) * minute, index }))
      .filter(({ at, index }) => (index * 7) % 10 < active && at < now.getTime() - minute)
      .map(({ at }) => at),
  );
}

function writeSampleDay(spool: string, now: Date): void {
  const lines = inputMinutes(now).map((at) =>
    JSON.stringify({
      v: 1,
      id: `input-${at / minute}`,
      source: "presence",
      kind: "input.minute",
      at,
      data: { lastInputAt: at },
    }),
  );
  // No process has the highest number there is.
  const name = `tui-2147483647-000000000000.${now.getTime()}.jsonl`;
  writeFileSync(join(spool, name), lines.map((line) => `${line}\n`).join(""), { mode: 0o600 });
}

function installPluginWhereTheDebugAppWould(sandbox: string, spool: string): void {
  const plugin = join(sandbox, "config", "opencode", "plugins", `${manifest.name}-dev`);
  copyPlugin(plugin);
  writeJSON(join(plugin, "install.json"), { spoolDirectory: spool, version: manifest.version });
}

function startSampleSessions(): void {
  const sessions = fork(fileURLToPath(new URL("./sample-live.ts", import.meta.url)), {
    detached: true,
    stdio: ["ignore", "inherit", "inherit", "ipc"],
  });
  sessions.disconnect();
  sessions.unref();
}

if (import.meta.main) {
  await setUp();
  const sandbox = sandboxFolder();
  const spool = join(sandbox, "app-support", "spool");
  mkdirSync(spool, { recursive: true, mode: 0o700 });
  installPluginWhereTheDebugAppWould(sandbox, spool);
  writeSampleDay(spool, new Date());
  startSampleSessions();
}

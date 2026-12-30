import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { sandboxFolder, setUp } from "./model-setup.ts";

const minute = 60_000;

/** Of ten minutes, how many have input, for each half hour from 7:00. It has a break at noon and one in the evening. */
const activeOfTen = [
  1, 3, 6, 8, 10, 10, 7, 9, 10, 5, 2, 0, 0, 3, 6, 9, 10, 10, 8, 4, 7, 9, 5, 2, 0, 0, 3, 6, 9, 7, 4, 2,
];

function inputMinutes(now: Date): readonly number[] {
  const start = new Date(now).setHours(7, 0, 0, 0);
  return activeOfTen.flatMap((active, halfHour) =>
    Array.from({ length: 30 }, (_, index) => ({ at: start + (halfHour * 30 + index) * minute, index }))
      .filter(({ at, index }) => (index * 7) % 10 < active && at < now.getTime() - minute)
      .map(({ at }) => at),
  );
}

/** Gives today invented input, as a spool file whose writer has ended. The app stores it and deletes the file. */
function writeSampleDay(sandbox: string, now: Date): void {
  const spool = join(sandbox, "app-support", "spool");
  mkdirSync(spool, { recursive: true, mode: 0o700 });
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

if (import.meta.main) {
  await setUp();
  writeSampleDay(sandboxFolder(), new Date());
}

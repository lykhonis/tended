import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { existsSync } from "node:fs";
import { test } from "node:test";
import { fileURLToPath } from "node:url";

const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));

const run = (args: readonly string[]) => spawnSync(process.execPath, [main, ...args], { encoding: "utf8" });

test("every path opencode names is inside the folder", () => {
  const outcome = run(["sh", "-c", 'echo "$TRACKER_SANDBOX"; opencode debug paths']);
  assert.equal(outcome.status, 0, outcome.stderr);
  const [folder = "", ...lines] = outcome.stdout.trim().split("\n");
  const paths = lines.flatMap((line) => line.match(/\/.*/)?.[0] ?? []);
  assert.notEqual(folder, "");
  assert.notEqual(paths.length, 0, outcome.stdout);
  assert.deepEqual(
    paths.filter((path) => !path.startsWith(`${folder}/`)),
    [],
  );
});

test("--serve answers, and leaves no folder and no server behind", () => {
  const show = 'echo "$TRACKER_SANDBOX"; cat "$TRACKER_SANDBOX/server.pid"; head -n 1 "$TRACKER_SANDBOX/server"';
  const outcome = run(["--serve", "sh", "-c", `${show}; opencode api session.list >/dev/null`]);
  assert.equal(outcome.status, 0, outcome.stderr);
  const [folder = "", pid = "", url = ""] = outcome.stdout.trim().split("\n");
  assert.notEqual(folder, "");
  assert.equal(existsSync(folder), false);
  const { port } = new URL(url);
  const processes = spawnSync("ps", ["-axww", "-o", "pid=,command="], { encoding: "utf8" }).stdout.split("\n");
  assert.deepEqual(
    processes.filter(
      (line) => line.trim().startsWith(`${pid} `) || line.includes(`serve --hostname 127.0.0.1 --port ${port}`),
    ),
    [],
  );
});

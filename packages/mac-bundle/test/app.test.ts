import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import { chmodSync, mkdirSync, mkdtempSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { type App, type Exit, type Host, runApp } from "../src/app.ts";
import { sampleDependencies } from "./support/sample.ts";

function fakeHost(exit: Exit): {
  started: string[];
  stops: string[];
  host: Host;
  interrupt: (signal: NodeJS.Signals) => void;
} {
  const started: string[] = [];
  const stops: string[] = [];
  let handler: (signal: NodeJS.Signals) => void = () => undefined;
  let finish: (exit: Exit) => void = () => undefined;
  const pending = new Promise<Exit>((resolve) => {
    finish = resolve;
  });
  const host: Host = {
    start: (executable) => {
      started.push(executable);
      const app: App = {
        exit: exit === "SIGKILL" ? pending : Promise.resolve(exit),
        stop: (signal) => {
          stops.push(signal);
          finish(signal);
        },
      };
      return app;
    },
    onInterrupt: (given) => {
      handler = given;
    },
  };
  return { started, stops, host, interrupt: (signal) => handler(signal) };
}

for (const [configuration, name] of [
  ["debug", "Sample Dev"],
  ["release", "Sample"],
] as const) {
  test(`starts the executable inside the ${configuration} bundle that was built`, async () => {
    const steps: string[] = [];
    const { started, host } = fakeHost(0);
    await runApp(configuration, "/app", sampleDependencies(steps), host);
    assert.deepEqual(started, [`/app/.build/bundle/${name}.app/Contents/MacOS/SampleMain`]);
    assert.ok(steps.some((step) => step.startsWith(`swift build --configuration ${configuration}`)));
  });
}

test("passes on the exit code of the app", async () => {
  for (const code of [0, 3])
    assert.equal(await runApp("debug", "/app", sampleDependencies([]), fakeHost(code).host), code);
  assert.equal(await runApp("debug", "/app", sampleDependencies([]), fakeHost("SIGTERM").host), 128 + 15);
});

test("a failed build starts nothing", async () => {
  const { started, host } = fakeHost(0);
  await assert.rejects(runApp("debug", "/app", sampleDependencies([], true), host), /build failed/);
  assert.deepEqual(started, []);
});

test("an interrupt is passed to the app, and a second one kills it", async () => {
  const { stops, host, interrupt } = fakeHost("SIGKILL");
  const done = runApp("debug", "/app", sampleDependencies([]), host);
  interrupt("SIGINT");
  interrupt("SIGINT");
  assert.equal(await done, 130);
  assert.deepEqual(stops, ["SIGINT", "SIGKILL"]);
});

async function interruptRunningTool(startDelayMs: number): Promise<void> {
  const folder = mkdtempSync(join(tmpdir(), "mac-bundle-"));
  try {
    const macos = join(folder, ".build", "bundle", "Sample Dev.app", "Contents", "MacOS");
    mkdirSync(macos, { recursive: true });
    const pidFile = join(folder, "app.pid");
    const executable = join(macos, "SampleMain");
    writeFileSync(executable, `#!/bin/sh\necho $$ > '${pidFile}'\nexec sleep 60\n`);
    chmodSync(executable, 0o755);
    const driver = fileURLToPath(new URL("./support/interrupt-driver.ts", import.meta.url));
    const tool = spawn(process.execPath, [driver, folder, String(startDelayMs)], { stdio: "ignore" });
    const ended = new Promise<number | null>((resolve) => tool.once("exit", (code) => resolve(code)));
    let pid = 0;
    for (let waited = 0; pid === 0 && waited < 100; waited++) {
      try {
        pid = Number(readFileSync(pidFile, "utf8"));
      } catch {
        await new Promise((resolve) => setTimeout(resolve, 100));
      }
    }
    assert.ok(pid > 0, "the app did not start");
    tool.kill("SIGINT");
    assert.equal(await ended, 130);
    assert.throws(() => process.kill(pid, 0), { code: "ESRCH" });
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
}

test("an interrupt ends the app before the tool ends", () => interruptRunningTool(0));

test("an interrupt while the app is being started ends the app before the tool ends", () => interruptRunningTool(1000));

import assert from "node:assert/strict";
import { spawn } from "node:child_process";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  rmSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, describe, test } from "node:test";
import { fileURLToPath } from "node:url";

interface Call {
  readonly args: readonly string[];
  readonly env: Readonly<Record<string, string>>;
  readonly pid: number;
}

interface Outcome {
  readonly code: number | null;
  readonly stdout: string;
  readonly stderr: string;
  readonly calls: readonly Call[];
  readonly folders: readonly string[];
}

interface Run {
  readonly flags?: readonly string[];
  readonly server?: string;
  readonly env?: Readonly<Record<string, string>>;
  readonly terminateWhenReady?: boolean;
  readonly command: readonly string[];
}

const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));
const root = realpathSync(mkdtempSync(join(tmpdir(), "sandbox-test.")));
after(() => rmSync(root, { recursive: true, force: true }));

const url = "http://127.0.0.1:1";
const password = "stub-password";
const serverFile = `${url}\n${password}\n`;

const stub = `#!${process.execPath}
const { appendFileSync } = require("node:fs");
const args = process.argv.slice(2);
appendFileSync(process.env.STUB_CALLS, JSON.stringify({ args, env: process.env, pid: process.pid }) + "\\n");
if (process.env.STUB_IGNORES_TERM) process.on("SIGTERM", () => {});
if (args.includes("--port") || args.includes("hang")) setTimeout(() => {}, 20_000);
else process.exitCode = Number(process.env.STUB_EXIT ?? 0);
`;

const bin = join(root, "bin");
mkdirSync(bin);
writeFileSync(join(bin, "opencode"), stub, { mode: 0o755 });

const setup = join(root, "setup.mjs");
writeFileSync(
  setup,
  `import { writeFileSync } from "node:fs";
writeFileSync(process.env.TRACKER_SANDBOX + "/server", process.env.STUB_SERVER_FILE);
`,
);

async function sandbox({ flags = [], server, env = {}, terminateWhenReady = false, command }: Run): Promise<Outcome> {
  const folder = mkdtempSync(join(root, "run."));
  const temporary = join(folder, "tmp");
  const calls = join(folder, "calls");
  mkdirSync(temporary);
  writeFileSync(calls, "");
  const serverFlags = server === undefined ? [] : ["--setup", setup];
  const child = spawn(process.execPath, [main, ...serverFlags, ...flags, ...command], {
    env: {
      ...process.env,
      PATH: `${bin}:${process.env.PATH}`,
      TMPDIR: temporary,
      STUB_CALLS: calls,
      STUB_SERVER_FILE: server ?? "",
      ...env,
    },
    stdio: ["ignore", "pipe", "pipe"],
  });
  let stdout = "";
  let stderr = "";
  child.stdout.setEncoding("utf8").on("data", (chunk: string) => {
    stdout += chunk;
    if (terminateWhenReady && stdout.endsWith("ready\n")) child.kill("SIGTERM");
  });
  child.stderr.setEncoding("utf8").on("data", (chunk: string) => {
    stderr += chunk;
  });
  const code = await new Promise<number | null>((resolve, reject) => {
    child.on("error", reject);
    child.on("close", resolve);
  });
  return {
    code,
    stdout,
    stderr,
    calls: readFileSync(calls, "utf8")
      .split("\n")
      .filter((line) => line !== "")
      .map((line): Call => JSON.parse(line)),
    folders: readdirSync(temporary).map((name) => join(temporary, name)),
  };
}

function assertPassed(outcome: Outcome, args: readonly string[]): void {
  assert.equal(outcome.code, 0, outcome.stderr);
  assert.deepEqual(
    outcome.calls.map((call) => call.args),
    [args],
  );
}

function assertRefused(outcome: Outcome, message: RegExp): void {
  assert.equal(outcome.code, 2, outcome.stderr);
  assert.match(outcome.stderr, message);
  assert.deepEqual(outcome.calls, []);
}

function isRunning(pid: number): boolean {
  try {
    process.kill(pid, 0);
    return true;
  } catch {
    return false;
  }
}

const hang = "opencode run --standalone hang >/dev/null 2>&1";
const waitForStub = 'until grep -q hang "$STUB_CALLS"; do sleep 0.05; done; echo ready';

function assertStubStopped(outcome: Outcome): void {
  assert.equal(outcome.calls.length, 1);
  assert.deepEqual(
    outcome.calls.filter((call) => isRunning(call.pid)),
    [],
  );
  assert.deepEqual(outcome.folders, []);
}

const title = (args: readonly string[]): string => ["opencode", ...args].join(" ");

describe("opencode-sandbox", { concurrency: 8 }, () => {
  for (const server of [undefined, serverFile]) {
    const state = server === undefined ? "without a server" : "with a server";

    for (const args of [["service", "status"], ["service"]]) {
      test(`refuses ${title(args)} ${state}`, async () => {
        assertRefused(await sandbox({ server, command: ["opencode", ...args] }), /shared background server/);
      });
    }

    for (const args of [
      ["serve", "--service"],
      ["serve", "--port", "1", "--service"],
      ["serve", "--service=true", "--port", "1"],
    ]) {
      test(`refuses ${title(args)} ${state}`, async () => {
        assertRefused(await sandbox({ server, command: ["opencode", ...args] }), /shared background server/);
      });
    }

    for (const args of [
      ["serve", "--hostname", "127.0.0.1"],
      ["debug", "paths"],
      ["debug", "paths", "db"],
      ["--version"],
      ["-v"],
      ["--help"],
      ["-h"],
    ]) {
      test(`passes ${title(args)} unchanged ${state}`, async () => {
        assertPassed(await sandbox({ server, command: ["opencode", ...args] }), args);
      });
    }

    for (const args of [
      ["session", "list", "--server", "http://127.0.0.1:2"],
      ["session", "list", "--server=http://127.0.0.1:2"],
      ["run", "--standalone", "hello"],
      ["api", "--server", "http://127.0.0.1:2", "session.list"],
      ["--standalone"],
      ["./project", "--standalone"],
    ]) {
      test(`passes ${title(args)} unchanged ${state}`, async () => {
        assertPassed(await sandbox({ server, command: ["opencode", ...args] }), args);
      });
    }

    test(`refuses an empty --server value ${state}`, async () => {
      assertRefused(await sandbox({ server, command: ["opencode", "session", "list", "--server", ""] }), /--server/);
    });
  }

  for (const [args, position] of [
    [["api", "session.list"], 1],
    [["mini"], 1],
    [["models"], 1],
    [["reload"], 1],
    [["run", "two words", "--", "--standalone"], 1],
    [["stats"], 1],
    [["auth", "list"], 2],
    [["debug", "config"], 2],
    [["machine", "list"], 2],
    [["mcp", "list"], 2],
    [["plugin", "list"], 2],
    [["session", "list", "--log-level", "debug"], 2],
    [[], 0],
    [["./project"], 0],
    [["--session", "service", "--continue"], 0],
  ] satisfies [string[], number][]) {
    test(`points ${title(args)} at the server`, async () => {
      const outcome = await sandbox({ server: serverFile, command: ["opencode", ...args] });
      assertPassed(outcome, [...args.slice(0, position), "--server", url, ...args.slice(position)]);
      assert.equal(outcome.calls[0]?.env.OPENCODE_PASSWORD, password);
      assert.equal(outcome.calls[0]?.env.OPENCODE_SERVER_PASSWORD, password);
    });

    test(`refuses ${title(args)} without a server`, async () => {
      assertRefused(await sandbox({ command: ["opencode", ...args] }), /--serve\b/);
    });
  }

  for (const args of [
    ["acp"],
    ["mcp", "add", "name"],
    ["pair"],
    ["session"],
    ["uninstall", "--force"],
    ["uninstall", "--standalone"],
    ["upgrade"],
    ["unknown"],
    ["--log-level", "debug", "service", "restart"],
    ["--standalone", "session", "list"],
    ["--version", "service", "restart"],
  ]) {
    test(`refuses ${title(args)} with a server`, async () => {
      assertRefused(await sandbox({ server: serverFile, command: ["opencode", ...args] }), /--server/);
    });

    test(`refuses ${title(args)} without a server`, async () => {
      assertRefused(await sandbox({ command: ["opencode", ...args] }), /--serve\b/);
    });
  }

  for (const [state, server] of [
    ["is empty", ""],
    ["has an empty URL", `\n${password}\n`],
    ["has an empty password", `${url}\n\n`],
    ["has no password line", `${url}\n`],
  ] satisfies [string, string][]) {
    for (const args of [
      ["session", "list"],
      ["debug", "paths"],
    ]) {
      test(`refuses ${title(args)} when the server file ${state}`, async () => {
        assertRefused(await sandbox({ server, command: ["opencode", ...args] }), /server file/);
      });
    }
  }

  test("refuses when the server file cannot be read", async () => {
    const command = ["sh", "-c", 'chmod 000 "$TRACKER_SANDBOX/server"; opencode session list'];
    assertRefused(await sandbox({ server: serverFile, command }), /server file/);
  });

  test("hides inherited OPENCODE_ variables and keeps opencode inside the folder", async () => {
    const env = { OPENCODE_DB: "/outside/x.db", OPENCODE_CONFIG_DIR: "/outside", OPENCODE_PASSWORD: "outside" };
    const outcome = await sandbox({ env, command: ["sh", "-c", 'echo "$TRACKER_SANDBOX"; opencode debug paths'] });
    assertPassed(outcome, ["debug", "paths"]);
    const seen = outcome.calls[0]?.env ?? {};
    assert.deepEqual(
      Object.keys(seen).filter((name) => name.startsWith("OPENCODE_")),
      [],
    );
    const folder = outcome.stdout.trim();
    assert.deepEqual(
      ["HOME", "TMPDIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_STATE_HOME", "XDG_CACHE_HOME"].map(
        (name) => seen[name],
      ),
      ["home", "tmp", "config", "data", "state", "cache"].map((name) => join(folder, name)),
    );
  });

  test("keeps the exit code of opencode", async () => {
    const outcome = await sandbox({ env: { STUB_EXIT: "7" }, command: ["opencode", "debug", "paths"] });
    assert.equal(outcome.code, 7);
    assert.equal(outcome.stderr, "");
  });

  test("--serve registers the server where opencode registers its background service", async () => {
    const show = 'cat "$TRACKER_SANDBOX/state/opencode/service.json" "$TRACKER_SANDBOX/server.pid"';
    const outcome = await sandbox({
      flags: ["--serve"],
      command: ["sh", "-c", `${show}; cat "$TRACKER_SANDBOX/server"`],
    });
    assert.equal(outcome.code, 0, outcome.stderr);
    const [registration = "", pid, address, secret] = outcome.stdout.split("\n");
    assert.deepEqual(JSON.parse(registration), { url: address, pid: Number(pid), password: secret });
  });

  for (const code of [0, 7]) {
    test(`--serve stops the server and deletes the folder when the command exits with ${code}`, async () => {
      const show = 'echo "$TRACKER_SANDBOX"; kill -0 "$(cat "$TRACKER_SANDBOX/server.pid")" && echo running';
      const outcome = await sandbox({ flags: ["--serve"], command: ["sh", "-c", `${show}; exit ${code}`] });
      assert.equal(outcome.code, code, outcome.stderr);
      const [folder = "", state] = outcome.stdout.trim().split("\n");
      assert.equal(state, "running");
      const servers = outcome.calls.filter((call) => call.args[0] === "serve");
      assert.equal(servers.length, 1);
      assert.deepEqual(
        servers.filter((call) => isRunning(call.pid)),
        [],
      );
      assert.equal(existsSync(folder), false);
      assert.deepEqual(outcome.folders, []);
    });
  }

  for (const [state, start] of [
    ["in the background", `${hang} &`],
    ["whose parent has ended", `(${hang} &)`],
    ["in a session of its own", `perl -MPOSIX -e 'fork and exit; POSIX::setsid(); exec @ARGV' sh -c 'exec ${hang}'`],
  ] satisfies [string, string][]) {
    test(`stops a process ${state} after a normal end`, async () => {
      const outcome = await sandbox({ command: ["sh", "-c", `${start}\n${waitForStub}`] });
      assert.equal(outcome.code, 0, outcome.stderr);
      assertStubStopped(outcome);
    });

    test(`stops a process ${state} after TERM`, async () => {
      const command = ["sh", "-c", `${start}\n${waitForStub}; sleep 20 >/dev/null 2>&1`];
      const outcome = await sandbox({ terminateWhenReady: true, command });
      assert.equal(outcome.code, 143, outcome.stderr);
      assertStubStopped(outcome);
    });
  }

  test("stops a process that ignores TERM", async () => {
    const command = ["sh", "-c", `(${hang} &)\n${waitForStub}`];
    const outcome = await sandbox({ env: { STUB_IGNORES_TERM: "yes" }, command });
    assert.equal(outcome.code, 0, outcome.stderr);
    assertStubStopped(outcome);
  });

  test("stops a system binary below the command, whose environment macOS hides", async () => {
    const command = ["sh", "-c", "sleep 20 >/dev/null 2>&1 & echo $!; echo ready; wait"];
    const outcome = await sandbox({ terminateWhenReady: true, command });
    assert.equal(outcome.code, 143, outcome.stderr);
    assert.equal(isRunning(Number.parseInt(outcome.stdout, 10)), false);
  });

  test("leaves the processes of another sandbox alone", async () => {
    const marks = mkdtempSync(join(root, "marks."));
    const env = { MARKS: marks };
    const until = (mark: string) => `until [ -e "$MARKS/${mark}" ]; do sleep 0.05; done`;
    const first = sandbox({
      env,
      command: ["sh", "-c", `(${hang} &)\n${waitForStub}; cp "$STUB_CALLS" "$MARKS/first"; ${until("second")}`],
    });
    const second = await sandbox({ env, command: ["sh", "-c", `${until("first")}; (${hang} &)\n${waitForStub}`] });
    const running: Call = JSON.parse(readFileSync(join(marks, "first"), "utf8"));
    const untouched = isRunning(running.pid);
    writeFileSync(join(marks, "second"), "");
    assertStubStopped(second);
    assertStubStopped(await first);
    assert.equal(untouched, true);
  });

  test("leaves an unrelated process alone although a file of the sandbox names it", async () => {
    const waiting = ["-e", "setTimeout(() => {}, 20_000)"];
    const unrelated = spawn(process.execPath, waiting, { stdio: "ignore" });
    try {
      const outcome = await sandbox({
        env: { UNRELATED: String(unrelated.pid) },
        command: ["sh", "-c", 'echo "$UNRELATED" >"$TRACKER_SANDBOX/other.pid"'],
      });
      assert.equal(outcome.code, 0, outcome.stderr);
      assert.deepEqual([unrelated.exitCode, unrelated.signalCode], [null, null]);
      assert.deepEqual(outcome.folders, []);
    } finally {
      unrelated.kill("SIGKILL");
    }
  });

  test("stops a process of the sandbox that a file names, and a system binary below it", async () => {
    const parent = join(root, "parent.mjs");
    writeFileSync(
      parent,
      `import { spawn } from "node:child_process";
import { writeFileSync } from "node:fs";
const below = spawn("/bin/sleep", ["20"], { stdio: "ignore" });
writeFileSync(process.env.TRACKER_SANDBOX + "/below", String(below.pid));
writeFileSync(process.env.TRACKER_SANDBOX + "/named.pid", String(process.pid));
`,
    );
    const start = `("${process.execPath}" "${parent}" >/dev/null 2>&1 &)`;
    const wait = 'until [ -s "$TRACKER_SANDBOX/named.pid" ]; do sleep 0.05; done';
    const outcome = await sandbox({
      command: ["sh", "-c", `${start}\n${wait}; cat "$TRACKER_SANDBOX/named.pid"; echo; cat "$TRACKER_SANDBOX/below"`],
    });
    assert.equal(outcome.code, 0, outcome.stderr);
    const pids = outcome.stdout.trim().split("\n").map(Number);
    assert.equal(pids.length, 2);
    assert.deepEqual(pids.filter(isRunning), []);
  });

  test("--keep leaves the folder and prints its path", async () => {
    const outcome = await sandbox({ flags: ["--keep"], command: ["true"] });
    assert.equal(outcome.code, 0);
    assert.equal(outcome.folders.length, 1);
    assert.match(outcome.stderr, new RegExp(`kept ${outcome.folders[0]}\n`));
  });
});

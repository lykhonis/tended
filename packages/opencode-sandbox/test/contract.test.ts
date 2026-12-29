import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdirSync, mkdtempSync, readdirSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { after, test } from "node:test";
import { fileURLToPath } from "node:url";

const main = fileURLToPath(new URL("../src/main.ts", import.meta.url));
const root = mkdtempSync(join(tmpdir(), "sandbox-contract."));
after(() => rmSync(root, { recursive: true, force: true }));

const bin = join(root, "bin");
const temporary = join(root, "tmp");
mkdirSync(bin);
mkdirSync(temporary);
writeFileSync(join(bin, "opencode"), `#!${process.execPath}\nconsole.log("HOME=" + process.env.HOME);\n`, {
  mode: 0o755,
});

const run = (args: readonly string[], path = `${bin}:${process.env.PATH}`) =>
  spawnSync(process.execPath, [main, ...args], {
    encoding: "utf8",
    env: { ...process.env, PATH: path, TMPDIR: temporary },
  });

for (const args of [[], ["--serve"], ["--setup"], ["--setup", "", "true"], ["--unknown", "true"], ["--", "true"]]) {
  test(`prints the usage for the arguments ${JSON.stringify(args)}`, () => {
    const outcome = run(args);
    assert.equal(outcome.status, 2);
    assert.match(outcome.stderr, /usage: /);
    assert.deepEqual(readdirSync(temporary), []);
  });
}

test("fails when there is no opencode on PATH", () => {
  const outcome = run(["true"], "/usr/bin:/bin");
  assert.equal(outcome.status, 1);
  assert.match(outcome.stderr, /not on PATH/);
});

test("holds a command that drops TRACKER_SANDBOX", () => {
  const outcome = run(["sh", "-c", 'echo "HOME=$TRACKER_SANDBOX/home"; env -u TRACKER_SANDBOX opencode debug paths']);
  assert.equal(outcome.status, 0, outcome.stderr);
  const [expected, seen] = outcome.stdout.trim().split("\n");
  assert.equal(seen, expected);
});

test("a failing setup ends everything and deletes the folder", () => {
  const setup = join(root, "failing.mjs");
  writeFileSync(setup, "process.exit(3);\n");
  const outcome = run(["--setup", setup, "echo", "command ran"]);
  assert.equal(outcome.status, 1);
  assert.equal(outcome.stdout, "");
  assert.match(outcome.stderr, /setup/);
  assert.deepEqual(readdirSync(temporary), []);
});

test("--serve prints the output of a server that ends, and fails", () => {
  const outcome = run(["--serve", "echo", "command ran"], `${bin}:${process.env.PATH}`);
  assert.equal(outcome.status, 0, outcome.stderr);

  const failing = join(root, "failing-bin");
  mkdirSync(failing);
  writeFileSync(join(failing, "opencode"), "#!/bin/sh\necho no server here; exit 1\n", { mode: 0o755 });
  const failed = run(["--serve", "echo", "command ran"], `${failing}:${process.env.PATH}`);
  assert.equal(failed.status, 1);
  assert.equal(failed.stdout, "");
  assert.match(failed.stderr, /no server here/);
  assert.deepEqual(readdirSync(temporary), []);
});

test("names a .pid file that holds no process identifier", () => {
  const outcome = run(["sh", "-c", 'echo nonsense >"$TRACKER_SANDBOX/other.pid"']);
  assert.equal(outcome.status, 0, outcome.stderr);
  assert.match(outcome.stderr, /other\.pid holds no process identifier/);
  assert.deepEqual(readdirSync(temporary), []);
});

test("opencode starts with the signals it would have without the wrapper", () => {
  const perl = join(root, "perl-bin");
  mkdirSync(perl);
  writeFileSync(
    join(perl, "opencode"),
    `#!/usr/bin/perl\nprint join(",", map { $SIG{$_} // "default" } qw(PIPE XFSZ));\n`,
    {
      mode: 0o755,
    },
  );
  const outcome = run(["opencode", "debug", "paths"], `${perl}:${process.env.PATH}`);
  assert.equal(outcome.status, 0, outcome.stderr);
  assert.equal(outcome.stdout, "default,default");
});

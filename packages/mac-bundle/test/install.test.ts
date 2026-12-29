import assert from "node:assert/strict";
import { spawn, spawnSync } from "node:child_process";
import { once } from "node:events";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  realpathSync,
  renameSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import { type InstallHost, installBundle, systemInstallHost } from "../src/install.ts";

const host: InstallHost = {
  verify: () => undefined,
  executables: () => [],
  isInstalling: () => false,
  rename: renameSync,
  remove: (path) => rmSync(path, { recursive: true, force: true }),
  warn: (message) => assert.fail(message),
};

interface Place {
  readonly bundle: string;
  readonly applications: string;
  readonly target: string;
}

function writeApp(path: string, version: string, identifier = "dev.example.sample"): void {
  const macos = join(path, "Contents", "MacOS");
  mkdirSync(macos, { recursive: true });
  writeFileSync(
    join(path, "Contents", "Info.plist"),
    `<?xml version="1.0" encoding="UTF-8"?>\n<plist version="1.0"><dict><key>CFBundleIdentifier</key><string>${identifier}</string></dict></plist>\n`,
  );
  writeFileSync(join(macos, "SampleMain"), version);
  chmodSync(join(macos, "SampleMain"), 0o755);
}

const versionOf = (app: string): string => readFileSync(join(app, "Contents", "MacOS", "SampleMain"), "utf8");

function inPlace(run: (place: Place) => void): void {
  const folder = realpathSync(mkdtempSync(join(tmpdir(), "mac-install-")));
  try {
    const bundle = join(folder, "built", "Sample.app");
    const applications = join(folder, "Applications");
    writeApp(bundle, "new");
    mkdirSync(applications);
    run({ bundle, applications, target: join(applications, "Sample.app") });
  } finally {
    rmSync(folder, { recursive: true, force: true });
  }
}

test("puts the app into the folder, ready to start, and leaves nothing else", () =>
  inPlace(({ bundle, applications, target }) => {
    assert.equal(installBundle(bundle, applications, host), target);
    assert.equal(versionOf(target), "new");
    assert.equal(statSync(join(target, "Contents", "MacOS", "SampleMain")).mode & 0o777, 0o755);
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
    assert.equal(versionOf(bundle), "new");
  }));

test("replaces the older app completely, and can be repeated", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    writeFileSync(join(target, "Contents", "old-only"), "");
    installBundle(bundle, applications, host);
    installBundle(bundle, applications, host);
    assert.equal(versionOf(target), "new");
    assert.equal(existsSync(join(target, "Contents", "old-only")), false);
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("never replaces what is not this app", () => {
  const others: readonly ((target: string, folder: string) => void)[] = [
    (target) => writeApp(target, "old", "dev.other.sample"),
    (target) => mkdirSync(target),
    (target) => writeFileSync(target, "a file"),
    (target, folder) => {
      writeApp(join(folder, "Elsewhere.app"), "old");
      symlinkSync(join(folder, "Elsewhere.app"), target);
    },
  ];
  for (const put of others)
    inPlace(({ bundle, applications, target }) => {
      put(target, join(applications, ".."));
      assert.throws(() => installBundle(bundle, applications, host), /is not this app/);
      assert.deepEqual(readdirSync(applications), ["Sample.app"]);
      if (existsSync(join(target, "Contents"))) assert.equal(versionOf(target), "old");
    });
});

test("does not replace an app that runs, and is not stopped by another copy that runs", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    const running = (app: string): InstallHost => ({
      ...host,
      executables: () => [join(app, "Contents", "MacOS", "SampleMain")],
    });
    assert.throws(() => installBundle(bundle, applications, running(target)), /is running/);
    assert.equal(versionOf(target), "old");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
    installBundle(bundle, applications, running(bundle));
    assert.equal(versionOf(target), "new");
  }));

const other = "dev.other.sample";

test("moves away no other app that comes during the check of the copy", () => {
  for (const hadApp of [false, true])
    inPlace(({ bundle, applications, target }) => {
      if (hadApp) writeApp(target, "old");
      const verify = (): void => {
        rmSync(target, { recursive: true, force: true });
        writeApp(target, "foreign", other);
      };
      assert.throws(() => installBundle(bundle, applications, { ...host, verify }), /is not this app/);
      assert.equal(versionOf(target), "foreign");
      assert.deepEqual(readdirSync(applications), ["Sample.app"]);
    });
});

test("does not replace an app that is started during the check of the copy", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    let started = false;
    const verify = (): void => {
      started = true;
    };
    const executables = (): string[] => (started ? [join(target, "Contents", "MacOS", "SampleMain")] : []);
    assert.throws(() => installBundle(bundle, applications, { ...host, verify, executables }), /is running/);
    assert.equal(versionOf(target), "old");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("gives back another app that took the place at the last moment", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    let renames = 0;
    const rename = (from: string, to: string): void => {
      renames++;
      if (renames === 1) {
        rmSync(target, { recursive: true });
        writeApp(target, "foreign", other);
      }
      renameSync(from, to);
    };
    assert.throws(() => installBundle(bundle, applications, { ...host, rename }), /is not this app/);
    assert.equal(versionOf(target), "foreign");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("keeps both apps when another one comes between the two renames, and tells where", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    let renames = 0;
    const rename = (from: string, to: string): void => {
      renames++;
      if (renames === 2) writeApp(target, "foreign", other);
      renameSync(from, to);
    };
    const previous = join(applications, `.Sample.app.install-${process.pid}`, "previous");
    assert.throws(
      () => installBundle(bundle, applications, { ...host, rename }),
      (error: Error) => error.message.includes(`is kept in ${previous}`),
    );
    assert.equal(versionOf(target), "foreign");
    assert.equal(versionOf(previous), "old");
  }));

test("keeps the app of an ended install while another one has its place", () =>
  inPlace(({ bundle, applications, target }) => {
    const previous = join(applications, ".Sample.app.install-4242", "previous");
    writeApp(previous, "old");
    writeApp(target, "foreign", other);
    assert.throws(
      () => installBundle(bundle, applications, host),
      (error: Error) => error.message.includes(`is kept in ${previous}`),
    );
    assert.equal(versionOf(target), "foreign");
    assert.equal(versionOf(previous), "old");

    rmSync(target, { recursive: true });
    installBundle(bundle, applications, host);
    assert.equal(versionOf(target), "new");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("a copy that fails its check changes nothing", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    const verify = (): void => {
      throw new Error("the signature is broken");
    };
    assert.throws(() => installBundle(bundle, applications, { ...host, verify }), /signature is broken/);
    assert.equal(versionOf(target), "old");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("gives the older app back when the new one cannot take its place", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    let renames = 0;
    const rename = (from: string, to: string): void => {
      renames++;
      if (renames === 2) throw new Error("no permission");
      renameSync(from, to);
    };
    assert.throws(() => installBundle(bundle, applications, { ...host, rename }), /no permission/);
    assert.equal(versionOf(target), "old");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("keeps the older app and tells where when it cannot be given back", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    let renames = 0;
    const rename = (from: string, to: string): void => {
      renames++;
      if (renames > 1) throw new Error("no permission");
      renameSync(from, to);
    };
    assert.throws(() => installBundle(bundle, applications, { ...host, rename }), /no permission.*is kept in/);
    const [kept] = readdirSync(applications);
    assert.ok(kept);
    assert.equal(versionOf(join(applications, kept, "previous")), "old");

    installBundle(bundle, applications, host);
    assert.equal(versionOf(target), "new");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("clears up after an install that was ended, and first gives its app back", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(join(applications, ".Sample.app.install-4242", "previous"), "old");
    const verify = (): void => {
      throw new Error("stop here");
    };
    assert.throws(() => installBundle(bundle, applications, { ...host, verify }), /stop here/);
    assert.equal(versionOf(target), "old");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("a deletion that stops partway is said, is no failure, and is finished by the next install", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    chmodSync(join(target, "Contents", "MacOS"), 0o500);
    const remainsIn = (): string | undefined => readdirSync(applications).find((entry) => entry !== "Sample.app");
    const warnings: string[] = [];
    try {
      installBundle(bundle, applications, { ...host, warn: (message) => warnings.push(message) });
    } finally {
      const remains = join(applications, remainsIn() ?? "", "previous", "Contents");
      if (existsSync(remains)) chmodSync(join(remains, "MacOS"), 0o700);
      rmSync(join(remains, "Info.plist"), { force: true });
    }
    assert.equal(versionOf(target), "new");
    assert.equal(warnings.length, 1);
    assert.ok(warnings[0]?.includes(join(applications, remainsIn() ?? "nothing")));

    installBundle(bundle, applications, host);
    assert.equal(versionOf(target), "new");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

class Ended extends Error {}

/** Ends the install before the step with this number: from then on it changes nothing, as after a kill. */
function endingAt(step: number, half: boolean): { host: InstallHost; steps: string[]; hasEnded: () => boolean } {
  const steps: string[] = [];
  let ended = false;
  const take = (name: string, work: () => void, part: () => void = () => undefined): void => {
    if (ended) throw new Ended();
    if (steps.length === step) {
      ended = true;
      if (half) part();
      throw new Ended();
    }
    steps.push(name);
    work();
  };
  return {
    steps,
    hasEnded: () => ended,
    host: {
      ...host,
      verify: () => take("verify", () => undefined),
      rename: (from, to) => take("rename", () => renameSync(from, to)),
      remove: (path) =>
        take(
          "remove",
          () => host.remove(path),
          () => rmSync(join(path, "previous", "Contents", "Info.plist")),
        ),
      warn: () => undefined,
    },
  };
}

test("wherever an install is ended, one whole app stays and the next install puts everything right", () => {
  const whole = endingAt(Number.POSITIVE_INFINITY, false);
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    installBundle(bundle, applications, whole.host);
  });
  assert.deepEqual(whole.steps, ["verify", "rename", "rename", "rename", "remove"]);

  for (const half of [false, true])
    for (const isSameProcess of [false, true])
      for (let step = 0; step < whole.steps.length; step++)
        inPlace(({ bundle, applications, target }) => {
          writeApp(target, "old");
          const ending = endingAt(step, half);
          try {
            installBundle(bundle, applications, ending.host);
          } catch (error) {
            assert.ok(error instanceof Ended || error instanceof AggregateError, String(error));
          }
          assert.ok(ending.hasEnded());

          const work = join(applications, `.Sample.app.install-${process.pid}`);
          const kept = existsSync(target) ? target : join(work, "previous");
          assert.equal(versionOf(kept), step < 3 ? "old" : "new");
          if (!isSameProcess && existsSync(work)) renameSync(work, join(applications, ".Sample.app.install-4242"));

          installBundle(bundle, applications, host);
          assert.equal(versionOf(target), "new");
          assert.deepEqual(readdirSync(applications), ["Sample.app"]);
        });
});

test("an install that was ended during the copy is cleared away", () =>
  inPlace(({ bundle, applications, target }) => {
    writeApp(target, "old");
    mkdirSync(join(applications, ".Sample.app.install-4242", "new", "Contents"), { recursive: true });
    installBundle(bundle, applications, host);
    assert.equal(versionOf(target), "new");
    assert.deepEqual(readdirSync(applications), ["Sample.app"]);
  }));

test("names the app that is not this one when both places are taken", () =>
  inPlace(({ bundle, applications, target }) => {
    const previous = join(applications, ".Sample.app.install-4242", "previous");
    writeApp(previous, "foreign", other);
    writeApp(target, "old");
    assert.throws(
      () => installBundle(bundle, applications, host),
      (error: Error) => error.message.startsWith(`${previous} is not this app`),
    );
    assert.equal(versionOf(previous), "foreign");
    assert.equal(versionOf(target), "old");
  }));

test("leaves an install alone that still runs", () =>
  inPlace(({ bundle, applications }) => {
    const other = ".Sample.app.install-4242";
    mkdirSync(join(applications, other));
    const isInstalling = (pid: number): boolean => pid === 4242;
    assert.throws(() => installBundle(bundle, applications, { ...host, isInstalling }), /another install.*4242/);
    assert.deepEqual(readdirSync(applications), [other]);
  }));

test("leaves folders alone that only look like those of an install", () =>
  inPlace(({ bundle, applications }) => {
    const others = [".Sample.app.discarded-notes", ".Sample.app.install-", ".Sample.app.install-notes"];
    for (const other of others) mkdirSync(join(applications, other));
    installBundle(bundle, applications, host);
    assert.deepEqual(readdirSync(applications).sort(), [...others, "Sample.app"]);
  }));

test("an app without an identifier replaces nothing", () =>
  inPlace(({ bundle, applications, target }) => {
    rmSync(join(bundle, "Contents", "Info.plist"));
    mkdirSync(target);
    assert.throws(() => installBundle(bundle, applications, host), /is not this app/);
  }));

test("a missing folder is not created", () =>
  inPlace(({ bundle, applications }) => {
    const missing = join(applications, "missing");
    assert.throws(() => installBundle(bundle, missing, host), { code: "ENOENT" });
    assert.equal(existsSync(missing), false);
  }));

test("the system tells which programs run and which process is an install", async () => {
  assert.ok(systemInstallHost.executables().some((path) => path.endsWith("/launchd")));
  const install = spawn(process.execPath, ["-e", "console.log(1); setInterval(() => {}, 1000)", "/sample/install.ts"]);
  try {
    await once(install.stdout, "data");
    assert.ok(install.pid);
    assert.equal(systemInstallHost.isInstalling(install.pid), true);
  } finally {
    install.kill();
  }
  // The number of an ended install can belong to any other program.
  assert.equal(systemInstallHost.isInstalling(process.pid), false);
  assert.equal(systemInstallHost.isInstalling(1), false);
  assert.equal(systemInstallHost.isInstalling(2_147_483_647), false);
});

test("the system refuses an app without a valid signature", () =>
  inPlace(({ bundle }) => {
    assert.throws(() => systemInstallHost.verify(bundle));
  }));

test("without one absolute folder it prints the usage", () => {
  const install = fileURLToPath(new URL("../src/install.ts", import.meta.url));
  for (const args of [[], ["Applications"], ["/a", "/b"]]) {
    const outcome = spawnSync(process.execPath, [install, ...args], { encoding: "utf8" });
    assert.equal(outcome.status, 2);
    assert.match(outcome.stderr, /usage: install\.ts <applications folder>/);
  }
});

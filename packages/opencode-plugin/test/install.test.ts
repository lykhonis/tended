import assert from "node:assert/strict";
import { EventEmitter, on } from "node:events";
import {
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { dirname, join } from "node:path";
import { after, afterEach, test } from "node:test";
import { setImmediate as settled } from "node:timers/promises";
import { fileURLToPath, pathToFileURL } from "node:url";
import { type InstallFileError, installFilePath, PLUGIN_ID, readSpoolDirectory } from "../src/install.ts";
import { EVENT_TYPES } from "../src/map.ts";
import { copyPlugin } from "../tools/copy-plugin.ts";

const packageFolder = dirname(dirname(fileURLToPath(import.meta.url)));
const root = mkdtempSync(join(tmpdir(), "install."));
after(() => rmSync(root, { recursive: true, force: true }));

const path = "/plugins/sample/install.json";
const read = (content: string | undefined, options = {}) =>
  readSpoolDirectory({ path, options, readFile: () => content });
const content = (value: unknown) => JSON.stringify(value);

const failures: [string, string | undefined, Record<string, unknown>, InstallFileError["code"]][] = [
  ["no file and no option", undefined, {}, "missing"],
  ["a file that is not JSON", '{ "spoolDirectory": ', {}, "notJSON"],
  ["an empty file", "", {}, "notJSON"],
  ["a file that is no object", "null", {}, "wrongShape"],
  ["a list", "[]", {}, "wrongShape"],
  ["a missing spoolDirectory", content({ version: "0.1.0" }), {}, "wrongShape"],
  ["a missing version", content({ spoolDirectory: "/spool" }), {}, "wrongShape"],
  ["a spoolDirectory of the wrong type", content({ spoolDirectory: 1, version: "0.1.0" }), {}, "wrongShape"],
  ["a version of the wrong type", content({ spoolDirectory: "/spool", version: 1 }), {}, "wrongShape"],
  ["a relative spoolDirectory", content({ spoolDirectory: "spool", version: "0.1.0" }), {}, "notAbsolute"],
  ["a wrong file although there is an option", "{}", { spoolDirectory: "/option" }, "wrongShape"],
  ["an option of the wrong type", undefined, { spoolDirectory: 1 }, "wrongShape"],
  ["a relative option", undefined, { spoolDirectory: "spool" }, "notAbsolute"],
];

test("the install file is one folder above the entry file", () => {
  assert.equal(installFilePath(), join(packageFolder, "install.json"));
});

test("the file's folder is used, also when there is an option", () => {
  const file = content({ spoolDirectory: "/spool", version: "0.1.0" });
  assert.equal(read(file), "/spool");
  assert.equal(read(file, { spoolDirectory: "/option" }), "/spool");
});

test("with no file the option is used", () => {
  assert.equal(read(undefined, { spoolDirectory: "/option" }), "/option");
});

for (const [name, file, options, code] of failures) {
  test(`${name} fails with ${code} and the file's path`, () => {
    assert.throws(
      () => read(file, options),
      (error: InstallFileError) => {
        assert.equal(error.name, "InstallFileError");
        assert.equal(error.code, code);
        assert.ok(error.message.includes(path));
        return true;
      },
    );
  });
}

const installed = join(root, "plugin");
copyPlugin(installed);
symlinkSync(join(packageFolder, "../../node_modules"), join(root, "node_modules"));
const plugin: { id: string; setup(context: object): () => void } = (
  await import(pathToFileURL(join(installed, "src/index.ts")).href)
).default;
const installFile = join(installed, "install.json");
afterEach(() => rmSync(installFile, { force: true }));

function context(options = {}) {
  const emitter = new EventEmitter();
  const subscriptions: { types: readonly string[]; signal: AbortSignal }[] = [];
  const calls: string[] = [];
  return {
    emitter,
    subscriptions,
    calls,
    options,
    event: {
      async *subscribeTo(signal: AbortSignal) {
        for await (const [event] of on(emitter, "event", { signal, close: ["end"] })) yield event;
      },
      subscribe(subscription: { types: readonly string[]; signal: AbortSignal }) {
        calls.push("subscribe");
        subscriptions.push(subscription);
        return this.subscribeTo(subscription.signal);
      },
    },
    session: {
      get: async () => calls.push("get"),
      list: async () => {
        calls.push("list");
        return { data: [], cursor: {} };
      },
    },
  };
}

const lines = (folder: string) =>
  readdirSync(folder)
    .flatMap((name) => readFileSync(join(folder, name), "utf8").split("\n").slice(0, -1))
    .map((line) => JSON.parse(line));
const kinds = (folder: string) => lines(folder).map(({ kind }) => kind);
const dropped = (folder: string) =>
  lines(folder)
    .filter(({ kind }) => kind === "spool.dropped")
    .map(({ data }) => data);

const createdEvent = () =>
  JSON.parse(readFileSync(join(packageFolder, "../fixtures/events/session.created.json"), "utf8"));

test("the plugin has its own neutral identifier", () => {
  assert.equal(plugin.id, "tracker-recorder");
  assert.equal(plugin.id, PLUGIN_ID);
});

for (const [name, file, options, code] of failures) {
  test(`setup throws ${code} for ${name} and leaves no trace`, () => {
    if (file !== undefined) writeFileSync(installFile, file);
    const before = [readdirSync(root), readdirSync(installed)];
    const sample = context(options);
    assert.throws(
      () => plugin.setup(sample),
      (error: InstallFileError) => error.code === code && error.message.includes(installFile),
    );
    assert.deepEqual(sample.calls, []);
    assert.deepEqual([readdirSync(root), readdirSync(installed)], before);
  });
}

test("setup subscribes, then rebuilds, records events, and stops at cleanup", async () => {
  const spool = join(root, "spool");
  mkdirSync(spool);
  writeFileSync(installFile, content({ spoolDirectory: spool, version: "0.1.0" }));
  const sample = context();
  const cleanup = plugin.setup(sample);
  assert.deepEqual(sample.calls, ["subscribe", "list"]);
  assert.deepEqual(sample.subscriptions[0]?.types, EVENT_TYPES);
  assert.match(readdirSync(spool).join(), new RegExp(`^server-${process.pid}-[0-9a-f]{12}\\.\\d+\\.jsonl$`));

  const event = createdEvent();
  sample.emitter.emit("event", event);
  await settled();
  cleanup();
  assert.equal(sample.subscriptions[0]?.signal.aborted, true);
  sample.emitter.emit("event", event);
  await settled();
  assert.deepEqual(kinds(spool), ["spool.opened", "session.seen", "spool.closed"]);
});

test("a missing spool folder does not stop setup and is not created", () => {
  const spool = join(root, "absent");
  const cleanup = plugin.setup(context({ spoolDirectory: spool }));
  cleanup();
  assert.equal(existsSync(spool), false);
});

for (const [name, interrupt] of [
  ["fails", (emitter) => emitter.emit("error", new Error("the stream failed"))],
  ["fails like a stopped one", (emitter) => emitter.emit("error", new DOMException("stopped", "AbortError"))],
  ["ends although nobody stopped the plugin", (emitter) => emitter.emit("end")],
] satisfies [string, (emitter: EventEmitter) => void][]) {
  test(`an event stream that ${name} is counted, and the writer closes`, async () => {
    const spool = mkdtempSync(join(root, "lost-stream."));
    const sample = context({ spoolDirectory: spool });
    const cleanup = plugin.setup(sample);
    await settled();
    interrupt(sample.emitter);
    await settled();
    const expected = ["spool.opened", "spool.dropped", "spool.closed"];
    assert.deepEqual(kinds(spool), expected);
    assert.deepEqual(dropped(spool), [{ count: 1, reason: "callFailed" }]);
    cleanup();
    await settled();
    assert.deepEqual(kinds(spool), expected);
  });
}

test("a stream that ends after opencode stopped the plugin is not counted", async () => {
  const spool = mkdtempSync(join(root, "stopped-stream."));
  const sample = context({ spoolDirectory: spool });
  sample.event.subscribeTo = async function* () {
    for await (const [event] of on(sample.emitter, "event", { close: ["end"] })) yield event;
  };
  const cleanup = plugin.setup(sample);
  cleanup();
  sample.emitter.emit("end");
  await settled();
  assert.deepEqual(kinds(spool), ["spool.opened", "spool.closed"]);
});

test("an event whose handling throws is counted, and the next one is recorded", async () => {
  const spool = mkdtempSync(join(root, "throwing-event."));
  const sample = context({ spoolDirectory: spool });
  const cleanup = plugin.setup(sample);
  await settled();
  sample.emitter.emit("event", {
    get type() {
      throw new Error("the event cannot be read");
    },
  });
  sample.emitter.emit("event", createdEvent());
  await settled();
  cleanup();
  assert.deepEqual(kinds(spool), ["spool.opened", "spool.dropped", "session.seen", "spool.closed"]);
  assert.deepEqual(dropped(spool), [{ count: 1, reason: "callFailed" }]);
});

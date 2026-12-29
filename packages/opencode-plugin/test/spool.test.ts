import assert from "node:assert/strict";
import { randomBytes } from "node:crypto";
import {
  chmodSync,
  existsSync,
  mkdirSync,
  mkdtempSync,
  readdirSync,
  readFileSync,
  rmSync,
  statSync,
  symlinkSync,
  writeFileSync,
} from "node:fs";
import { tmpdir } from "node:os";
import { basename, join } from "node:path";
import { after, test } from "node:test";
import { EVENT_TYPES, mapEvent } from "../src/map.ts";
import { DROP_REASONS, type Observation } from "../src/observation.ts";
import { createSessions } from "../src/sessions.ts";
import { openSpool, type Spool, type SpoolFiles, type SpoolOptions, systemFiles } from "../src/spool.ts";

const root = mkdtempSync(join(tmpdir(), "spool."));
after(() => rmSync(root, { recursive: true, force: true }));

const fixtures = new URL("../../fixtures/", import.meta.url);
const KB = 1024;
const MB = 1024 * KB;
const start = 1_768_467_600_000;

type Operation = keyof SpoolFiles;

function memory(fail: (operation: Operation) => boolean = () => false) {
  const files = new Map<string, string>();
  const calls: [Operation, string, string?][] = [];
  const state = { otherBytes: 0, fail, bytesOfFailedAppend: () => 0 };
  const record = (operation: Operation, path: string, line?: string) => {
    calls.push(line === undefined ? [operation, path] : [operation, path, line]);
    if (state.fail(operation)) throw new Error(`${operation} failed`);
  };
  const system: SpoolFiles = {
    create(path) {
      record("create", path);
      if (files.has(path)) throw new Error("the file exists");
      files.set(path, "");
    },
    append(path, line) {
      const text = files.get(path);
      try {
        record("append", path, line);
      } catch (error) {
        if (text !== undefined) files.set(path, text + line.slice(0, state.bytesOfFailedAppend()));
        throw error;
      }
      if (text === undefined) throw new Error("no such file");
      files.set(path, text + line);
    },
    removeIfEmpty(path) {
      record("removeIfEmpty", path);
      if (files.get(path) === "") files.delete(path);
    },
    folderSize(folder) {
      record("folderSize", folder);
      return [...files.values()].reduce((sum, text) => sum + Buffer.byteLength(text), state.otherBytes);
    },
  };
  const lines = () => [...files.values()].flatMap(parse);
  return { files, calls, state, system, lines };
}

const parse = (text: string) =>
  text
    .split("\n")
    .slice(0, -1)
    .map((line) => JSON.parse(line));

function open(files: SpoolFiles, options: Partial<SpoolOptions> = {}): Spool {
  return openSpool({
    directory: "/spool",
    part: "server",
    processID: 4711,
    now: () => start,
    randomBytes: () => Buffer.from("0a1b2c3d4e5f", "hex"),
    files,
    ...options,
  });
}

const renamed = (id: string, title = "Sample title", sessionID = "ses_a"): Observation => ({
  id,
  source: "opencode.server",
  kind: "session.seen",
  at: start,
  sessionID,
  data: { title },
});

const dropped = (lines: { kind: string; data: { count: number; reason: string } }[]) =>
  lines.filter(({ kind }) => kind === "spool.dropped").map(({ data }) => [data.reason, data.count]);

// JSON.stringify escapes a surrogate only when it stands alone.
const loneSurrogate = /\\ud[89a-f][0-9a-f]{2}/g;
const wellFormed = (value: unknown) => JSON.parse(JSON.stringify(value).replace(loneSurrogate, "\ufffd"));

const overhead = Buffer.byteLength(`${JSON.stringify({ v: 1, ...renamed("evt_1", "") })}\n`);

test("names the file after part, process, instance and start time, and opens it with spool.opened", () => {
  const { files, system } = memory();
  const spool = open(system);
  assert.equal(spool.instanceID, "0a1b2c3d4e5f");
  assert.deepEqual(
    [...files],
    [
      [
        `/spool/server-4711-0a1b2c3d4e5f.${start}.jsonl`,
        `{"v":1,"id":"opened-0a1b2c3d4e5f","source":"opencode.server","kind":"spool.opened","at":${start},"data":{}}\n`,
      ],
    ],
  );
});

test("a terminal part's writer has its own name and source", () => {
  const { files, system, lines } = memory();
  open(system, { part: "tui" }).close();
  assert.deepEqual([...files.keys()], [`/spool/tui-4711-0a1b2c3d4e5f.${start}.jsonl`]);
  assert.deepEqual(
    lines().map(({ source, kind }) => [source, kind]),
    [
      ["opencode.tui", "spool.opened"],
      ["opencode.tui", "spool.closed"],
    ],
  );
});

test("two writers of one process and millisecond use different files", () => {
  const { files, system } = memory();
  const first = open(system, { randomBytes });
  const second = open(system, { randomBytes });
  assert.match(first.instanceID, /^[0-9a-f]{12}$/);
  assert.notEqual(first.instanceID, second.instanceID);
  assert.equal(files.size, 2);
});

test("hands each line over as one append by path and never touches what is written", () => {
  const { calls, system } = memory();
  const spool = open(system);
  calls.length = 0;
  spool.write(renamed("evt_1", "two\nlines"));
  assert.deepEqual(calls, [
    ["folderSize", "/spool"],
    [
      "append",
      `/spool/server-4711-0a1b2c3d4e5f.${start}.jsonl`,
      `${JSON.stringify({ v: 1, ...renamed("evt_1", "two\nlines") })}\n`,
    ],
  ]);
});

test("closes with spool.closed as the last line and writes nothing after it", () => {
  const { system, calls, lines } = memory();
  const spool = open(system);
  spool.write(renamed("evt_1"));
  spool.close();
  const callsAtClose = calls.length;
  spool.write(renamed("evt_2"));
  spool.count("callFailed");
  spool.close();
  assert.equal(calls.length, callsAtClose);
  assert.deepEqual(
    lines().map(({ id }) => id),
    ["opened-0a1b2c3d4e5f", "evt_1", "closed-0a1b2c3d4e5f"],
  );
});

test("starts a new file past 1 MB and leaves the old one alone", () => {
  const { system, files } = memory();
  const spool = open(system);
  let count = 0;
  while (files.size === 1) spool.write(renamed(`evt_${count++}`, "x".repeat(60 * KB)));
  const [first = "", second = ""] = files.values();
  assert.ok(Buffer.byteLength(first) > MB);
  assert.ok(Buffer.byteLength(first) - 61 * KB < MB);
  assert.equal(parse(second).length, 1);
  spool.write(renamed("evt_last"));
  assert.equal([...files.values()][0], first);
  assert.deepEqual(
    [...files.keys()],
    [`/spool/server-4711-0a1b2c3d4e5f.${start}.jsonl`, `/spool/server-4711-0a1b2c3d4e5f.${start + 1}.jsonl`],
  );
});

test("a later file has a later start time also when the clock went back", () => {
  const clock = { now: start };
  const { system, state, files } = memory();
  const spool = open(system, { now: () => clock.now });
  state.fail = (operation) => operation === "append";
  spool.write(renamed("evt_1"));
  state.fail = () => false;
  clock.now = start - 5_000;
  spool.write(renamed("evt_2"));
  assert.deepEqual(
    [...files.keys()].map((path) => basename(path).split(".")[1]),
    [`${start}`, `${start + 1}`],
  );
});

for (const operation of ["folderSize", "create", "append"] satisfies Operation[]) {
  test(`a failed ${operation} counts one line, and the next goes to a new file after the count`, () => {
    const { system, state, files } = memory((name) => name === operation);
    const spool = open(system);
    state.fail = () => false;
    const before = files.size;
    spool.write(renamed("evt_1"));
    assert.equal(files.size, before + 1);
    assert.deepEqual(
      parse([...files.values()].at(-1) ?? "").map(({ id, data }) => [id, data]),
      [
        ["dropped-0a1b2c3d4e5f-1", { count: 1, reason: "writeFailed" }],
        ["evt_1", { title: "Sample title" }],
      ],
    );
    spool.write(renamed("evt_2"));
    assert.deepEqual(dropped([...files.values()].flatMap(parse)), [["writeFailed", 1]]);
  });
}

test("after a failed write in a file nothing more goes into that file", () => {
  const { system, state, files } = memory();
  const spool = open(system);
  const [first] = files.values();
  state.fail = (operation) => operation === "append";
  spool.write(renamed("evt_1"));
  state.fail = () => false;
  spool.write(renamed("evt_2"));
  assert.equal(files.size, 2);
  assert.equal([...files.values()][0], first);
});

test("lines that fail one after the other leave no empty file", () => {
  const { system, state, files, lines } = memory((operation) => operation === "append");
  const spool = open(system);
  for (let index = 0; index < 100; index += 1) spool.write(renamed(`evt_${index}`));
  assert.deepEqual([...files], []);
  state.fail = () => false;
  spool.write(renamed("evt_last"));
  assert.equal(files.size, 1);
  assert.deepEqual(dropped(lines()), [["writeFailed", 101]]);
});

test("a new file that holds a part of its first line stays", () => {
  const { system, state, files } = memory((operation) => operation === "append");
  state.bytesOfFailedAppend = () => 1;
  open(system);
  assert.deepEqual([...files.values()], ["{"]);
});

test("only a file this writer has just created is handed over for removal", () => {
  for (const operation of ["folderSize", "create"] satisfies Operation[]) {
    const { system, calls } = memory((name) => name === operation);
    open(system).write(renamed("evt_1"));
    assert.ok(calls.every(([name]) => name !== "removeIfEmpty"));
  }
  const { system, state, calls } = memory();
  const spool = open(system);
  state.fail = (operation) => operation === "append";
  spool.write(renamed("evt_1"));
  assert.ok(calls.every(([name]) => name !== "removeIfEmpty"));
});

test("a removal that fails does not throw and changes no count", () => {
  const { system, state, files, lines } = memory((name) => name === "append" || name === "removeIfEmpty");
  const spool = open(system);
  spool.write(renamed("evt_1"));
  assert.deepEqual([...files.values()], ["", ""]);
  state.fail = () => false;
  spool.write(renamed("evt_2"));
  assert.deepEqual(dropped(lines()), [["writeFailed", 2]]);
});

test("every text of a line is well formed, identifiers included", () => {
  const { system, files, lines } = memory();
  const spool = open(system);
  spool.write(renamed("evt_\ud83d", "cut \ud83d", "ses_\ude42"));
  spool.write(renamed("evt_2", "\ude42 cut, whole 🙂"));
  assert.doesNotMatch([...files.values()].join(""), loneSurrogate);
  assert.deepEqual(
    lines()
      .slice(1)
      .map(({ id, sessionID, data }) => [id, sessionID, data.title]),
    [
      ["evt_\ufffd", "ses_\ufffd", "cut \ufffd"],
      ["evt_2", "ses_a", "\ufffd cut, whole 🙂"],
    ],
  );
});

test("counts grow while writing fails, also when the count itself cannot be written", () => {
  const { system, state, lines } = memory();
  const spool = open(system);
  state.fail = (operation) => operation === "append";
  for (const id of ["evt_1", "evt_2", "evt_3"]) spool.write(renamed(id));
  state.fail = () => false;
  spool.write(renamed("evt_4"));
  assert.deepEqual(dropped(lines()), [["writeFailed", 3]]);
  spool.write(renamed("evt_5"));
  assert.deepEqual(dropped(lines()), [["writeFailed", 3]]);
});

test("over 50 MB in the folder nothing is written and each line is counted", () => {
  const { system, state, calls, lines, files } = memory();
  const spool = open(system);
  const used = [...files.values()].join("").length;
  state.otherBytes = 50 * MB - used + 1;
  calls.length = 0;
  spool.write(renamed("evt_1"));
  spool.write(renamed("evt_2"));
  assert.deepEqual(new Set(calls.map(([operation]) => operation)), new Set(["folderSize"]));
  state.otherBytes = 0;
  spool.write(renamed("evt_3"));
  assert.deepEqual(dropped(lines()), [["sizeLimit", 2]]);
  assert.equal(lines().at(-1).id, "evt_3");
});

test("exactly 50 MB in the folder still takes a line", () => {
  const { system, state, lines, files } = memory();
  const spool = open(system);
  state.otherBytes = 50 * MB - [...files.values()].join("").length;
  spool.write(renamed("evt_1"));
  assert.equal(lines().at(-1).id, "evt_1");
});

test("a line of 64 KB is written, and one byte more is counted as oversized", () => {
  const { system, lines } = memory();
  const spool = open(system);
  spool.write(renamed("evt_1", "é".repeat(2) + "x".repeat(64 * KB - overhead - 4)));
  assert.equal(lines().at(-1).id, "evt_1");
  spool.write(renamed("evt_2", "é".repeat(2) + "x".repeat(64 * KB - overhead - 3)));
  assert.equal(lines().at(-1).id, "evt_1");
  spool.write(renamed("evt_3"));
  assert.deepEqual(dropped(lines()), [["oversized", 1]]);
});

test("each reason has its own line, numbered through, and only what was written is set back", () => {
  const { system, state, lines } = memory();
  const spool = open(system);
  for (const reason of DROP_REASONS) spool.count(reason);
  spool.count("callFailed");
  let appends = 0;
  state.fail = (operation) => operation === "append" && ++appends > 2;
  spool.write(renamed("evt_1"));
  state.fail = () => false;
  spool.write(renamed("evt_2"));
  assert.deepEqual(dropped(lines()), [
    ["writeFailed", 1],
    ["sizeLimit", 1],
    ["writeFailed", 1],
    ["oversized", 1],
    ["unexpectedEvent", 1],
    ["callFailed", 2],
  ]);
  const ids = lines()
    .map(({ id }) => id)
    .filter((id) => id.startsWith("dropped-"));
  assert.equal(new Set(ids).size, ids.length);
  assert.equal(ids[0], "dropped-0a1b2c3d4e5f-1");
});

test("close writes the pending counts before spool.closed", () => {
  const { system, lines } = memory();
  const spool = open(system);
  spool.count("unexpectedEvent");
  spool.close();
  assert.deepEqual(
    lines().map(({ kind }) => kind),
    ["spool.opened", "spool.dropped", "spool.closed"],
  );
});

test("the counts of two instances are separate", () => {
  const { system, files } = memory();
  const first = open(system, { randomBytes });
  const second = open(system, { randomBytes });
  first.count("callFailed");
  first.close();
  second.close();
  const [ofFirst = "", ofSecond = ""] = files.values();
  assert.deepEqual(dropped(parse(ofFirst)), [["callFailed", 1]]);
  assert.deepEqual(dropped(parse(ofSecond)), []);
});

test("on disk: owner-only files, no overwriting, and no file or folder where there was none", () => {
  const directory = join(root, "plain");
  mkdirSync(directory);
  const spool = open(systemFiles, { directory });
  spool.write(renamed("evt_1"));
  const file = join(directory, `server-4711-0a1b2c3d4e5f.${start}.jsonl`);
  assert.equal(statSync(file).mode & 0o777, 0o600);
  assert.deepEqual(
    parse(readFileSync(file, "utf8")).map(({ id }) => id),
    ["opened-0a1b2c3d4e5f", "evt_1"],
  );
  assert.throws(() => systemFiles.create(file), { code: "EEXIST" });
  assert.throws(() => systemFiles.append(join(directory, "absent.jsonl"), "line\n"), { code: "ENOENT" });
  assert.equal(systemFiles.folderSize(directory), statSync(file).size);
  assert.deepEqual(readdirSync(directory), [basename(file)]);
});

test("on disk: a missing folder is never created and is counted", () => {
  const directory = join(root, "missing");
  const spool = open(systemFiles, { directory });
  spool.write(renamed("evt_1"));
  assert.equal(existsSync(directory), false);
  mkdirSync(directory);
  spool.write(renamed("evt_2"));
  const lines = readdirSync(directory).flatMap((name) => parse(readFileSync(join(directory, name), "utf8")));
  assert.deepEqual(dropped(lines), [["writeFailed", 2]]);
});

test("on disk: a read-only folder and a read-only file each fail the line", () => {
  const directory = join(root, "read-only");
  mkdirSync(directory);
  const spool = open(systemFiles, { directory });
  for (const name of readdirSync(directory)) chmodSync(join(directory, name), 0o400);
  chmodSync(directory, 0o500);
  spool.write(renamed("evt_1"));
  spool.write(renamed("evt_2"));
  chmodSync(directory, 0o700);
  spool.write(renamed("evt_3"));
  const lines = readdirSync(directory).flatMap((name) => parse(readFileSync(join(directory, name), "utf8")));
  assert.deepEqual(dropped(lines), [["writeFailed", 2]]);
  assert.equal(readdirSync(directory).length, 2);
});

test("on disk: an empty file is removed and one with a byte stays", () => {
  const directory = join(root, "removed");
  mkdirSync(directory);
  const full = { ...systemFiles, append: () => assert.fail("the disk is full") };
  open(full, { directory }).write(renamed("evt_1"));
  assert.deepEqual(readdirSync(directory), []);
  const partial = join(directory, "partial.jsonl");
  writeFileSync(partial, "{");
  systemFiles.removeIfEmpty(partial);
  assert.equal(readFileSync(partial, "utf8"), "{");
});

test("on disk: a file that is gone when the folder is measured counts as nothing", () => {
  const directory = join(root, "measured");
  mkdirSync(directory);
  writeFileSync(join(directory, "other.jsonl"), "x".repeat(10));
  symlinkSync(join(directory, "absent.jsonl"), join(directory, "gone.jsonl"));
  assert.equal(systemFiles.folderSize(directory), 10);
});

function randomSource(seed: number): () => number {
  let state = seed;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let mixed = Math.imul(state ^ (state >>> 15), 1 | state);
    mixed = (mixed + Math.imul(mixed ^ (mixed >>> 7), 61 | mixed)) ^ mixed;
    return ((mixed ^ (mixed >>> 14)) >>> 0) / 2 ** 32;
  };
}

function randomEvents(random: () => number, length: number): unknown[] {
  const pick = <Value>(values: readonly Value[]): Value => values[Math.floor(random() * values.length)] as Value;
  const texts = ["Sample", "", "line\nbreak \u2028", '"quoted" \\', "測試 🙂", "cut \ud83d", "\ude42 cut"];
  const events = EVENT_TYPES.map((type) => JSON.parse(readFileSync(new URL(`events/${type}.json`, fixtures), "utf8")));
  return Array.from({ length }, (_, index) => {
    const event = structuredClone(pick(events));
    event.id = `evt_${index}`;
    event.created = start + Math.floor(random() * 10 ** 7);
    if ("title" in event.data) event.data.title = pick(texts);
    if (event.data.item && random() < 0.3) event.data.item.type = "synthetic";
    if (event.data.finish) event.data.finish = pick(["stop", "tool-calls"]);
    if (random() < 0.1) delete event.data[pick(Object.keys(event.data))];
    if (random() < 0.05) event.type = "session.archived";
    return event;
  });
}

function feed(events: readonly unknown[], spool: Spool): void {
  const sessions = createSessions({
    get: () => new Promise(() => {}),
    list: async () => ({ data: [], cursor: {} }),
    now: () => start,
    processStartedAt: start,
    recorder: spool,
  });
  for (const event of events) sessions.receive(event);
}

test("property: every line parses back to its observation, and two instances write equal evt_ lines", () => {
  for (let seed = 1; seed <= 50; seed += 1) {
    const events = randomEvents(randomSource(seed), 100);
    const evtLines = [randomBytes, randomBytes].map((bytes) => {
      const { system, files, lines } = memory();
      const spool = open(system, { randomBytes: bytes });
      feed(events, spool);
      spool.close();
      assert.doesNotMatch([...files.values()].join(""), loneSurrogate);
      return lines().filter(({ id }) => id.startsWith("evt_"));
    });
    const results = events.map(mapEvent);
    const observations = results.flatMap((result) => (result.outcome === "observation" ? [result.observation] : []));
    const expected = observations.map((observation) => wellFormed({ v: 1, ...observation }));
    assert.ok(expected.length > 0);
    assert.deepEqual(evtLines, [expected, expected], `seed ${seed}`);
  }
});

test("property: with files that fail at random, lines written and counts add up to the lines handed over", () => {
  for (let seed = 1; seed <= 200; seed += 1) {
    const random = randomSource(seed);
    let failedRemovals = 0;
    const { system, state, files, lines } = memory((operation) => {
      const fails = random() < 0.3;
      if (fails && operation === "removeIfEmpty") failedRemovals += 1;
      return fails;
    });
    const isPartial = random() < 0.5;
    state.bytesOfFailedAppend = () => (isPartial ? Math.floor(random() * 20) : 0);
    const spool = open(system);
    let handed = 1;
    for (let index = 0; index < 100; index += 1) {
      state.otherBytes = random() < 0.1 ? 51 * MB : 0;
      spool.write(renamed(`evt_${index}`, random() < 0.05 ? "x".repeat(64 * KB) : "Sample"));
      handed += 1;
    }
    state.otherBytes = 0;
    state.fail = () => false;
    spool.close();
    handed += 1;
    const counted = dropped(lines()).reduce((sum, [, count]) => sum + Number(count), 0);
    const written = lines().filter(({ kind }) => kind !== "spool.dropped").length;
    assert.equal(written + counted, handed, `seed ${seed}`);
    assert.ok(counted > 0);
    const emptyFiles = [...files.values()].filter((text) => text === "").length;
    assert.ok(isPartial ? emptyFiles <= failedRemovals : emptyFiles === failedRemovals, `seed ${seed}`);
  }
});

test("the shared valid lines hold every kind, source, focus and drop reason, as the writer writes them", () => {
  const text = readFileSync(new URL("spool/v1/valid.jsonl", fixtures), "utf8");
  assert.ok(text.endsWith("\n"));
  const lines = parse(text);
  assert.equal(text, lines.map((line) => `${JSON.stringify(line)}\n`).join(""));
  assert.ok(lines.every(({ v }) => v === 1));
  assert.equal(new Set(lines.map(({ id }) => id)).size, lines.length);
  const lookedUp = lines.filter(({ id }) => id.startsWith("seen-evt_"));
  assert.ok(lookedUp.length > 0);
  for (const { id, at } of lookedUp) assert.equal(lines.find((line) => `seen-${line.id}` === id)?.at, at);
  const values = (read: (line: ReturnType<typeof JSON.parse>) => unknown) =>
    [...new Set(lines.map(read).filter((value) => value !== undefined))].sort();
  assert.deepEqual(
    values(({ kind }) => kind),
    [
      ...["input.minute", "owner.answered", "owner.asked", "pause.ended", "pause.started", "pin.ended", "pin.started"],
      ...["prompt.sent", "response.finished", "result.viewed", "run.alive", "run.ended", "run.started"],
      ...["screen.locked", "screen.unlocked", "session.removed", "session.seen"],
      ...["spool.closed", "spool.dropped", "spool.opened", "system.slept", "system.woke", "timezone.changed"],
      ...["view.alive", "view.changed", "view.closed"],
    ],
  );
  assert.deepEqual(
    values(({ source }) => source),
    ["manual", "opencode.import", "opencode.server", "opencode.tui", "presence"],
  );
  assert.deepEqual(
    values(({ data }) => data.focus),
    ["focused", "notFocused", "unknown"],
  );
  assert.deepEqual(
    values(({ data }) => data.reason),
    [...DROP_REASONS].sort(),
  );
});

test("the shared invalid files hold one line each, and only the damaged one has no newline", () => {
  const folder = new URL("spool/v1/invalid/", fixtures);
  const names = ["damaged", "notJSON", "oversized", "unknownKind", "unsupportedVersion", "wrongShape"];
  assert.deepEqual(
    readdirSync(folder).sort(),
    names.map((name) => `${name}.jsonl`),
  );
  for (const name of names) {
    const text = readFileSync(new URL(`${name}.jsonl`, folder), "utf8");
    assert.equal(text.split("\n").length, name === "damaged" ? 1 : 2);
    assert.equal(Buffer.byteLength(text) > 64 * KB, name === "oversized");
  }
});

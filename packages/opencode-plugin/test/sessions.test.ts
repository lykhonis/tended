import assert from "node:assert/strict";
import { readFileSync } from "node:fs";
import { test } from "node:test";
import { setImmediate as settled } from "node:timers/promises";
import { startRunAlive } from "../src/alive.ts";
import type { EventType } from "../src/map.ts";
import type { DropReason, Observation } from "../src/observation.ts";
import { createSessions, type SessionsOptions } from "../src/sessions.ts";

const processStartedAt = 1_768_467_000_000.25;
const now = 1_768_467_660_000;
const minute = 29_474_461;
const session = "ses_sample0000000000000000001";
const child = "ses_sample0000000000000000002";
const fork = "ses_sample0000000000000000003";

const fixture = (type: EventType) =>
  JSON.parse(readFileSync(new URL(`../../fixtures/events/${type}.json`, import.meta.url), "utf8"));

const info = (id: string, changes: object = {}) => ({
  id,
  projectID: "prj_sample",
  location: { directory: "/work/sample" },
  title: "Sample title",
  cost: 0,
  time: { created: 1_768_000_000_000, updated: now - 1_000 },
  ...changes,
});

const facts = {
  directory: "/work/sample",
  projectID: "prj_sample",
  title: "Sample title",
  createdAt: 1_768_000_000_000,
};

const running = (id: string, time: object = {}, changes: object = {}) =>
  info(id, { time: { created: 1_768_000_000_000, updated: now - 1_000, busy: now - 2_000, ...time }, ...changes });

function start(calls: Partial<Pick<SessionsOptions, "get" | "list">> = {}) {
  const written: Observation[] = [];
  const counted: DropReason[] = [];
  const gets: unknown[] = [];
  const lists: unknown[] = [];
  const { get = async ({ sessionID }) => info(sessionID), list = async () => ({ data: [], cursor: {} }) } = calls;
  const sessions = createSessions({
    get: (input) => {
      gets.push(input);
      return get(input);
    },
    list: (input) => {
      lists.push(input);
      return list(input);
    },
    now: () => now,
    processStartedAt,
    recorder: { write: (observation) => written.push(observation), count: (reason) => counted.push(reason) },
  });
  const ids = () => written.map(({ id }) => id);
  return { sessions, written, counted, gets, lists, ids };
}

const pages =
  (...all: object[][]): SessionsOptions["list"] =>
  async ({ cursor }) => {
    const index = Number(cursor ?? 0);
    return { data: all[index] ?? [], cursor: { next: index < all.length ? `${index + 1}` : null } };
  };

test("the first event of an unknown session is followed by one lookup, its second by none", async () => {
  const { sessions, written, gets } = start();
  const first = fixture("session.execution.started");
  sessions.receive(first);
  assert.deepEqual(
    written.map(({ id }) => id),
    [first.id],
    "the event's own observation does not wait",
  );
  await settled();
  assert.deepEqual(gets, [{ sessionID: session }]);
  assert.deepEqual(written[1], {
    id: `seen-${first.id}`,
    source: "opencode.server",
    kind: "session.seen",
    at: first.created,
    sessionID: session,
    data: facts,
  });
  sessions.receive(fixture("session.viewed"));
  await settled();
  assert.equal(gets.length, 1);
  assert.equal(written.length, 3);
});

test("a created or removed session is not looked up, and a created one is known", async () => {
  const { sessions, gets, written } = start();
  sessions.receive(fixture("session.deleted"));
  sessions.receive(fixture("session.created"));
  const later = fixture("session.execution.started");
  sessions.receive({ ...later, data: { sessionID: child } });
  await settled();
  assert.deepEqual(gets, []);
  assert.equal(written.length, 3);
});

test("an event that is unexpected is counted, and one that gives nothing is not; neither is looked up", async () => {
  const { sessions, gets, written, counted } = start();
  sessions.receive({ ...fixture("session.renamed"), data: { sessionID: session } });
  assert.deepEqual(counted, ["unexpectedEvent"]);
  sessions.receive({ ...fixture("session.renamed"), type: "session.archived" });
  await settled();
  assert.deepEqual([gets, written, counted.length], [[], [], 1]);
});

test("a fork is looked up also when it is known, and has a parent only when the answer has one", async () => {
  const event = fixture("session.forked");
  const { sessions, gets, written } = start();
  sessions.receive(event);
  assert.deepEqual(written, []);
  await settled();
  assert.deepEqual(
    written.map(({ id, at, sessionID, data }) => ({ id, at, sessionID, data })),
    [{ id: `seen-${event.id}`, at: event.created, sessionID: fork, data: facts }],
  );
  sessions.receive({ ...event, id: "evt_again" });
  await settled();
  assert.equal(gets.length, 2);

  const withParent = start({ get: async ({ sessionID }) => info(sessionID, { parentID: child }) });
  withParent.sessions.receive(event);
  await settled();
  assert.deepEqual(withParent.written[0]?.data, { ...facts, parentID: child });
});

test("an answer without a title gives the other facts and counts nothing", async () => {
  const { title: _, ...withoutTitle } = info(session);
  const { sessions, written, counted } = start({ get: async () => withoutTitle });
  sessions.receive(fixture("session.execution.started"));
  await settled();
  const { title: __, ...expected } = facts;
  assert.deepEqual(written[1]?.data, expected);
  assert.deepEqual(counted, []);
});

test("a lookup or a listing with a time outside the limits is one failed call", async () => {
  for (const created of [-1, 253_402_300_800_000]) {
    const time = { created, updated: now - 1_000, busy: now - 2_000 };
    const lookup = start({ get: async ({ sessionID }) => info(sessionID, { time }) });
    lookup.sessions.receive(fixture("session.execution.started"));
    await settled();
    assert.deepEqual([lookup.written.length, lookup.counted], [1, ["callFailed"]]);

    const listing = start({ list: async () => ({ data: [info(session, { time })], cursor: {} }) });
    await listing.sessions.rebuild();
    assert.deepEqual([listing.written, listing.counted], [[], ["callFailed"]]);
  }
});

test("two events during one lookup give one call", async () => {
  let answer = (_: unknown) => {};
  const { sessions, gets, ids } = start({
    get: () =>
      new Promise((resolve) => {
        answer = resolve;
      }),
  });
  const first = fixture("session.execution.started");
  const second = fixture("session.viewed");
  sessions.receive(first);
  sessions.receive(second);
  assert.equal(gets.length, 1);
  answer(info(session));
  await settled();
  assert.deepEqual(ids(), [first.id, second.id, `seen-${first.id}`]);
  assert.equal(gets.length, 1);
});

for (const [name, get] of [
  ["rejects", () => Promise.reject(new Error("no answer"))],
  [
    "throws",
    () => {
      throw new Error("no call");
    },
  ],
  ["returns nothing", async () => undefined],
  ["returns a session without a folder", async () => info(session, { location: {} })],
] satisfies [string, SessionsOptions["get"]][]) {
  test(`a lookup that ${name} is counted, and the next event tries again`, async () => {
    const { sessions, counted, gets, ids } = start({ get });
    const first = fixture("session.execution.started");
    const second = fixture("session.viewed");
    sessions.receive(first);
    await settled();
    assert.deepEqual(counted, ["callFailed"]);
    sessions.receive(second);
    await settled();
    assert.equal(gets.length, 2);
    assert.deepEqual(ids(), [first.id, second.id]);
  });
}

test("a start opens a run and each of the three ends closes it", () => {
  const { sessions } = start();
  for (const end of ["succeeded", "failed", "interrupted"] as const) {
    sessions.receive(fixture("session.execution.started"));
    assert.deepEqual([...sessions.open], [session]);
    sessions.receive(fixture(`session.execution.${end}`));
    assert.deepEqual([...sessions.open], []);
  }
});

function signsOfLifeAfterAnInterval(openSessions: ReadonlySet<string>): readonly Observation[] {
  const written: Observation[] = [];
  let pass = () => {};
  startRunAlive({
    openSessions,
    now: () => now,
    every: (_, run) => {
      pass = run;
      return () => {};
    },
    write: (observation) => written.push(observation),
  });
  pass();
  return written;
}

const ENDS = ["session.execution.succeeded", "session.execution.failed", "session.execution.interrupted"] as const;
const unusableTimes = [
  ["a time above the limits", 253_402_300_800_000],
  ["a negative time", -1],
  ["no time", undefined],
] as const;

for (const end of ENDS)
  for (const [name, created] of unusableTimes) {
    test(`${end} with ${name} is counted and ends a run that the rebuild took`, async () => {
      const { sessions, written, counted } = start({ list: pages([running(session)]) });
      await sessions.rebuild();
      assert.equal(signsOfLifeAfterAnInterval(sessions.open).length, 1);
      const before = written.length;
      sessions.receive({ ...fixture(end), created });
      await settled();
      assert.deepEqual([written.length, counted], [before, ["unexpectedEvent"]]);
      assert.deepEqual(signsOfLifeAfterAnInterval(sessions.open), []);
    });

    test(`${end} with ${name} is counted and ends a run before the rebuild, which does not take it`, async () => {
      const { sessions, written, counted } = start({ list: pages([running(session)]) });
      sessions.receive(fixture("session.execution.started"));
      sessions.receive({ ...fixture(end), created });
      assert.deepEqual(signsOfLifeAfterAnInterval(sessions.open), []);
      await sessions.rebuild();
      assert.deepEqual(counted, ["unexpectedEvent"]);
      assert.ok(written.every(({ kind }) => kind !== "run.alive"));
      assert.deepEqual(signsOfLifeAfterAnInterval(sessions.open), []);
    });
  }

for (const [name, created] of unusableTimes) {
  test(`a start with ${name} is counted and opens no run`, () => {
    const { sessions, written, counted } = start();
    sessions.receive({ ...fixture("session.execution.started"), created });
    assert.deepEqual([written, counted], [[], ["unexpectedEvent"]]);
    assert.deepEqual(signsOfLifeAfterAnInterval(sessions.open), []);
  });
}

test("the rebuild takes a run under way with its facts and one sign of life, and no start", async () => {
  const { sessions, written, gets, counted } = start({ list: pages([running("ses_a", { idle: now - 3_000 })]) });
  await sessions.rebuild();
  assert.deepEqual(written, [
    {
      id: `seen-ses_a-${now - 1_000}`,
      source: "opencode.server",
      kind: "session.seen",
      at: now,
      sessionID: "ses_a",
      data: facts,
    },
    {
      id: `alive-ses_a-${minute}`,
      source: "opencode.server",
      kind: "run.alive",
      at: now,
      sessionID: "ses_a",
      data: {},
    },
  ]);
  assert.deepEqual([...sessions.open], ["ses_a"]);
  const event = { ...fixture("session.viewed"), data: { sessionID: "ses_a", idle: now } };
  sessions.receive(event);
  await settled();
  assert.deepEqual([gets, counted], [[], []]);
});

test("the rebuild takes a subagent, and a session without a title or an idle time", async () => {
  const { title: _, ...untitled } = running("ses_untitled");
  const { sessions, written, counted } = start({
    list: pages([running("ses_child", {}, { parentID: "ses_parent" }), untitled]),
  });
  await sessions.rebuild();
  const { title: __, ...withoutTitle } = facts;
  assert.deepEqual(
    written.filter(({ kind }) => kind === "session.seen").map(({ data }) => data),
    [{ ...facts, parentID: "ses_parent" }, withoutTitle],
  );
  assert.deepEqual([...sessions.open], ["ses_child", "ses_untitled"]);
  assert.deepEqual(counted, []);
});

test("the rebuild leaves a session that is idle, was never busy, or was busy before the process started", async () => {
  const { sessions, written } = start({
    list: pages([
      running("ses_idle", { idle: now - 1_000 }),
      running("ses_same", { idle: now - 2_000 }),
      info("ses_never"),
      running("ses_stale", { busy: Math.floor(processStartedAt) }),
    ]),
  });
  await sessions.rebuild();
  assert.deepEqual([written, [...sessions.open]], [[], []]);
});

test("the rebuild asks for pages of 200 with the cursor and takes a run from the second page", async () => {
  const { sessions, lists } = start({ list: pages([info("ses_a")], [running("ses_b")]) });
  await sessions.rebuild();
  assert.deepEqual(lists, [{ limit: 200 }, { limit: 200, cursor: "1" }, { limit: 200, cursor: "2" }]);
  assert.deepEqual([...sessions.open], ["ses_b"]);
});

test("the rebuild stops at the first session updated before the process started", async () => {
  const old = running("ses_old", { updated: Math.floor(processStartedAt) });
  const { sessions, lists } = start({ list: pages([running("ses_a"), old, running("ses_b")], [running("ses_c")]) });
  await sessions.rebuild();
  assert.equal(lists.length, 1);
  assert.deepEqual([...sessions.open], ["ses_a"]);
});

test("the rebuild stops at an empty page although it has a cursor, and when there is no cursor", async () => {
  const empty = start({ list: async () => ({ data: [], cursor: { next: "more" } }) });
  await empty.sessions.rebuild();
  assert.equal(empty.lists.length, 1);
  for (const cursor of [{}, { next: null }]) {
    const last = start({ list: async () => ({ data: [running("ses_a")], cursor }) });
    await last.sessions.rebuild();
    assert.equal(last.lists.length, 1);
    assert.deepEqual([...last.sessions.open], ["ses_a"]);
  }
});

test("a session whose end arrived during the rebuild is not added, and one that starts again stays open", async () => {
  let answer = (_: Awaited<ReturnType<SessionsOptions["list"]>>) => {};
  const { sessions, ids } = start({
    list: () =>
      new Promise((resolve) => {
        answer = resolve;
      }),
  });
  const rebuilt = sessions.rebuild();
  const ended = fixture("session.execution.succeeded");
  sessions.receive(ended);
  answer({ data: [running(session)], cursor: {} });
  await rebuilt;
  assert.deepEqual([...sessions.open], []);
  assert.deepEqual(
    ids().filter((id) => id.startsWith("alive-")),
    [],
  );
  sessions.receive(fixture("session.execution.started"));
  assert.deepEqual([...sessions.open], [session]);
});

for (const [name, list] of [
  ["rejects", () => Promise.reject(new Error("no answer"))],
  [
    "throws",
    () => {
      throw new Error("no call");
    },
  ],
  [
    "fails on the second page",
    async ({ cursor }) => {
      if (cursor) throw new Error("no answer");
      return { data: [running("ses_a")], cursor: { next: "1" } };
    },
  ],
  ["returns a session without its times", async () => ({ data: [info("ses_a", { time: {} })], cursor: {} })],
] satisfies [string, SessionsOptions["list"]][]) {
  test(`a list that ${name} is counted, and the set stays as the events make it`, async () => {
    const { sessions, counted, written } = start({ list });
    sessions.receive(fixture("session.execution.started"));
    await sessions.rebuild();
    assert.deepEqual(counted, ["callFailed"]);
    assert.deepEqual([...sessions.open], [session]);
    assert.ok(written.every(({ kind }) => kind !== "run.alive"));
  });
}

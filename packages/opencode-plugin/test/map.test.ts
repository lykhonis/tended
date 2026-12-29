import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { test } from "node:test";
import { EVENT_TYPES, type EventType, mapEvent } from "../src/map.ts";

const events = new URL("../../fixtures/events/", import.meta.url);
const GLOBAL_FORM = "form.created.global";
const fixture = (type: EventType | typeof GLOBAL_FORM) =>
  JSON.parse(readFileSync(new URL(`${type}.json`, events), "utf8"));

const session = "ses_sample0000000000000000001";
const unexpected = { outcome: "unexpectedEvent" };
const nothing = { outcome: "nothing" };

const expected: Record<
  Exclude<EventType, "session.forked">,
  { kind: string; sessionID?: string; data: object; needed: string[] }
> = {
  "session.created": {
    kind: "session.seen",
    sessionID: "ses_sample0000000000000000002",
    data: {
      directory: "/work/sample",
      projectID: "prj_sample000000000000000001",
      parentID: session,
      title: "Sample subagent",
      createdAt: 1768467601000,
    },
    needed: ["data.location.directory", "data.projectID"],
  },
  "session.renamed": { kind: "session.seen", data: { title: "Sample title" }, needed: ["data.title"] },
  "session.moved": {
    kind: "session.seen",
    data: { directory: "/work/other", projectID: "prj_sample000000000000000002" },
    needed: ["data.location.directory", "data.projectID"],
  },
  "session.deleted": { kind: "session.removed", data: {}, needed: [] },
  "session.inbox.enqueued": {
    kind: "prompt.sent",
    data: { messageID: "msg_sample000000000000000002", automation: false },
    needed: ["data.inboxID", "data.item", "data.item.type", "data.item.payload"],
  },
  "session.execution.started": { kind: "run.started", data: {}, needed: [] },
  "session.execution.succeeded": { kind: "run.ended", data: { outcome: "succeeded" }, needed: [] },
  "session.execution.failed": { kind: "run.ended", data: { outcome: "failed" }, needed: [] },
  "session.execution.interrupted": { kind: "run.ended", data: { outcome: "interrupted" }, needed: [] },
  "session.step.ended": {
    kind: "response.finished",
    data: { outputTokens: 345 },
    needed: ["data.finish", "data.tokens.output"],
  },
  "session.viewed": { kind: "result.viewed", data: { finishedAt: 1768467611500 }, needed: ["data.idle"] },
  "permission.asked": {
    kind: "owner.asked",
    data: { requestID: "per_sample000000000000000001", type: "permission" },
    needed: ["data.id"],
  },
  "permission.replied": {
    kind: "owner.answered",
    data: { requestID: "per_sample000000000000000001", type: "permission" },
    needed: ["data.requestID"],
  },
  "form.created": {
    kind: "owner.asked",
    data: { requestID: "frm_sample000000000000000001", type: "form" },
    needed: ["data.form.id"],
  },
  "form.replied": {
    kind: "owner.answered",
    data: { requestID: "frm_sample000000000000000001", type: "form" },
    needed: ["data.id"],
  },
  "form.cancelled": {
    kind: "owner.answered",
    data: { requestID: "frm_sample000000000000000002", type: "form" },
    needed: ["data.id"],
  },
};

const mappedTypes = EVENT_TYPES.filter((type) => type !== "session.forked");

function mapped(event: unknown) {
  const result = mapEvent(event);
  assert.ok(result.outcome === "observation", `gave ${result.outcome}`);
  return result.observation;
}

function change(event: unknown, path: string, value?: unknown): unknown {
  const keys = path.split(".");
  const last = keys.pop() ?? "";
  const copy = JSON.parse(JSON.stringify(event));
  const parent = keys.reduce((object, key) => object[key], copy);
  assert.ok(last in parent, `${path} is in the fixture`);
  if (value === undefined) delete parent[last];
  else parent[last] = value;
  return copy;
}

test("there is one fixture for each event type, and one for a form of no session", () => {
  assert.deepEqual(readdirSync(events).sort(), [...EVENT_TYPES, GLOBAL_FORM].map((name) => `${name}.json`).sort());
});

for (const type of mappedTypes) {
  const { kind, sessionID = session, data, needed } = expected[type];
  const needsOfEveryEvent = [
    "id",
    "created",
    "data",
    type === "form.created" ? "data.form.sessionID" : "data.sessionID",
  ];

  test(`${type} gives ${kind} with the values of its fields`, () => {
    const event = fixture(type);
    assert.deepEqual(mapEvent(event), {
      outcome: "observation",
      eventType: type,
      observation: { id: event.id, source: "opencode.server", kind, at: event.created, sessionID, data },
    });
  });

  for (const path of [...needsOfEveryEvent, ...needed]) {
    test(`${type} without ${path}, or with another type there, is unexpected`, () => {
      const namesItsRun = kind === "run.ended" && (path === "id" || path === "created");
      const outcome = namesItsRun ? { ...unexpected, endedSessionID: session } : unexpected;
      for (const wrong of [undefined, null, true, []])
        assert.deepEqual(mapEvent(change(fixture(type), path, wrong)), outcome);
    });
  }

  test(`${type} is written with another location and with none`, () => {
    const { location: _, ...event } = fixture(type);
    const observation = mapped(event);
    assert.deepEqual(mapped({ ...event, location: { directory: "/work/elsewhere" } }), observation);
  });
}

test("times and counts are whole numbers", () => {
  assert.deepEqual(mapEvent(change(fixture("session.renamed"), "created", 1.5)), unexpected);
  assert.deepEqual(mapEvent(change(fixture("session.viewed"), "data.idle", "1768467611500")), unexpected);
  assert.deepEqual(mapEvent(change(fixture("session.step.ended"), "data.tokens.output", 0.5)), unexpected);
});

const latest = 253_402_300_799_999;
const most = 1_000_000_000;
const limits: [EventType, string, number][] = [
  ["session.renamed", "created", latest],
  ["session.created", "created", latest],
  ["session.forked", "created", latest],
  ["session.viewed", "data.idle", latest],
  ["session.step.ended", "data.tokens.output", most],
];
for (const [type, path, limit] of limits) {
  test(`${path} of ${type} is taken from 0 to ${limit}, and is unexpected outside`, () => {
    for (const value of [0, limit])
      assert.notDeepEqual(mapEvent(change(fixture(type), path, value)), unexpected, `${value}`);
    for (const value of [-1, limit + 1, Number.MAX_SAFE_INTEGER, Number.MIN_SAFE_INTEGER])
      assert.deepEqual(mapEvent(change(fixture(type), path, value)), unexpected, `${value}`);
  });
}

test("a form that belongs to no session gives nothing and counts nothing", () => {
  assert.deepEqual(mapEvent(fixture(GLOBAL_FORM)), nothing);
  for (const type of ["form.replied", "form.cancelled"] as const)
    assert.deepEqual(mapEvent(change(fixture(type), "data.sessionID", "global")), nothing);
});

test("session.created has parent and title only when the event has them", () => {
  const event = change(change(fixture("session.created"), "data.parentID"), "data.title");
  assert.deepEqual(mapped(event).data, {
    directory: "/work/sample",
    projectID: "prj_sample000000000000000001",
    createdAt: 1768467601000,
  });
});

test("session.created with a parent or a title of another type is unexpected", () => {
  for (const path of ["data.parentID", "data.title"])
    assert.deepEqual(mapEvent(change(fixture("session.created"), path, 1)), unexpected);
});

test("session.moved takes the folder from its data, not from the event's location", () => {
  const event = { ...fixture("session.moved"), location: { directory: "/work/elsewhere" } };
  assert.deepEqual(mapped(event).data, { directory: "/work/other", projectID: "prj_sample000000000000000002" });
});

test("session.forked gives no observation and asks for a lookup of the new session", () => {
  const event = fixture("session.forked");
  assert.deepEqual(mapEvent(event), {
    outcome: "lookup",
    trigger: { eventID: event.id, at: event.created, sessionID: "ses_sample0000000000000000003" },
  });
  for (const path of ["id", "created", "data.sessionID"]) assert.deepEqual(mapEvent(change(event, path)), unexpected);
});

test("a prompt is an automation exactly when its metadata has the key", () => {
  const withMetadata = (metadata?: unknown) =>
    mapped(change(fixture("session.inbox.enqueued"), "data.item.payload.metadata", metadata)).data;
  const messageID = "msg_sample000000000000000002";
  assert.deepEqual(withMetadata(), { messageID, automation: false });
  assert.deepEqual(withMetadata({}), { messageID, automation: false });
  for (const value of [{ id: "aut_sample" }, false, null])
    assert.deepEqual(withMetadata({ automation: value }), { messageID, automation: true });
  assert.deepEqual(
    mapEvent(change(fixture("session.inbox.enqueued"), "data.item.payload.metadata", "automation")),
    unexpected,
  );
});

test("an inbox item that is not from the user gives nothing", () => {
  for (const type of ["synthetic", "compaction", "move"])
    assert.deepEqual(mapEvent(change(fixture("session.inbox.enqueued"), "data.item.type", type)), nothing);
});

test("the observation of a prompt has the keys of its shape and nowhere its text", () => {
  const observation = mapped(fixture("session.inbox.enqueued"));
  assert.deepEqual(Object.keys(observation).sort(), ["at", "data", "id", "kind", "sessionID", "source"]);
  assert.deepEqual(Object.keys(observation.data).sort(), ["automation", "messageID"]);
  assert.doesNotMatch(JSON.stringify(observation), /SAMPLE/);
});

test("a step that did not finish the response gives nothing", () => {
  for (const finish of ["tool-calls", "length", "content-filter", "error", "unknown"])
    assert.deepEqual(mapEvent(change(fixture("session.step.ended"), "data.finish", finish)), nothing);
});

test("an unknown type, and what is no event, give nothing and count nothing", () => {
  for (const event of [{ ...fixture("session.renamed"), type: "session.archived" }, {}, null, undefined, "text", 1, []])
    assert.deepEqual(mapEvent(event), nothing);
});

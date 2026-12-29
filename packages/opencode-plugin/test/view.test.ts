import assert from "node:assert/strict";
import { createHash } from "node:crypto";
import { test } from "node:test";
import { ALIVE_INTERVAL_MS } from "../src/alive.ts";
import type { ViewObservation } from "../src/observation.ts";
import { nextView, openView, type Route, type ViewInput, type ViewState } from "../src/view.ts";

const start = 1_768_467_600_000;
const instanceID = "0a1b2c3d4e5f";
const home = { type: "home" };
const session = (sessionID: string) => ({ type: "session", sessionID });
const toRoute = (route: Route): ViewInput => ({ type: "route", route });
const focus: ViewInput = { type: "focus" };
const blur: ViewInput = { type: "blur" };
const key: ViewInput = { type: "key" };
const suspend: ViewInput = { type: "suspend" };

function open(route: Route = session("ses_a"), id = instanceID) {
  const written: ViewObservation[] = [];
  const clock = { now: start };
  const terminal = { suspended: false };
  const timers: { milliseconds: number; run: () => void }[] = [];
  const view = openView({
    instanceID: id,
    isSuspended: () => terminal.suspended,
    now: () => clock.now,
    every: (milliseconds, run) => {
      const timer = { milliseconds, run };
      timers.push(timer);
      return () => timers.splice(timers.indexOf(timer), 1);
    },
    write: (observation) => written.push(observation),
  });
  const pass = () => {
    clock.now += ALIVE_INTERVAL_MS;
    for (const { run } of timers) run();
  };
  const receive = (...inputs: readonly ViewInput[]) => {
    for (const input of inputs) view.receive(input);
  };
  receive(toRoute(route));
  const seen = () =>
    written.map((observation) => [
      observation.kind,
      observation.sessionID,
      ...(observation.kind === "view.changed" ? [observation.data.focus] : []),
    ]);
  return { written, terminal, timers, pass, receive, seen, close: view.close };
}

test("the first route is written with the focus unknown, also when it is not a session", () => {
  assert.deepEqual(open(home).seen(), [["view.changed", undefined, "unknown"]]);
  assert.deepEqual(open().written, [
    {
      id: `tui-${instanceID}-1`,
      source: "opencode.tui",
      kind: "view.changed",
      at: start,
      sessionID: "ses_a",
      data: { instanceID, focus: "unknown" },
    },
  ]);
});

test("a second start begins again with unknown, the new instance and the counter 1", () => {
  const first = open();
  first.receive(focus);
  first.close();
  assert.deepEqual(open(session("ses_a"), "5f4e3d2c1b0a").written, [
    {
      id: "tui-5f4e3d2c1b0a-1",
      source: "opencode.tui",
      kind: "view.changed",
      at: start,
      sessionID: "ses_a",
      data: { instanceID: "5f4e3d2c1b0a", focus: "unknown" },
    },
  ]);
});

test("the focus follows the events of the terminal, and a key press only settles unknown", () => {
  const cases: readonly (readonly [ViewState["focus"], ViewInput, ViewState["focus"]])[] = [
    ["unknown", focus, "focused"],
    ["unknown", blur, "notFocused"],
    ["unknown", key, "focused"],
    ["focused", focus, "focused"],
    ["focused", blur, "notFocused"],
    ["focused", key, "focused"],
    ["notFocused", focus, "focused"],
    ["notFocused", blur, "notFocused"],
    ["notFocused", key, "notFocused"],
    ["unknown", suspend, "unknown"],
    ["focused", suspend, "unknown"],
    ["notFocused", suspend, "notFocused"],
  ];
  for (const [before, input, after] of cases)
    assert.deepEqual(
      nextView({ sessionID: "ses_a", focus: before }, input),
      { sessionID: "ses_a", focus: after },
      `${input.type} while ${before}`,
    );
});

test("a route change keeps the focus", () => {
  for (const state of ["unknown", "focused", "notFocused"] as const)
    assert.deepEqual(nextView({ sessionID: "ses_a", focus: state }, toRoute(session("ses_b"))), {
      sessionID: "ses_b",
      focus: state,
    });
});

test("writes each change of session and focus once", () => {
  const { receive, seen } = open();
  receive(toRoute(session("ses_a")), focus, focus, key, toRoute(session("ses_b")), toRoute(session("ses_b")));
  receive(blur, blur, key, toRoute(session("ses_a")), focus);
  assert.deepEqual(seen(), [
    ["view.changed", "ses_a", "unknown"],
    ["view.changed", "ses_a", "focused"],
    ["view.changed", "ses_b", "focused"],
    ["view.changed", "ses_b", "notFocused"],
    ["view.changed", "ses_a", "notFocused"],
    ["view.changed", "ses_a", "focused"],
  ]);
});

test("a blur as the first event gives notFocused, and a later key press changes nothing", () => {
  const { receive, seen } = open();
  receive(blur, key, key);
  assert.deepEqual(seen(), [
    ["view.changed", "ses_a", "unknown"],
    ["view.changed", "ses_a", "notFocused"],
  ]);
});

test("a route that is not a session gives no sessionID", () => {
  const { written, receive } = open();
  receive(toRoute(home), toRoute({ type: "plugin", sessionID: "ses_b" }), focus);
  assert.deepEqual(
    written.map((observation) => "sessionID" in observation),
    [true, false, false],
  );
});

test("writes a sign of life at every interval while focused, and none otherwise", () => {
  const { written, timers, pass, receive, seen } = open();
  assert.deepEqual(
    timers.map(({ milliseconds }) => milliseconds),
    [60_000],
  );
  pass();
  receive(focus);
  pass();
  pass();
  receive(blur);
  pass();
  assert.deepEqual(seen(), [
    ["view.changed", "ses_a", "unknown"],
    ["view.changed", "ses_a", "focused"],
    ["view.alive", "ses_a"],
    ["view.alive", "ses_a"],
    ["view.changed", "ses_a", "notFocused"],
  ]);
  assert.deepEqual(written[2], {
    id: `tui-${instanceID}-3`,
    source: "opencode.tui",
    kind: "view.alive",
    at: start + 2 * ALIVE_INTERVAL_MS,
    sessionID: "ses_a",
    data: { instanceID },
  });
});

test("a suspension turns focused into unknown once, and a focus event or a key press after it settles the focus", () => {
  for (const settling of [focus, key]) {
    const { terminal, receive, seen } = open();
    receive(focus);
    terminal.suspended = true;
    receive(suspend, suspend, focus, key, blur);
    terminal.suspended = false;
    receive(settling);
    assert.deepEqual(seen(), [
      ["view.changed", "ses_a", "unknown"],
      ["view.changed", "ses_a", "focused"],
      ["view.changed", "ses_a", "unknown"],
      ["view.changed", "ses_a", "focused"],
    ]);
  }
});

test("a suspension keeps notFocused, and only a focus event after it changes that", () => {
  const { terminal, receive, seen } = open();
  receive(blur);
  terminal.suspended = true;
  receive(suspend, focus, key, blur);
  terminal.suspended = false;
  receive(key);
  assert.deepEqual(seen(), [
    ["view.changed", "ses_a", "unknown"],
    ["view.changed", "ses_a", "notFocused"],
  ]);
  receive(focus);
  assert.deepEqual(seen().at(-1), ["view.changed", "ses_a", "focused"]);
});

test("a sign of life that is due while suspended is not written, also when no input told of the suspension", () => {
  const { terminal, pass, receive, seen } = open();
  receive(focus);
  terminal.suspended = true;
  pass();
  pass();
  terminal.suspended = false;
  pass();
  assert.deepEqual(seen(), [
    ["view.changed", "ses_a", "unknown"],
    ["view.changed", "ses_a", "focused"],
    ["view.changed", "ses_a", "unknown"],
  ]);
});

test("closing writes view.closed last and stops the signs of life", () => {
  const { written, timers, pass, receive, close } = open();
  receive(focus);
  close();
  pass();
  assert.deepEqual(timers, []);
  assert.deepEqual(written.slice(2), [
    {
      id: `tui-${instanceID}-3`,
      source: "opencode.tui",
      kind: "view.closed",
      at: start,
      data: { instanceID },
    },
  ]);
});

test("nothing written holds the key", () => {
  const { written, receive } = open();
  const pressed = { type: "key", name: "secretkey", sequence: "secretkey" } as const;
  receive(pressed, blur, pressed);
  assert.equal(written.length, 3);
  assert.doesNotMatch(JSON.stringify(written), /secretkey/);
});

test("property: the last view.changed is the current state, and focused needs a focus event or a key press", () => {
  const steps = [
    focus,
    blur,
    key,
    toRoute(home),
    toRoute(session("ses_a")),
    toRoute(session("ses_b")),
    suspend,
    "resume",
    "interval",
  ] as const;
  for (let seed = 1; seed <= 500; seed += 1) {
    const { written, terminal, receive, pass } = open();
    let front: Route = session("ses_a");
    let counted: ViewInput[] = [];
    const lastReport = () => counted.filter(({ type }) => type === "focus" || type === "blur").at(-1);
    for (const byte of createHash("sha512").update(`${seed}`).digest()) {
      const step = steps[byte % steps.length] ?? "interval";
      const before = written.length;
      if (step === "interval") pass();
      else if (step === "resume") terminal.suspended = false;
      else {
        if (step.type === "suspend") terminal.suspended = true;
        receive(step);
        if (step.type === "route") front = step.route;
        else if (!terminal.suspended) counted.push(step);
        else if (lastReport() !== blur) counted = [];
      }

      const settledBy = lastReport() ?? counted.find(({ type }) => type === "key");
      const expectedFocus: ViewState["focus"] =
        settledBy === undefined ? "unknown" : settledBy === blur ? "notFocused" : "focused";
      const last = written.filter((observation) => observation.kind === "view.changed").at(-1);
      assert.deepEqual([last?.sessionID, last?.data.focus], [front.sessionID, expectedFocus], `seed ${seed}`);
      const signs = written.slice(before).filter(({ kind }) => kind === "view.alive").length;
      assert.equal(signs, step === "interval" && expectedFocus === "focused" ? 1 : 0, `seed ${seed}`);
    }

    const changes = written.filter((observation) => observation.kind === "view.changed");
    for (const [index, { sessionID, data }] of changes.entries()) {
      const next = changes[index + 1];
      assert.ok(next?.sessionID !== sessionID || next?.data.focus !== data.focus, `seed ${seed}: equal in a row`);
    }
    assert.deepEqual(
      written.map(({ id }) => id),
      written.map((_, index) => `tui-${instanceID}-${index + 1}`),
    );
  }
});

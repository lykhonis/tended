import assert from "node:assert/strict";
import { test } from "node:test";
import { ALIVE_INTERVAL_MS, startRunAlive } from "../src/alive.ts";
import type { Observation } from "../src/observation.ts";

function start(open: Set<string>) {
  const written: Observation[] = [];
  const clock = { now: 29_474_460 * 60_000 + 5_000 };
  const timers: { milliseconds: number; run: () => void }[] = [];
  const stop = startRunAlive({
    openSessions: open,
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
  return { written, timers, stop, pass };
}

test("writes a sign of life for each open session at every interval", () => {
  const { written, timers, pass } = start(new Set(["ses_a", "ses_b"]));
  assert.deepEqual(
    timers.map(({ milliseconds }) => milliseconds),
    [60_000],
  );
  assert.deepEqual(written, []);
  pass();
  assert.deepEqual(written, [
    {
      id: "alive-ses_a-29474461",
      source: "opencode.server",
      kind: "run.alive",
      at: 29_474_461 * 60_000 + 5_000,
      sessionID: "ses_a",
      data: {},
    },
    {
      id: "alive-ses_b-29474461",
      source: "opencode.server",
      kind: "run.alive",
      at: 29_474_461 * 60_000 + 5_000,
      sessionID: "ses_b",
      data: {},
    },
  ]);
  pass();
  assert.deepEqual(
    written.slice(2).map(({ id }) => id),
    ["alive-ses_a-29474462", "alive-ses_b-29474462"],
  );
});

test("writes none for a session after its end, and none after the timer stopped", () => {
  const open = new Set(["ses_a", "ses_b"]);
  const { written, timers, stop, pass } = start(open);
  open.delete("ses_a");
  pass();
  assert.deepEqual(
    written.map(({ id }) => id),
    ["alive-ses_b-29474461"],
  );
  stop();
  assert.deepEqual(timers, []);
  pass();
  assert.equal(written.length, 1);
});

import assert from "node:assert/strict";
import { EventEmitter } from "node:events";
import { test } from "node:test";
import { ALIVE_INTERVAL_MS } from "../src/alive.ts";
import { openSpool } from "../src/spool.ts";
import { followTerminal } from "../src/terminal.ts";
import type { Route } from "../src/view.ts";

class FakeRenderer extends EventEmitter {
  readonly keyInput = new EventEmitter();
  readonly stdin = new EventEmitter();
  controlState = "idle";
  private isFocused: boolean | undefined;

  /** Sends an event only on a change, as the real renderer does. */
  reportFocus(isFocused: boolean): void {
    if (isFocused === this.isFocused) return;
    this.isFocused = isFocused;
    this.emit(isFocused ? "focus" : "blur");
  }

  suspend(): void {
    this.controlState = "explicit_suspended";
    this.stdin.emit("pause");
  }

  countListeners(): number {
    return [this, this.keyInput, this.stdin]
      .flatMap((emitter) => emitter.eventNames().map((name) => emitter.listenerCount(name)))
      .reduce((sum, count) => sum + count, 0);
  }
}

const session = (sessionID: string): Route => ({ type: "session", sessionID });
const fail = (): Route => {
  throw new Error("no route");
};

function follow(current: () => Route = () => session("ses_a")) {
  const text: string[] = [];
  const renderer = new FakeRenderer();
  const router = { current };
  const timers = new Set<() => void>();
  const spool = openSpool({
    directory: "/spool",
    part: "tui",
    processID: 4711,
    now: () => 1_768_467_600_000,
    randomBytes: () => Buffer.from("0a1b2c3d4e5f", "hex"),
    files: {
      create: () => {},
      append: (_path, line) => text.push(line),
      removeIfEmpty: () => {},
      folderSize: () => 0,
    },
  });
  const stop = followTerminal({
    renderer,
    router,
    spool,
    now: () => 1_768_467_600_000,
    every: (milliseconds, run) => {
      assert.equal(milliseconds, ALIVE_INTERVAL_MS);
      timers.add(run);
      return () => timers.delete(run);
    },
  });
  const pass = () => {
    for (const run of timers) run();
  };
  const seen = () =>
    text
      .map((line) => JSON.parse(line))
      .map(({ kind, sessionID, data }) => [kind, sessionID, data.focus ?? data.reason].filter(Boolean).join(" "));
  return { renderer, router, timers, stop, pass, text, seen };
}

test("follows the frames, the focus and the keys of the terminal", () => {
  const { renderer, router, stop, pass, seen } = follow();
  renderer.keyInput.emit("keypress", { name: "a" });
  renderer.emit("frame");
  router.current = () => session("ses_b");
  renderer.emit("frame");
  renderer.emit("frame");
  pass();
  renderer.reportFocus(false);
  renderer.reportFocus(true);
  router.current = () => ({ type: "home" });
  renderer.emit("frame");
  stop();
  assert.deepEqual(seen(), [
    "spool.opened",
    "view.changed ses_a unknown",
    "view.changed ses_a focused",
    "view.changed ses_b focused",
    "view.alive ses_b",
    "view.changed ses_b notFocused",
    "view.changed ses_b focused",
    "view.changed focused",
    "view.closed",
    "spool.closed",
  ]);
});

test("nothing of a key press reaches the spool", () => {
  const { renderer, text } = follow();
  renderer.keyInput.emit("keypress", { name: "secretkey", sequence: "secretkey" });
  assert.equal(text.length, 3);
  assert.doesNotMatch(text.join(""), /secretkey/);
});

test("stopping leaves no listener and no timer, and a second stop writes nothing", () => {
  const { renderer, timers, stop, text } = follow();
  assert.equal(renderer.countListeners(), 5);
  stop();
  assert.equal(renderer.countListeners(), 0);
  assert.equal(timers.size, 0);
  const lines = text.length;
  stop();
  assert.equal(text.length, lines);
});

test("a route that throws later is counted once and ends the part", () => {
  const { renderer, router, timers, stop, seen } = follow();
  router.current = fail;
  renderer.emit("frame");
  renderer.emit("frame");
  stop();
  assert.equal(renderer.countListeners(), 0);
  assert.equal(timers.size, 0);
  assert.deepEqual(seen(), [
    "spool.opened",
    "view.changed ses_a unknown",
    "spool.dropped callFailed",
    "view.closed",
    "spool.closed",
  ]);
});

test("a route that throws at the start is counted once and ends the part without throwing", () => {
  const { renderer, timers, stop, text, seen } = follow(fail);
  stop();
  assert.equal(renderer.countListeners(), 0);
  assert.equal(timers.size, 0);
  assert.deepEqual(seen(), ["spool.opened", "spool.dropped callFailed", "view.closed", "spool.closed"]);
  assert.deepEqual(JSON.parse(text[1] ?? "").data, { count: 1, reason: "callFailed" });
});

test("a suspension gives unknown at once and no sign of life, until a key press after the resume", () => {
  const { renderer, pass, seen } = follow();
  renderer.reportFocus(true);
  renderer.suspend();
  pass();
  renderer.keyInput.emit("keypress", { name: "a" });
  renderer.controlState = "idle";
  renderer.emit("frame");
  pass();
  renderer.keyInput.emit("keypress", { name: "a" });
  pass();
  assert.deepEqual(seen().slice(1), [
    "view.changed ses_a unknown",
    "view.changed ses_a focused",
    "view.changed ses_a unknown",
    "view.changed ses_a focused",
    "view.alive ses_a",
  ]);
});

test("claims no focus when the terminal was left before a suspension and the return was not reported", () => {
  const { renderer, pass, seen } = follow();
  renderer.reportFocus(true);
  renderer.reportFocus(false);
  renderer.suspend();
  renderer.controlState = "idle";
  renderer.keyInput.emit("keypress", { name: "a" });
  renderer.reportFocus(false);
  pass();
  renderer.reportFocus(true);
  assert.deepEqual(seen().slice(1), [
    "view.changed ses_a unknown",
    "view.changed ses_a focused",
    "view.changed ses_a notFocused",
    "view.changed ses_a focused",
  ]);
});

test("a paused input without a suspension keeps the focus", () => {
  const { renderer, seen } = follow();
  renderer.reportFocus(true);
  renderer.stdin.emit("pause");
  assert.equal(seen().at(-1), "view.changed ses_a focused");
});

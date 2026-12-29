import assert from "node:assert/strict";
import { spawnSync } from "node:child_process";
import { mkdtempSync, rmSync, writeFileSync } from "node:fs";
import { tmpdir } from "node:os";
import { join } from "node:path";
import { test } from "node:test";
import { fileURLToPath } from "node:url";
import type { RunOutcome, TerminalFocus } from "../src/observation.ts";

const script = fileURLToPath(new URL("./support/proof-live.ts", import.meta.url));
const fixtures = fileURLToPath(new URL("../../fixtures/spool/", import.meta.url));
const start = 1_768_467_600_000;

const ALPHA = "ses_sample0000000000000000001";
const BETA = "ses_sample0000000000000000002";
const GAMMA = "ses_sample0000000000000000003";
const OTHER = "ses_sample0000000000000000004";
const SERVER = "server-4700-000000000000";
const ONE = "tui-4701-111111111111";
const TWO = "tui-4702-222222222222";
const THREE = "tui-4703-333333333333";
const FOUR = "tui-4704-444444444444";

interface Fact {
  readonly writer: string;
  readonly second: number;
  readonly kind: string;
  readonly sessionID?: string;
  readonly data: object;
}

const instanceOf = (writer: string): string => writer.slice(-12);

const opened = (writer: string, second: number): Fact => ({ writer, second, kind: "spool.opened", data: {} });

const view = (writer: string, second: number, focus: TerminalFocus, sessionID?: string): Fact => ({
  writer,
  second,
  kind: "view.changed",
  ...(sessionID === undefined ? {} : { sessionID }),
  data: { instanceID: instanceOf(writer), focus },
});

const closed = (writer: string, second: number): readonly Fact[] => [
  { writer, second, kind: "view.closed", data: { instanceID: instanceOf(writer) } },
  { writer, second, kind: "spool.closed", data: {} },
];

const server = (second: number, kind: string, sessionID: string, data: object = {}): Fact => ({
  writer: SERVER,
  second,
  kind,
  sessionID,
  data,
});

const seen = (sessionID: string, title: string): Fact => server(1, "session.seen", sessionID, { title });

const viewed = (second: number, sessionID: string, end: number): Fact =>
  server(second, "result.viewed", sessionID, { finishedAt: start + end * 1000 });

const prompt = (second: number, sessionID: string, automation = false): Fact =>
  server(second, "prompt.sent", sessionID, { messageID: `msg_${second}`, automation });

function answered(second: number, end: number, sessionID: string, outcome: RunOutcome = "succeeded"): readonly Fact[] {
  return [
    prompt(second, sessionID),
    server(second + 0.1, "run.started", sessionID),
    ...(outcome === "succeeded" ? [server(end - 0.1, "response.finished", sessionID, { outputTokens: 3 })] : []),
    server(end, "run.ended", sessionID, { outcome }),
  ];
}

const session: readonly Fact[] = [
  opened(SERVER, 0),
  seen(ALPHA, "ALPHA"),
  seen(BETA, "BETA"),
  seen(GAMMA, "GAMMA"),
  opened(ONE, 2),
  view(ONE, 2, "unknown"),
  view(ONE, 3, "focused"),
  view(ONE, 10, "focused", ALPHA),
  ...answered(15, 16, ALPHA),
  view(ONE, 20, "focused", BETA),
  ...answered(22, 52, BETA),
  view(ONE, 25, "focused", ALPHA),
  ...answered(28, 29, ALPHA),
  view(ONE, 30, "notFocused", ALPHA),
  opened(TWO, 32),
  view(TWO, 32, "unknown"),
  view(TWO, 33, "focused"),
  view(TWO, 38, "focused", GAMMA),
  ...answered(42, 43, GAMMA),
  view(TWO, 45, "notFocused", GAMMA),
  view(ONE, 45, "focused", ALPHA),
  ...answered(50, 51, ALPHA),
  view(ONE, 60, "notFocused", ALPHA),
  view(ONE, 64, "focused", ALPHA),
  opened(THREE, 68),
  view(THREE, 68, "unknown"),
  view(ONE, 90, "notFocused", ALPHA),
  view(THREE, 90, "focused"),
  view(THREE, 95, "notFocused"),
  view(ONE, 95, "focused", ALPHA),
  view(ONE, 100, "notFocused", ALPHA),
  view(ONE, 110, "focused", ALPHA),
  viewed(114.9, BETA, 52),
  view(ONE, 115, "focused", BETA),
  ...closed(ONE, 120),
  view(TWO, 121, "focused", GAMMA),
  ...closed(TWO, 122),
  view(THREE, 123, "focused"),
  ...closed(THREE, 124),
];

type Change = (fact: Fact) => Fact | readonly Fact[];

const at =
  (writer: string, second: number, change: Change): Change =>
  (fact) =>
    fact.writer === writer && fact.second === second ? change(fact) : fact;
const without =
  (matches: (fact: Fact) => boolean): Change =>
  (fact) =>
    matches(fact) ? [] : fact;
const changed = (...changes: readonly Change[]): readonly Fact[] =>
  changes.reduce<readonly Fact[]>((facts, change) => facts.flatMap(change), session);
const isFocus = ({ data }: Fact, focus: TerminalFocus): boolean => "focus" in data && data.focus === focus;

function writeSpool(folder: string, facts: readonly Fact[]): void {
  const lines = new Map<string, string[]>();
  for (const { writer, second, kind, sessionID, data } of [...facts].sort(
    (left, right) => left.second - right.second,
  )) {
    const written = lines.get(writer) ?? [];
    lines.set(writer, written);
    const id = `line-${instanceOf(writer)}-${written.length + 1}`;
    const source = writer.startsWith("tui-") ? "opencode.tui" : "opencode.server";
    written.push(
      `${JSON.stringify({ v: 1, id, source, kind, at: start + Math.round(second * 1000), sessionID, data })}\n`,
    );
  }
  for (const [writer, written] of lines) writeFileSync(join(folder, `${writer}.${start}.jsonl`), written.join(""));
}

// Node warns on the error output when the environment holds contradicting colour settings, as below Nx.
const runScript = (...options: readonly string[]) =>
  spawnSync(process.execPath, [script, ...options], { encoding: "utf8", env: {} });

function report(facts: readonly Fact[]) {
  const folder = mkdtempSync(join(tmpdir(), "proof-live."));
  try {
    writeSpool(folder, facts);
    const { stdout, stderr, status } = runScript(`--report=${folder}`);
    assert.equal(stderr, "");
    const rows = [...stdout.matchAll(/^(pass|FAIL) {2}\((\w)\) /gm)];
    assert.equal(rows.map(([, , letter]) => letter).join(""), "abcdefg", stdout);
    const failed = rows.flatMap(([, result, letter]) => (result === "FAIL" ? [letter] : [])).join("");
    assert.equal(status, failed === "" ? 0 : 1);
    return { failed, stdout };
  } finally {
    rmSync(folder, { recursive: true });
  }
}

function assertFailed(facts: readonly Fact[], letters: string, text?: RegExp): void {
  const { failed, stdout } = report(facts);
  assert.equal(failed, letters, stdout);
  if (letters !== "") assert.match(stdout, /expected: .+\n +recorded: .+/);
  if (text !== undefined) assert.match(stdout, text);
}

test("a session as asked for passes every row", () => {
  assertFailed(session, "");
});

test("an empty spool fails every row", () => {
  assertFailed([], "abcdefg");
});

test("without a line of a terminal part, (a) and every row that reads one fails", () => {
  assertFailed(changed(without(({ writer }) => writer.startsWith("tui-"))), "acdefg");
});

test("(b) fails when a prompt lacks its run, its response or its end, or counts as automation", () => {
  const gamma = (kind: string) => without((fact) => fact.kind === kind && fact.sessionID === GAMMA);
  for (const kind of ["run.started", "response.finished", "run.ended"]) assertFailed(changed(gamma(kind)), "b");
  assertFailed(changed(at(SERVER, 42, () => prompt(42, GAMMA, true))), "b");
});

test("(b) fails for a missing start also when the session has more prompts than asked for", () => {
  const facts = [...session, ...answered(56, 57, ALPHA)];
  assertFailed(facts, "");
  assertFailed(
    facts.filter(({ second, kind }) => !(kind === "run.started" && second === 28.1)),
    "b",
  );
});

test("(b) fails when a part could not record something", () => {
  assertFailed(
    [...session, { writer: SERVER, second: 60, kind: "spool.dropped", data: { count: 1, reason: "unexpectedEvent" } }],
    "b",
    /unexpectedEvent/,
  );
});

test("(c) fails when the focused sessions are in another order", () => {
  assertFailed(changed(at(ONE, 20, () => view(ONE, 20, "focused", GAMMA))), "c");
});

test("(c) fails when a switch is recorded after the prompt that followed it", () => {
  assertFailed(changed(at(TWO, 38, () => view(TWO, 42.5, "focused", GAMMA))), "c");
});

test("(c) fails when a window goes on claiming the focus after the owner left it", () => {
  assertFailed(changed(at(TWO, 45, () => [])), "cd", /two windows/);
});

test("(d) fails without a notFocused", () => {
  const { failed } = report(changed(without((fact) => isFocus(fact, "notFocused"))));
  assert.match(failed, /d/);
});

test("(d) fails when only the change to another terminal window is recorded", () => {
  assertFailed(
    changed(
      at(ONE, 100, () => []),
      at(ONE, 110, () => []),
    ),
    "d",
  );
});

test("(e) fails when the finished run of BETA was not recorded as viewed, or while another session was in front", () => {
  assertFailed(changed(at(SERVER, 114.9, () => [])), "e");
  assertFailed(changed(at(SERVER, 114.9, () => viewed(70, BETA, 52))), "e");
});

test("(f) fails when window 1 does not begin with unknown", () => {
  assertFailed(changed(at(ONE, 2, (fact) => (fact.kind === "view.changed" ? view(ONE, 2, "focused") : fact))), "f");
});

test("(f) fails when window 1 is not focused before its first prompt", () => {
  const { failed } = report(
    changed(
      at(ONE, 3, () => []),
      at(ONE, 10, () => [view(ONE, 10, "unknown", ALPHA), view(ONE, 15.5, "focused", ALPHA)]),
    ),
  );
  assert.match(failed, /f/);
});

test("(g) fails when window 3 writes focused in its first second", () => {
  assertFailed([...session, view(THREE, 68.5, "focused"), view(THREE, 69, "notFocused")], "g");
});

test("(g) fails when window 3 writes a sign of life while nobody was in it", () => {
  const alive = { writer: THREE, second: 75, kind: "view.alive", data: { instanceID: instanceOf(THREE) } };
  assertFailed([...session, alive], "g");
});

test("(g) fails when window 3 started in front, and when a click on it is not recorded", () => {
  assertFailed(changed(at(ONE, 64, () => view(ONE, 68.5, "focused", ALPHA))), "g", /no other window was in front/);
  assertFailed(changed(without((fact) => fact.writer === THREE && isFocus(fact, "focused"))), "g");
});

test("a mistyped prompt that was corrected, a repeated and an interrupted one change nothing", () => {
  assertFailed(
    [
      ...session,
      ...answered(12, 13, ALPHA),
      ...answered(20.5, 21, BETA),
      viewed(21, BETA, 21),
      ...answered(40, 41, GAMMA, "interrupted"),
      prompt(50.5, ALPHA),
    ],
    "",
  );
});

test("a session that the owner opened by mistake changes nothing", () => {
  assertFailed([...session, ...answered(4, 5, OTHER), view(ONE, 5, "focused", OTHER), view(ONE, 6, "focused")], "");
});

test("an extra click on another window or another tab changes nothing", () => {
  assertFailed(
    [
      ...session,
      view(ONE, 53, "notFocused", ALPHA),
      view(TWO, 53, "focused", GAMMA),
      view(TWO, 54, "notFocused", GAMMA),
      view(ONE, 54, "focused", ALPHA),
      view(ONE, 56, "focused", GAMMA),
      view(ONE, 57, "focused", ALPHA),
    ],
    "",
    /also in front/,
  );
});

test("a click on window 3 before the 15 seconds are over still passes, and one in its first seconds does not", () => {
  const clickedAt = (second: number) => [
    ...session,
    view(ONE, second, "notFocused", ALPHA),
    view(THREE, second, "focused"),
    view(THREE, second + 1, "notFocused"),
    view(ONE, second + 1, "focused", ALPHA),
  ];
  assertFailed(clickedAt(78), "", /after 10\.0 s/);
  assertFailed(clickedAt(70), "g");
});

test("window 3 started a second time counts, not the first try that came up in front", () => {
  assertFailed(
    [
      ...session,
      opened(FOUR, 61),
      view(FOUR, 61, "unknown"),
      view(FOUR, 61.1, "focused"),
      view(FOUR, 63, "notFocused"),
      ...closed(FOUR, 63),
    ],
    "",
  );
});

test("a window 1 that was quit and opened again changes nothing", () => {
  assertFailed(
    changed(
      at(ONE, 30, () => closed(ONE, 30)),
      (fact) => (fact.writer === ONE && fact.second > 30 ? { ...fact, writer: FOUR } : fact),
      at(FOUR, 45, () => [opened(FOUR, 44), view(FOUR, 44, "unknown"), view(FOUR, 45, "focused", ALPHA)]),
    ),
    "",
  );
});

test("an answer of BETA that came while BETA was still in front counts as viewed there", () => {
  const early = (fact: Fact): Fact | readonly Fact[] => {
    if (fact.sessionID !== BETA || fact.writer !== SERVER || fact.second < 50) return fact;
    if (fact.kind === "result.viewed") return viewed(24, BETA, 24);
    return { ...fact, second: fact.second - 28 };
  };
  assertFailed(changed(early), "");
});

test("only the rows asked for are printed and count", () => {
  const folder = mkdtempSync(join(tmpdir(), "proof-live."));
  try {
    writeSpool(
      folder,
      session.filter(({ writer }) => writer !== TWO),
    );
    const only = (rows: string) => runScript(`--report=${folder}`, `--rows=${rows}`);
    assert.deepEqual([only("g").status, only("cg").status], [0, 1]);
    assert.deepEqual(only("g").stdout.match(/^(pass|FAIL) {2}\(\w\)/gm), ["pass  (g)"]);
  } finally {
    rmSync(folder, { recursive: true });
  }
});

test("the sessions recorded in a real terminal pass their rows", () => {
  const recordings = { "live-2.6.7": "abcdef", "live-2.6.7-behind": "g" };
  for (const [folder, rows] of Object.entries(recordings)) {
    const { status, stdout } = runScript(`--report=${join(fixtures, folder)}`, `--rows=${rows}`);
    assert.equal(status, 0, stdout);
  }
});

test("a wrong option prints the usage", () => {
  for (const option of ["--reprot=x", "--report=", "--rows=", "--rows=h"]) {
    const { status, stderr } = runScript(option);
    assert.deepEqual(
      [status, stderr],
      [2, "usage: proof-live.ts [--report=<spool folder>] [--rows=<letters a to g>]\n"],
    );
  }
});

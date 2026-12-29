import type { TerminalFocus } from "../../src/observation.ts";
import { seconds } from "./opencode.ts";
import { isOfKind, type Observation, type OfKind, stored, type Writer } from "./spool-lines.ts";

export const SESSIONS = ["ALPHA", "BETA", "GAMMA"] as const;
type SessionName = (typeof SESSIONS)[number];

export interface Row {
  readonly letter: string;
  readonly title: string;
  readonly outcome: Outcome;
}

type Outcome =
  | { readonly passed: true; readonly detail: string }
  | { readonly passed: false; readonly expected: string; readonly recorded: string };

interface Step {
  readonly name: SessionName;
  readonly isPrompted: boolean;
}

/** What one window claims from one change of its view to the next. */
interface Claim {
  readonly writer: string;
  readonly from: number;
  readonly until: number;
  readonly name: string | undefined;
  readonly focus: TerminalFocus;
}

interface Window {
  readonly writer: string;
  readonly openedAt: number;
  readonly aliveAt: readonly number[];
  readonly claims: readonly Claim[];
}

interface Visit {
  readonly name: string;
  readonly from: number;
  readonly until: number;
  readonly promptAfter: number | undefined;
}

interface Session {
  readonly observations: readonly Observation[];
  readonly windows: readonly Window[];
  readonly nameOf: (sessionID: string) => string;
}

const STEPS: readonly Step[] = [
  { name: "ALPHA", isPrompted: true },
  { name: "BETA", isPrompted: true },
  { name: "ALPHA", isPrompted: true },
  { name: "GAMMA", isPrompted: true },
  { name: "ALPHA", isPrompted: true },
  { name: "BETA", isPrompted: false },
];
const LEFT_ALONE_MS = 15_000;
/** Shorter than asked for, but long enough to show that the start itself claims no focus. */
const CLICKED_EARLY_MS = 5000;
/** Two windows, or a window and the server, report one act of the owner within this time. */
const SAME_ACT_MS = 1000;

const pass = (detail: string): Outcome => ({ passed: true, detail });
const fail = (expected: string, recorded: string): Outcome => ({ passed: false, expected, recorded });

const isNamed = (name: string): name is SessionName => SESSIONS.some((known) => known === name);
const isFocused = ({ focus }: Claim): boolean => focus === "focused";
const holds = ({ from, until }: Claim, at: number): boolean => from <= at && at < until;

function readWindow({ name: writer, lines }: Writer, nameOf: Session["nameOf"]): Window {
  const observations = lines.map(({ observation }) => observation);
  const changes = observations.filter(isOfKind("view.changed"));
  const closedAt = observations.find(isOfKind("view.closed"))?.at ?? Number.POSITIVE_INFINITY;
  return {
    writer,
    openedAt: observations[0]?.at ?? 0,
    aliveAt: observations.filter(isOfKind("view.alive")).map(({ at }) => at),
    claims: changes.map(({ at, sessionID, data }, index) => ({
      writer,
      from: at,
      until: changes[index + 1]?.at ?? closedAt,
      name: sessionID === undefined ? undefined : nameOf(sessionID),
      focus: data.focus,
    })),
  };
}

function readSession(writers: readonly Writer[]): Session {
  const observations = stored(writers);
  const titles = new Map<string, string>();
  for (const { sessionID, data } of observations.filter(isOfKind("session.seen")))
    if (data.title !== undefined) titles.set(sessionID, data.title);
  const nameOf = (sessionID: string): string => {
    const title = titles.get(sessionID);
    return title !== undefined && isNamed(title) ? title : "another session";
  };
  const windows = writers
    .filter(({ part }) => part === "tui")
    .map((writer) => readWindow(writer, nameOf))
    .sort((left, right) => left.openedAt - right.openedAt);
  return { observations, windows, nameOf };
}

const claimsOf = (windows: readonly Window[]): readonly Claim[] =>
  windows.flatMap(({ claims }) => claims).sort((left, right) => left.from - right.from);

function linesOf({ observations, nameOf }: Session, name: string): readonly Observation[] {
  return observations.filter(
    (line) => "sessionID" in line && line.sessionID !== undefined && nameOf(line.sessionID) === name,
  );
}

const promptsTo = (session: Session, name: string): readonly OfKind<"prompt.sent">[] =>
  linesOf(session, name).filter(isOfKind("prompt.sent"));

const windowShowing = ({ windows }: Session, name: SessionName): Window | undefined =>
  windows.find(({ claims }) => claims.some((claim) => claim.name === name));

// The third window is the only one in which no session is opened. A step that was repeated leaves several.
const thirdWindow = ({ windows }: Session): Window | undefined =>
  windows.filter(({ claims }) => claims.every(({ name }) => name === undefined)).at(-1);

function loading({ windows }: Session): Outcome {
  const loaded = windows.filter(({ claims }) => claims.length > 0).length;
  return loaded > 0
    ? pass(`the terminal part recorded its view in ${loaded} windows`)
    : fail("a view.changed from a terminal part", "none");
}

function problemOfPrompt(prompt: OfKind<"prompt.sent">, inSession: readonly Observation[]): string | undefined {
  if (prompt.data.automation) return "a prompt marked as automation";
  const end = inSession.filter(isOfKind("run.ended")).find(({ at }) => at >= prompt.at);
  if (end === undefined) return "a prompt without run.ended";
  const before = inSession.slice(0, inSession.indexOf(end));
  if (before.filter(({ kind }) => kind === "run.started" || kind === "run.ended").at(-1)?.kind !== "run.started")
    return "a prompt without run.started";
  const isAnswered = before.some(({ kind, at }) => kind === "response.finished" && at >= prompt.at);
  return end.data.outcome === "succeeded" && !isAnswered ? "a prompt without response.finished" : undefined;
}

function prompts(session: Session): Outcome {
  const dropped = session.observations
    .filter(isOfKind("spool.dropped"))
    .map(({ data }) => `${data.count} not recorded because of ${data.reason}`);
  const counts: string[] = [];
  const problems: string[] = [];
  for (const name of SESSIONS) {
    const asked = STEPS.filter((step) => step.name === name && step.isPrompted).length;
    const inSession = linesOf(session, name);
    const sent = promptsTo(session, name);
    if (sent.length < asked) problems.push(`${name}: ${sent.length} of ${asked} prompts`);
    problems.push(...sent.flatMap((prompt) => problemOfPrompt(prompt, inSession) ?? []).map((it) => `${name}: ${it}`));
    counts.push(`${name} ${sent.length}`);
  }
  return problems.length + dropped.length === 0
    ? pass(`each prompt has its run, response and end: ${counts.join(", ")}`)
    : fail(
        "3 prompts in ALPHA, 1 in BETA, 1 in GAMMA, each with automation false, run.started, response.finished and run.ended",
        [...problems, ...dropped].join("; "),
      );
}

function visitsOf(session: Session): readonly Visit[] {
  const visits: Visit[] = [];
  for (const { name, from, until } of claimsOf(session.windows).filter(isFocused)) {
    if (name === undefined) continue;
    const last = visits.at(-1);
    if (last?.name === name) visits[visits.length - 1] = { ...last, until: Math.max(last.until, until) };
    else visits.push({ name, from, until, promptAfter: undefined });
  }
  return visits.map((visit) => {
    const prompt = promptsTo(session, visit.name).find(({ at }) => at >= visit.from && at < visit.until);
    return { ...visit, promptAfter: prompt === undefined ? undefined : prompt.at - visit.from };
  });
}

/** The visit of each step, in order. What the owner opened in between is left out. */
function visitsOfSteps(visits: readonly Visit[]): readonly Visit[] {
  const found: Visit[] = [];
  for (const visit of visits) {
    const step = STEPS[found.length];
    if (step?.name === visit.name && (!step.isPrompted || visit.promptAfter !== undefined)) found.push(visit);
  }
  return found;
}

function twoInFront(claims: readonly Claim[]): Claim | undefined {
  return claims.find((later) =>
    claims.some(
      (earlier) =>
        earlier.writer !== later.writer &&
        earlier.from <= later.from &&
        Math.min(earlier.until, later.until) - later.from > SAME_ACT_MS,
    ),
  );
}

function order(session: Session): Outcome {
  const visits = visitsOf(session);
  const expected = `in front in this order, each prompt after its switch: ${STEPS.map(
    ({ name, isPrompted }) => `${name}${isPrompted ? " with a prompt" : ""}`,
  ).join(", ")}`;
  const recorded = visits
    .map(({ name, promptAfter }) => `${name}${promptAfter === undefined ? "" : " with a prompt"}`)
    .join(", ");

  const focused = claimsOf(session.windows).filter(isFocused);
  const doubled = twoInFront(focused);
  if (doubled !== undefined)
    return fail(
      "one window in front at a time",
      `two windows focused at once, ${doubled.name ?? "no session"} in the later one`,
    );
  for (const name of SESSIONS)
    for (const { at } of promptsTo(session, name))
      if (!focused.some((claim) => claim.name === name && holds(claim, at)))
        return fail(expected, `a prompt in ${name} while ${name} was not in front; in front were: ${recorded}`);

  const found = visitsOfSteps(visits);
  if (found.length < STEPS.length) return fail(expected, recorded === "" ? "no session in front" : recorded);
  const waits = found.flatMap(({ promptAfter }) => promptAfter ?? []);
  const others = visits.filter((visit) => !found.includes(visit)).map(({ name }) => name);
  const extra = others.length === 0 ? "" : `; also in front: ${others.join(", ")}`;
  return pass(
    `${found.map(({ name }) => name).join(", ")}; the prompts came ${seconds(Math.min(...waits))} to ${seconds(Math.max(...waits))} after the switch${extra}`,
  );
}

function leaving(session: Session): Outcome {
  const third = thirdWindow(session);
  const focused = claimsOf(session.windows).filter(isFocused);
  const absences = session.windows
    .filter((window) => window !== third)
    .flatMap(({ claims }) =>
      claims.flatMap((claim, index) => {
        if (claim.focus !== "notFocused" || claims[index - 1]?.focus !== "focused") return [];
        const back = claims.slice(index).find(isFocused);
        return back === undefined ? [] : [{ from: claim.from, until: back.from }];
      }),
    )
    .filter(({ from }) => from >= (third?.openedAt ?? 0))
    .filter(({ from, until }) => !focused.some((claim) => claim.from < until && claim.until > from + SAME_ACT_MS))
    .map(({ from, until }) => until - from);
  return absences.length > 0
    ? pass(`notFocused, then focused again after ${seconds(Math.max(...absences))}`)
    : fail(
        "after window 3 was tried: window 1 notFocused while no other window has the focus, then focused",
        "no such pair",
      );
}

function viewing(session: Session): Outcome {
  const expected = "a result.viewed for BETA after its answer, while BETA is in front";
  const ofBeta = linesOf(session, "BETA");
  const end = ofBeta.filter(isOfKind("run.ended")).at(-1);
  if (end === undefined) return fail(expected, "BETA has no answer");
  const views = ofBeta.filter(({ kind, at }) => kind === "result.viewed" && at >= end.at);
  if (views.length === 0) return fail(expected, "no result.viewed after the last answer");
  const visits = visitsOf(session).filter(({ name }) => name === "BETA");
  // opencode marks the result as viewed just before it draws the session.
  const visit = visits.find(({ from, until }) => views.some(({ at }) => at >= from - SAME_ACT_MS && at < until));
  if (visit === undefined) return fail(expected, "a result.viewed while BETA was not in front");
  return pass(visit.from > end.at ? "written when BETA was opened again" : "written as the answer came, BETA in front");
}

function firstWindow(session: Session): Outcome {
  const expected = "window 1 begins with unknown and is focused before its first prompt";
  const window = windowShowing(session, "ALPHA");
  const [first] = window?.claims ?? [];
  if (window === undefined || first === undefined) return fail(expected, "no window with ALPHA");
  if (first.focus !== "unknown") return fail(expected, `it begins with ${first.focus}`);
  const [prompt] = promptsTo(session, "ALPHA");
  if (prompt === undefined) return fail(expected, "no prompt in ALPHA");
  const focused = window.claims.find(isFocused);
  if (focused === undefined || focused.from > prompt.at) return fail(expected, "not focused before the first prompt");
  return pass(
    `unknown at the start, focused after ${seconds(focused.from - window.openedAt)}, ${seconds(prompt.at - focused.from)} before the first prompt`,
  );
}

function thirdWindowBehind(session: Session): Outcome {
  const expected = `the window of command B begins with unknown, writes no focused and no view.alive in its first ${LEFT_ALONE_MS / 1000} seconds, and is focused when clicked`;
  const window = thirdWindow(session);
  const [first] = window?.claims ?? [];
  if (window === undefined || first === undefined) return fail(expected, "no window without a session");
  if (first.focus !== "unknown") return fail(expected, `it begins with ${first.focus}`);

  const others = claimsOf(session.windows.filter((other) => other !== window)).filter(isFocused);
  if (!others.some((claim) => holds(claim, window.openedAt)))
    return fail(expected, "no other window was in front when it started, so it did not start behind one");

  const focusedAt = window.claims.find(isFocused)?.from ?? Number.POSITIVE_INFINITY;
  const [aliveAt = Number.POSITIVE_INFINITY] = window.aliveAt;
  if (aliveAt < focusedAt) return fail(expected, `view.alive after ${seconds(aliveAt - window.openedAt)}, unfocused`);
  if (focusedAt === Number.POSITIVE_INFINITY) return fail(expected, "never focused, also not after the click");

  const waited = focusedAt - window.openedAt;
  const isClick = others.some(({ until }) => Math.abs(until - focusedAt) <= SAME_ACT_MS);
  if (waited >= LEFT_ALONE_MS || (isClick && waited >= CLICKED_EARLY_MS))
    return pass(`unknown at the start, focused only when clicked, after ${seconds(waited)}`);
  const reason = isClick ? "as another window lost the focus: clicked too early" : "while nobody clicked it";
  return fail(expected, `focused after ${seconds(waited)}, ${reason}`);
}

export function reportRows(writers: readonly Writer[]): readonly Row[] {
  const session = readSession(writers);
  return [
    { letter: "a", title: "The terminal part loads", outcome: loading(session) },
    { letter: "b", title: "Prompts typed in the terminal", outcome: prompts(session) },
    { letter: "c", title: "The session in front", outcome: order(session) },
    { letter: "d", title: "Leaving the terminal and coming back", outcome: leaving(session) },
    { letter: "e", title: "A finished answer is seen", outcome: viewing(session) },
    { letter: "f", title: "A window opened in front", outcome: firstWindow(session) },
    { letter: "g", title: "A window opened behind another", outcome: thirdWindowBehind(session) },
  ];
}

export function printed({ letter, title, outcome }: Row): string {
  const head = `(${letter}) ${title}`;
  return outcome.passed
    ? `pass  ${head}: ${outcome.detail}`
    : `FAIL  ${head}\n        expected: ${outcome.expected}\n        recorded: ${outcome.recorded}`;
}

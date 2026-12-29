import assert from "node:assert/strict";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { field } from "../../src/map.ts";
import { DROP_REASONS, type Observation } from "../../src/observation.ts";

export type { Observation };
export type Kind = Observation["kind"];
export type OfKind<Name extends Kind> = Observation & { readonly kind: Name };

export interface Line {
  readonly raw: string;
  readonly observation: Observation;
}

type Part = "server" | "tui";

export interface Writer {
  readonly name: string;
  readonly part: Part;
  readonly processID: number;
  readonly lines: readonly Line[];
}

const isText = (value: unknown): boolean => typeof value === "string";
const isInteger = (value: unknown): boolean => Number.isSafeInteger(value);
const isOneOf =
  (...allowed: readonly string[]) =>
  (value: unknown): boolean =>
    allowed.some((name) => name === value);

const request = { requestID: isText, type: isOneOf("permission", "form") };
const dataOf: Readonly<Record<Kind, Readonly<Record<string, (value: unknown) => boolean>>>> = {
  "session.seen": { directory: isText, projectID: isText, parentID: isText, title: isText, createdAt: isInteger },
  "session.removed": {},
  "prompt.sent": { messageID: isText, automation: (value) => typeof value === "boolean" },
  "run.started": {},
  "run.alive": {},
  "run.ended": { outcome: isOneOf("succeeded", "failed", "interrupted") },
  "response.finished": { outputTokens: isInteger },
  "owner.asked": request,
  "owner.answered": request,
  "result.viewed": { finishedAt: isInteger },
  "view.changed": { instanceID: isText, focus: isOneOf("focused", "notFocused", "unknown") },
  "view.alive": { instanceID: isText },
  "view.closed": { instanceID: isText },
  "spool.opened": {},
  "spool.closed": {},
  "spool.dropped": { count: isInteger, reason: isOneOf(...DROP_REASONS) },
};
const isKind = (value: unknown): value is Kind => typeof value === "string" && Object.hasOwn(dataOf, value);

function hasSession(kind: Kind, sessionID: unknown): boolean {
  if (kind.startsWith("spool.") || kind === "view.closed") return sessionID === undefined;
  return isText(sessionID) || (kind.startsWith("view.") && sessionID === undefined);
}

function isWrittenBy(part: Part, kind: Kind, source: unknown): boolean {
  return source === `opencode.${part}` && (kind.startsWith("spool.") || kind.startsWith("view.") === (part === "tui"));
}

function isObservation(value: unknown, part: Part): value is Observation {
  const kind = field(value, "kind");
  const data = field(value, "data");
  if (!isKind(kind) || typeof data !== "object" || data === null) return false;
  const checks = dataOf[kind];
  const names = kind === "session.seen" ? Object.keys(data) : Object.keys(checks);
  return (
    field(value, "v") === 1 &&
    isWrittenBy(part, kind, field(value, "source")) &&
    isText(field(value, "id")) &&
    isInteger(field(value, "at")) &&
    hasSession(kind, field(value, "sessionID")) &&
    names.length === Object.keys(data).length &&
    names.every((name) => checks[name]?.(field(data, name)) === true)
  );
}

const isServerFile = (file: string): boolean => file.startsWith("server-");

function readObservation(raw: string, file: string): Observation {
  const value: unknown = JSON.parse(raw);
  if (!isObservation(value, isServerFile(file) ? "server" : "tui"))
    throw new Error(`${file} holds a line that is no observation: ${raw}`);
  return value;
}

export function readLines(folder: string, file: string): readonly Line[] {
  const raws = readFileSync(join(folder, file), "utf8").split("\n");
  assert.equal(raws.pop(), "", `${file} ends in a line that was cut off`);
  return raws.map((raw) => ({ raw, observation: readObservation(raw, file) }));
}

export function readWriters(folder: string): readonly Writer[] {
  const writers = new Map<string, Line[]>();
  const files = readdirSync(folder)
    .map((file) => ({ file, match: file.match(/^((?:server|tui)-\d+-[0-9a-f]{12})\.(\d+)\.jsonl$/) }))
    .sort((left, right) => Number(left.match?.[2]) - Number(right.match?.[2]));
  for (const { file, match } of files) {
    const name = match?.[1];
    if (name === undefined) throw new Error(`unexpected file in the spool: ${file}`);
    writers.set(name, [...(writers.get(name) ?? []), ...readLines(folder, file)]);
  }
  return [...writers].map(([name, lines]) => ({
    name,
    part: isServerFile(name) ? "server" : "tui",
    processID: Number(name.split("-")[1]),
    lines,
  }));
}

export const lastLine = ({ lines }: Writer): Observation | undefined => lines.at(-1)?.observation;
export const isClosed = (writer: Writer): boolean => lastLine(writer)?.kind === "spool.closed";

export const isOfKind =
  <Name extends Kind>(kind: Name) =>
  (observation: Observation): observation is OfKind<Name> =>
    observation.kind === kind;

export function stored(writers: readonly Writer[]): readonly Observation[] {
  const byID = new Map<string, Observation>();
  for (const { lines } of writers)
    for (const { observation } of lines) if (!byID.has(observation.id)) byID.set(observation.id, observation);
  return [...byID.values()].sort((left, right) => left.at - right.at || (left.id < right.id ? -1 : 1));
}

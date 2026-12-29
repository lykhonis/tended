import type { ServerObservation, SessionFacts } from "./observation.ts";

export const EVENT_TYPES = [
  "session.created",
  "session.renamed",
  "session.moved",
  "session.forked",
  "session.deleted",
  "session.inbox.enqueued",
  "session.execution.started",
  "session.execution.succeeded",
  "session.execution.failed",
  "session.execution.interrupted",
  "session.step.ended",
  "session.viewed",
  "permission.asked",
  "permission.replied",
  "form.created",
  "form.replied",
  "form.cancelled",
] as const;
export type EventType = (typeof EVENT_TYPES)[number];

const LATEST_TIME = Date.UTC(9999, 11, 31, 23, 59, 59, 999);
const HIGHEST_COUNT = 1_000_000_000;
/** What opencode gives as the session of a form that belongs to none, such as one of an MCP server. */
const NO_SESSION = "global";

export interface LookupTrigger {
  readonly eventID: string;
  readonly at: number;
  readonly sessionID: string;
}

export type MappedEvent =
  | { readonly outcome: "observation"; readonly eventType: EventType; readonly observation: ServerObservation }
  | { readonly outcome: "lookup"; readonly trigger: LookupTrigger }
  | { readonly outcome: "nothing" }
  /** Names the session when the event still tells that its run ended. */
  | { readonly outcome: "unexpectedEvent"; readonly endedSessionID?: string };

export interface ListedSession {
  readonly sessionID: string;
  readonly updatedAt: number;
  readonly busyAt: number | undefined;
  readonly idleAt: number | undefined;
  readonly facts: SessionFacts;
}

type KindAndData<Fact> = Fact extends ServerObservation ? Pick<Fact, "kind" | "data"> : never;
type Reading = KindAndData<ServerObservation> | "lookup" | "nothing" | undefined;

export function mapEvent(event: unknown): MappedEvent {
  const eventType = EVENT_TYPES.find((type) => type === field(event, "type"));
  if (eventType === undefined) return { outcome: "nothing" };

  const data = field(event, "data");
  const at = time(field(event, "created"));
  const sessionID = text(eventType === "form.created" ? field(data, "form", "sessionID") : field(data, "sessionID"));
  const reading = read(eventType, data, at);
  if (reading === "nothing" || (isForm(eventType) && sessionID === NO_SESSION)) return { outcome: "nothing" };

  const eventID = text(field(event, "id"));
  if (reading === undefined || sessionID === undefined) return { outcome: "unexpectedEvent" };
  if (eventID === undefined || at === undefined) {
    const isEnd = reading !== "lookup" && reading.kind === "run.ended";
    return { outcome: "unexpectedEvent", ...(isEnd && { endedSessionID: sessionID }) };
  }
  if (reading === "lookup") return { outcome: "lookup", trigger: { eventID, at, sessionID } };
  return {
    outcome: "observation",
    eventType,
    observation: { id: eventID, source: "opencode.server", at, sessionID, ...reading },
  };
}

function isForm(eventType: EventType): boolean {
  return eventType === "form.created" || eventType === "form.replied" || eventType === "form.cancelled";
}

function read(eventType: EventType, data: unknown, at: number | undefined): Reading {
  switch (eventType) {
    case "session.created": {
      const facts = sessionFacts(data, at);
      return facts && { kind: "session.seen", data: facts };
    }
    case "session.renamed": {
      const title = text(field(data, "title"));
      return title === undefined ? undefined : { kind: "session.seen", data: { title } };
    }
    case "session.moved": {
      const directory = text(field(data, "location", "directory"));
      const projectID = text(field(data, "projectID"));
      if (directory === undefined || projectID === undefined) return undefined;
      return { kind: "session.seen", data: { directory, projectID } };
    }
    case "session.forked":
      return "lookup";
    case "session.deleted":
      return { kind: "session.removed", data: {} };
    case "session.inbox.enqueued":
      return readInboxItem(data);
    case "session.execution.started":
      return { kind: "run.started", data: {} };
    case "session.execution.succeeded":
      return { kind: "run.ended", data: { outcome: "succeeded" } };
    case "session.execution.failed":
      return { kind: "run.ended", data: { outcome: "failed" } };
    case "session.execution.interrupted":
      return { kind: "run.ended", data: { outcome: "interrupted" } };
    case "session.step.ended": {
      const finish = text(field(data, "finish"));
      if (finish !== undefined && finish !== "stop") return "nothing";
      const outputTokens = count(field(data, "tokens", "output"));
      if (finish === undefined || outputTokens === undefined) return undefined;
      return { kind: "response.finished", data: { outputTokens } };
    }
    case "session.viewed": {
      const finishedAt = time(field(data, "idle"));
      return finishedAt === undefined ? undefined : { kind: "result.viewed", data: { finishedAt } };
    }
    case "permission.asked":
      return readRequest("owner.asked", "permission", field(data, "id"));
    case "permission.replied":
      return readRequest("owner.answered", "permission", field(data, "requestID"));
    case "form.created":
      return readRequest("owner.asked", "form", field(data, "form", "id"));
    case "form.replied":
    case "form.cancelled":
      return readRequest("owner.answered", "form", field(data, "id"));
  }
}

function readInboxItem(data: unknown): Reading {
  const itemType = text(field(data, "item", "type"));
  if (itemType !== undefined && itemType !== "user") return "nothing";
  const messageID = text(field(data, "inboxID"));
  const payload = field(data, "item", "payload");
  if (itemType === undefined || messageID === undefined || !isRecord(payload)) return undefined;
  const { metadata = {} } = payload;
  if (!isRecord(metadata)) return undefined;
  return { kind: "prompt.sent", data: { messageID, automation: Object.hasOwn(metadata, "automation") } };
}

function readRequest(kind: "owner.asked" | "owner.answered", type: "permission" | "form", id: unknown): Reading {
  const requestID = text(id);
  return requestID === undefined ? undefined : { kind, data: { requestID, type } };
}

export function mapSession(session: unknown): SessionFacts | undefined {
  return sessionFacts(session, time(field(session, "time", "created")));
}

export function mapListedSession(session: unknown): ListedSession | undefined {
  const sessionID = text(field(session, "id"));
  const updatedAt = time(field(session, "time", "updated"));
  const busy = field(session, "time", "busy");
  const idle = field(session, "time", "idle");
  const facts = mapSession(session);
  if (sessionID === undefined || updatedAt === undefined || facts === undefined) return undefined;
  if (!isAbsentOr(time, busy) || !isAbsentOr(time, idle)) return undefined;
  return { sessionID, updatedAt, busyAt: time(busy), idleAt: time(idle), facts };
}

function sessionFacts(session: unknown, createdAt: number | undefined): SessionFacts | undefined {
  const directory = text(field(session, "location", "directory"));
  const projectID = text(field(session, "projectID"));
  if (directory === undefined || projectID === undefined || createdAt === undefined) return undefined;

  const parent = field(session, "parentID");
  const name = field(session, "title");
  if (!isAbsentOr(text, parent) || !isAbsentOr(text, name)) return undefined;
  const parentID = text(parent);
  const title = text(name);
  return {
    directory,
    projectID,
    ...(parentID !== undefined && { parentID }),
    ...(title !== undefined && { title }),
    createdAt,
  };
}

export function field(value: unknown, ...path: readonly string[]): unknown {
  return path.reduce<unknown>((current, key) => (isRecord(current) ? current[key] : undefined), value);
}

export function text(value: unknown): string | undefined {
  return typeof value === "string" ? value : undefined;
}

function time(value: unknown): number | undefined {
  return integerUpTo(LATEST_TIME, value);
}

function count(value: unknown): number | undefined {
  return integerUpTo(HIGHEST_COUNT, value);
}

function integerUpTo(highest: number, value: unknown): number | undefined {
  return typeof value === "number" && Number.isInteger(value) && value >= 0 && value <= highest ? value : undefined;
}

function isAbsentOr<Value>(check: (value: unknown) => Value | undefined, value: unknown): boolean {
  return value === undefined || check(value) !== undefined;
}

function isRecord(value: unknown): value is Record<string, unknown> {
  return typeof value === "object" && value !== null && !Array.isArray(value);
}

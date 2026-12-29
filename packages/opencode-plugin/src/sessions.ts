import { runAlive } from "./alive.ts";
import {
  type ListedSession,
  type LookupTrigger,
  type MappedEvent,
  mapEvent,
  mapListedSession,
  mapSession,
} from "./map.ts";
import type { Observation, SessionFacts } from "./observation.ts";
import type { Recorder } from "./spool.ts";

export const PAGE_SIZE = 200;

export interface SessionPage {
  readonly data: readonly unknown[];
  readonly cursor: { readonly next?: string | null };
}

export interface SessionsOptions {
  readonly get: (input: { readonly sessionID: string }) => Promise<unknown>;
  readonly list: (input: { readonly limit: number; readonly cursor?: string }) => Promise<SessionPage>;
  readonly now: () => number;
  readonly processStartedAt: number;
  readonly recorder: Recorder;
}

export interface Sessions {
  readonly open: ReadonlySet<string>;
  readonly receive: (event: unknown) => void;
  readonly rebuild: () => Promise<void>;
}

export function createSessions({ get, list, now, processStartedAt, recorder }: SessionsOptions): Sessions {
  const known = new Set<string>();
  const lookups = new Set<string>();
  const open = new Set<string>();
  const endedBeforeRebuild = new Set<string>();
  let rebuilt = false;

  function receive(event: unknown): void {
    const mapped = mapEvent(event);
    switch (mapped.outcome) {
      case "observation":
        recorder.write(mapped.observation);
        follow(mapped);
        break;
      case "lookup":
        void lookUp(mapped.trigger);
        break;
      case "unexpectedEvent":
        recorder.count("unexpectedEvent");
        if (mapped.endedSessionID !== undefined) endRun(mapped.endedSessionID);
        break;
      case "nothing":
        break;
    }
  }

  function follow({ eventType, observation }: Extract<MappedEvent, { outcome: "observation" }>): void {
    const { id, at, kind, sessionID } = observation;
    if (kind === "run.started") open.add(sessionID);
    if (kind === "run.ended") endRun(sessionID);
    if (eventType === "session.created") known.add(sessionID);
    else if (eventType !== "session.deleted" && !known.has(sessionID)) void lookUp({ eventID: id, at, sessionID });
  }

  function endRun(sessionID: string): void {
    open.delete(sessionID);
    if (!rebuilt) endedBeforeRebuild.add(sessionID);
  }

  async function lookUp({ eventID, at, sessionID }: LookupTrigger): Promise<void> {
    if (lookups.has(sessionID)) return;
    lookups.add(sessionID);
    try {
      const facts = mapSession(await get({ sessionID }));
      if (facts === undefined) {
        recorder.count("callFailed");
        return;
      }
      known.add(sessionID);
      recorder.write(sessionSeen(`seen-${eventID}`, at, sessionID, facts));
    } catch {
      recorder.count("callFailed");
    } finally {
      lookups.delete(sessionID);
    }
  }

  async function rebuild(): Promise<void> {
    try {
      const sessions = await readSessionsOfThisProcess();
      for (const session of sessions) if (isUnderWay(session)) take(session);
    } catch {
      recorder.count("callFailed");
    } finally {
      rebuilt = true;
      endedBeforeRebuild.clear();
    }
  }

  async function readSessionsOfThisProcess(): Promise<readonly ListedSession[]> {
    const sessions: ListedSession[] = [];
    let next: string | null | undefined;
    do {
      const page = await list({ limit: PAGE_SIZE, ...(next && { cursor: next }) });
      for (const listed of page.data) {
        const session = mapListedSession(listed);
        if (session === undefined) throw new TypeError("a listed session lacks a field");
        if (session.updatedAt < processStartedAt) return sessions;
        sessions.push(session);
      }
      next = page.data.length === 0 ? undefined : page.cursor.next;
    } while (next);
    return sessions;
  }

  function isUnderWay({ sessionID, busyAt, idleAt = 0 }: ListedSession): boolean {
    // A server stopped during a run leaves its session marked busy for good.
    const isBusy = busyAt !== undefined && busyAt > idleAt && busyAt >= processStartedAt;
    return isBusy && !endedBeforeRebuild.has(sessionID);
  }

  function take({ sessionID, updatedAt, facts }: ListedSession): void {
    const at = now();
    known.add(sessionID);
    open.add(sessionID);
    recorder.write(sessionSeen(`seen-${sessionID}-${updatedAt}`, at, sessionID, facts));
    recorder.write(runAlive(sessionID, at));
  }

  return { open, receive, rebuild };
}

function sessionSeen(id: string, at: number, sessionID: string, data: SessionFacts): Observation {
  return { id, source: "opencode.server", kind: "session.seen", at, sessionID, data };
}

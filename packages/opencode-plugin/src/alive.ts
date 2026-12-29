import type { Observation } from "./observation.ts";

export const ALIVE_INTERVAL_MS = 60_000;
const MINUTE_MS = 60_000;

/** Calls `run` again and again and gives the function that stops it. */
export type Every = (milliseconds: number, run: () => void) => () => void;

export interface RunAliveOptions {
  readonly openSessions: ReadonlySet<string>;
  readonly every: Every;
  readonly now: () => number;
  readonly write: (observation: Observation) => void;
}

export function startRunAlive({ openSessions, every, now, write }: RunAliveOptions): () => void {
  return every(ALIVE_INTERVAL_MS, () => {
    const at = now();
    for (const sessionID of openSessions) write(runAlive(sessionID, at));
  });
}

export function runAlive(sessionID: string, at: number): Observation {
  const id = `alive-${sessionID}-${Math.floor(at / MINUTE_MS)}`;
  return { id, source: "opencode.server", kind: "run.alive", at, sessionID, data: {} };
}

export const systemEvery: Every = (milliseconds, run) => {
  const timer = setInterval(run, milliseconds);
  return () => clearInterval(timer);
};

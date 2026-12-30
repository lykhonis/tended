import { setTimeout as sleep } from "node:timers/promises";
import { runAlive } from "../../src/alive.ts";
import type { Observation, RequestType, RunOutcome, ServerObservation, SessionFacts } from "../../src/observation.ts";

const minute = 60_000;
const second = 1000;

type KindAndData<Fact> = Fact extends ServerObservation ? Pick<Fact, "kind" | "data"> : never;
type Happening = KindAndData<ServerObservation>;

interface Session {
  readonly id: string;
  readonly folder: string;
  readonly title?: string;
  readonly parent?: string;
}

export interface Stage {
  readonly now: () => number;
  readonly write: (observation: Observation) => void;
}

function createActors({ now, write }: Stage) {
  const running = new Set<string>();
  let count = 0;

  function happen(session: Session, at: number, what: Happening): void {
    count += 1;
    write({ id: `sample-${count}`, source: "opencode.server", at, sessionID: session.id, ...what });
  }

  return {
    seen({ id, folder, title, parent }: Session, at = now()): void {
      const facts: SessionFacts = {
        directory: `/Users/sample/work/${folder}`,
        projectID: `project-${folder}`,
        createdAt: at,
        ...(title !== undefined && { title }),
        ...(parent !== undefined && { parentID: parent }),
      };
      happen({ id, folder }, at, { kind: "session.seen", data: facts });
    },
    renamed(session: Session, title: string): void {
      happen(session, now(), { kind: "session.seen", data: { title } });
    },
    prompted(session: Session, at = now()): void {
      happen(session, at, { kind: "prompt.sent", data: { messageID: `message-${count}`, automation: false } });
    },
    started(session: Session, at = now()): void {
      running.add(session.id);
      happen(session, at + 5, { kind: "run.started", data: {} });
    },
    ended(session: Session, outcome: RunOutcome = "succeeded", at = now()): void {
      running.delete(session.id);
      happen(session, at, { kind: "run.ended", data: { outcome } });
    },
    asked(session: Session, type: RequestType, requestID: string, at = now()): void {
      happen(session, at, { kind: "owner.asked", data: { requestID, type } });
    },
    answered(session: Session, type: RequestType, requestID: string, at = now()): void {
      happen(session, at, { kind: "owner.answered", data: { requestID, type } });
    },
    alive(at = now()): void {
      for (const session of running) write(runAlive(session, at));
    },
  };
}

type Actors = ReturnType<typeof createActors>;

const rounding: Session = {
  id: "ses_rounding",
  folder: "acme-storefront",
  title: "Fix rounding in the checkout total",
};
const columns: Session = { id: "ses_columns", folder: "harbor-api", title: "Rename the export columns" };
const guide: Session = {
  id: "ses_guide",
  folder: "atlas-docs",
  title: "Rewrite the onboarding guide so that it covers teams, roles and the new import, step by step",
};
const dates: Session = { id: "ses_dates", folder: "harbor-api", title: "Upgrade the date library" };
const notes: Session = { id: "ses_notes", folder: "field-notes" };

type RunInMinutesAgo = readonly [start: number, end: number, outcome: RunOutcome];

const endedSessions: readonly (Session & { readonly runs: readonly RunInMinutesAgo[] })[] = [
  { id: "ses_icons", folder: "field-notes", runs: [[402, 391, "succeeded"]] },
  {
    id: "ses_search",
    folder: "field-notes",
    title: "Make search ignore accents",
    runs: [
      [365, 318, "succeeded"],
      [204, 188, "interrupted"],
    ],
  },
  {
    id: "ses_invoice",
    folder: "acme-storefront",
    title: "Print the invoice number on every page",
    runs: [[290, 281, "succeeded"]],
  },
  { id: "ses_flaky", folder: "harbor-api", title: "Find the flaky upload test", runs: [[150, 122, "failed"]] },
  { ...rounding, runs: [[255, 214, "succeeded"]] },
  { ...columns, runs: [[118, 101, "succeeded"]] },
  { ...guide, runs: [[96, 71, "succeeded"]] },
  { ...dates, runs: [[38, 2, "succeeded"]] },
];

function tellTheDay({ seen, prompted, started, ended }: Actors, now: number): void {
  const midnight = new Date(now).setHours(0, 0, 0, 0);
  for (const { runs, ...session } of endedSessions) {
    const today = runs.filter(([start]) => now - start * minute > midnight);
    today.forEach(([start, end, outcome], index) => {
      const at = now - start * minute;
      if (index === 0) seen(session, at);
      prompted(session, at);
      started(session, at);
      ended(session, outcome, now - end * minute);
    });
  }
}

type Wait = (seconds: number) => Promise<void>;

async function runSubagent(
  actors: Actors,
  parent: Session,
  number: number,
  title: string,
  wait: Wait,
  seconds: number,
) {
  const subagent = { id: `${parent.id}_sub_${number}`, folder: parent.folder, title, parent: parent.id };
  actors.seen(subagent);
  actors.started(subagent);
  await wait(seconds);
  actors.ended(subagent);
}

async function fixRounding(actors: Actors, wait: Wait): Promise<void> {
  const searches = ["Find every caller of the old total", "Check currencies without cents", "Read the failing tests"];
  for (let turn = 0; ; turn += 1) {
    actors.prompted(rounding);
    actors.started(rounding);
    await wait(6);
    const jobs = searches.map(async (title, index) => {
      await wait(index * 7);
      await runSubagent(actors, rounding, turn * searches.length + index, title, wait, 16 + index * 9);
    });
    await Promise.all(jobs);
    await wait(8);
    actors.ended(rounding);
    await wait(22);
  }
}

async function renameColumns(actors: Actors, wait: Wait): Promise<void> {
  for (let turn = 0; ; turn += 1) {
    await wait(turn === 0 ? 50 : 26);
    actors.answered(columns, "permission", `permission-${turn}`);
    await wait(14);
    actors.asked(columns, "form", `form-${turn}`);
    await wait(12);
    actors.answered(columns, "form", `form-${turn}`);
    await wait(18);
    actors.ended(columns);
    await wait(15);
    actors.prompted(columns);
    actors.started(columns);
    await wait(9);
    actors.asked(columns, "permission", `permission-${turn + 1}`);
  }
}

async function rewriteGuide(actors: Actors, wait: Wait): Promise<void> {
  for (let turn = 0; ; turn += 1) {
    await wait(19);
    await runSubagent(actors, guide, turn, turn % 2 === 0 ? "Compare with the old guide" : "Check the links", wait, 24);
  }
}

async function writeNotesInASessionTitledLater(actors: Actors, wait: Wait): Promise<void> {
  await wait(35);
  actors.seen(notes);
  actors.prompted(notes);
  actors.started(notes);
  await wait(13);
  actors.renamed(notes, "Draft the release notes");
  await wait(40);
  actors.ended(notes, "failed");
}

export async function playSessions(stage: Stage, signal: AbortSignal): Promise<void> {
  const actors = createActors(stage);
  const { asked, prompted, started, alive } = actors;
  const now = stage.now();
  tellTheDay(actors, now);
  for (const [session, minutes] of [
    [columns, 9],
    [guide, 27],
  ] as const) {
    prompted(session, now - minutes * minute);
    started(session, now - minutes * minute);
  }
  asked(columns, "permission", "permission-0", now - 2 * minute);
  alive();

  const wait: Wait = (seconds) => sleep(seconds * second, undefined, { signal });
  const plays = [fixRounding, renameColumns, rewriteGuide, writeNotesInASessionTitledLater].map((play) =>
    play(actors, wait),
  );
  const breathing = async () => {
    while (true) {
      await wait(minute / second);
      alive();
    }
  };
  const ends = await Promise.allSettled([...plays, breathing()]);
  for (const session of [rounding, columns, guide, notes]) actors.ended(session, "interrupted");
  const failure = ends.find((end) => end.status === "rejected" && !signal.aborted);
  if (failure?.status === "rejected") throw failure.reason;
}

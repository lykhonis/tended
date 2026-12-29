export type EventSource = "opencode.server" | "opencode.tui";

interface Fact<Source extends EventSource, Kind extends string, Data> {
  readonly id: string;
  readonly source: Source;
  readonly kind: Kind;
  readonly at: number;
  readonly data: Data;
}

interface SessionFact<Kind extends string, Data> extends Fact<"opencode.server", Kind, Data> {
  readonly sessionID: string;
}

interface ViewFact<Kind extends string, Data> extends Fact<"opencode.tui", Kind, Data> {
  readonly sessionID?: string;
}

type Empty = Readonly<Record<string, never>>;

export type RequestType = "permission" | "form";
export type RunOutcome = "succeeded" | "failed" | "interrupted";
export type TerminalFocus = "focused" | "notFocused" | "unknown";

export const DROP_REASONS = ["writeFailed", "sizeLimit", "oversized", "unexpectedEvent", "callFailed"] as const;
export type DropReason = (typeof DROP_REASONS)[number];

export interface SessionFacts {
  readonly directory: string;
  readonly projectID: string;
  readonly parentID?: string;
  readonly title?: string;
  readonly createdAt: number;
}

export type ServerObservation =
  | SessionFact<"session.seen", Partial<SessionFacts>>
  | SessionFact<"session.removed", Empty>
  | SessionFact<"prompt.sent", { readonly messageID: string; readonly automation: boolean }>
  | SessionFact<"run.started", Empty>
  | SessionFact<"run.alive", Empty>
  | SessionFact<"run.ended", { readonly outcome: RunOutcome }>
  | SessionFact<"response.finished", { readonly outputTokens: number }>
  | SessionFact<"owner.asked" | "owner.answered", { readonly requestID: string; readonly type: RequestType }>
  | SessionFact<"result.viewed", { readonly finishedAt: number }>;

export type ViewObservation =
  | ViewFact<"view.changed", { readonly instanceID: string; readonly focus: TerminalFocus }>
  | ViewFact<"view.alive" | "view.closed", { readonly instanceID: string }>;

export type SpoolObservation =
  | Fact<EventSource, "spool.opened" | "spool.closed", Empty>
  | Fact<EventSource, "spool.dropped", { readonly count: number; readonly reason: DropReason }>;

export type Observation = ServerObservation | ViewObservation | SpoolObservation;

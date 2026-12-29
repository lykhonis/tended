import { ALIVE_INTERVAL_MS, type Every } from "./alive.ts";
import type { TerminalFocus, ViewObservation } from "./observation.ts";

export interface Route {
  readonly type: string;
  readonly sessionID?: string;
}

export type ViewInput =
  | { readonly type: "route"; readonly route: Route }
  | { readonly type: "focus" }
  | { readonly type: "blur" }
  | { readonly type: "key" }
  | { readonly type: "suspend" };

export interface ViewState {
  readonly sessionID: string | undefined;
  readonly focus: TerminalFocus;
}

export interface ViewOptions {
  readonly instanceID: string;
  /** While true, input says nothing about the focus. */
  readonly isSuspended: () => boolean;
  readonly every: Every;
  readonly now: () => number;
  readonly write: (observation: ViewObservation) => void;
}

export interface View {
  /** The first input is the route at the start, and is always written. */
  readonly receive: (input: ViewInput) => void;
  readonly close: () => void;
}

const START: ViewState = { sessionID: undefined, focus: "unknown" };

/** Gives the same state object when the input changes nothing. */
export function nextView(state: ViewState, input: ViewInput): ViewState {
  switch (input.type) {
    case "route": {
      const sessionID = sessionInFront(input.route);
      return sessionID === state.sessionID ? state : { ...state, sessionID };
    }
    case "focus":
      return withFocus(state, "focused");
    case "blur":
      return withFocus(state, "notFocused");
    case "key":
      // Keys reach only the terminal that has focus.
      return state.focus === "unknown" ? withFocus(state, "focused") : state;
    case "suspend":
      // The renderer sends no second blur, so notFocused must last until it reports the return.
      return state.focus === "focused" ? withFocus(state, "unknown") : state;
  }
}

export function openView({ instanceID, isSuspended, every, now, write }: ViewOptions): View {
  let state = START;
  let isStarted = false;
  let written = 0;

  function nextFact() {
    written += 1;
    return { id: `tui-${instanceID}-${written}`, source: "opencode.tui", at: now() } as const;
  }

  function inFront() {
    return state.sessionID === undefined ? {} : { sessionID: state.sessionID };
  }

  function writeChanged(): void {
    write({ ...nextFact(), kind: "view.changed", ...inFront(), data: { instanceID, focus: state.focus } });
  }

  function writeAlive(): void {
    if (isSuspended()) receive({ type: "suspend" });
    if (state.focus !== "focused") return;
    write({ ...nextFact(), kind: "view.alive", ...inFront(), data: { instanceID } });
  }

  function receive(input: ViewInput): void {
    const next = nextView(state, input.type !== "route" && isSuspended() ? { type: "suspend" } : input);
    if (isStarted && next === state) return;
    isStarted = true;
    state = next;
    writeChanged();
  }

  const stopAlive = every(ALIVE_INTERVAL_MS, writeAlive);

  function close(): void {
    stopAlive();
    write({ ...nextFact(), kind: "view.closed", data: { instanceID } });
  }

  return { receive, close };
}

function sessionInFront({ type, sessionID }: Route): string | undefined {
  return type === "session" ? sessionID : undefined;
}

function withFocus(state: ViewState, focus: TerminalFocus): ViewState {
  return state.focus === focus ? state : { ...state, focus };
}

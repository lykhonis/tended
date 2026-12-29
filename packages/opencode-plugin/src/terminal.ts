import type { RendererControlState } from "@opentui/core";
import type { Every } from "./alive.ts";
import type { Spool } from "./spool.ts";
import { openView, type Route, type ViewInput } from "./view.ts";

const SUSPENDED: `${RendererControlState}` = "explicit_suspended";

interface Emitter<Name extends string> {
  on(name: Name, listener: () => void): unknown;
  off(name: Name, listener: () => void): unknown;
}

export interface TerminalRenderer extends Emitter<"frame" | "focus" | "blur"> {
  readonly controlState: string;
  readonly keyInput: Emitter<"keypress">;
  readonly stdin: Emitter<"pause">;
}

export interface TerminalOptions {
  readonly renderer: TerminalRenderer;
  readonly router: { readonly current: () => Route };
  readonly spool: Spool;
  readonly every: Every;
  readonly now: () => number;
}

/** Records the session in front and the focus, and gives the function that stops it. */
export function followTerminal({ renderer, router, spool, every, now }: TerminalOptions): () => void {
  const { keyInput, stdin } = renderer;
  const isSuspended = () => renderer.controlState === SUSPENDED;
  const view = openView({ instanceID: spool.instanceID, isSuspended, every, now, write: spool.write });
  let isStopped = false;

  const receive = (input: ViewInput) => () => view.receive(input);
  const onFocus = receive({ type: "focus" });
  const onBlur = receive({ type: "blur" });
  const onKey = receive({ type: "key" });

  function onPause(): void {
    if (isSuspended()) view.receive({ type: "suspend" });
  }

  function readRoute(): void {
    try {
      view.receive({ type: "route", route: router.current() });
    } catch {
      spool.count("callFailed");
      stop();
    }
  }

  function stop(): void {
    if (isStopped) return;
    isStopped = true;
    renderer.off("frame", readRoute);
    renderer.off("focus", onFocus);
    renderer.off("blur", onBlur);
    keyInput.off("keypress", onKey);
    stdin.off("pause", onPause);
    view.close();
    spool.close();
  }

  // opencode reports no route change, but it draws every one.
  renderer.on("frame", readRoute);
  renderer.on("focus", onFocus);
  renderer.on("blur", onBlur);
  keyInput.on("keypress", onKey);
  // The renderer reports no suspension, but it stops reading its input in each one.
  stdin.on("pause", onPause);
  readRoute();
  return stop;
}

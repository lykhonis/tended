import { randomBytes } from "node:crypto";
import { Plugin } from "@opencode/plugin";
import { startRunAlive, systemEvery } from "./alive.ts";
import { installFilePath, PLUGIN_ID, readFileIfPresent, readSpoolDirectory } from "./install.ts";
import { EVENT_TYPES } from "./map.ts";
import { createSessions } from "./sessions.ts";
import { openSpool, systemFiles } from "./spool.ts";

export default Plugin.define({
  id: PLUGIN_ID,
  setup({ event, options, session }) {
    const directory = readSpoolDirectory({ path: installFilePath(), options, readFile: readFileIfPresent });
    const subscription = new AbortController();
    const events = event.subscribe({ types: EVENT_TYPES, signal: subscription.signal });

    const now = Date.now;
    const spool = openSpool({
      directory,
      part: "server",
      processID: process.pid,
      now,
      randomBytes,
      files: systemFiles,
    });
    const sessions = createSessions({
      get: (input) => session.get(input),
      list: (input) => session.list(input),
      now,
      processStartedAt: now() - process.uptime() * 1000,
      recorder: spool,
    });
    const stopRunAlive = startRunAlive({ openSessions: sessions.open, every: systemEvery, now, write: spool.write });

    function stop(): void {
      stopRunAlive();
      spool.close();
      subscription.abort();
    }

    function receive(received: unknown): void {
      try {
        sessions.receive(received);
      } catch {
        spool.count("callFailed");
      }
    }

    async function receiveEvents(): Promise<void> {
      try {
        for await (const received of events) receive(received);
      } catch {
        // A stream that fails is counted below, like one that ends.
      }
      if (subscription.signal.aborted) return;
      spool.count("callFailed");
      stop();
    }

    void receiveEvents();
    void sessions.rebuild();
    return stop;
  },
});

import { randomBytes } from "node:crypto";
import { Plugin } from "@opencode/plugin/tui";
import { systemEvery } from "./alive.ts";
import { installFilePath, PLUGIN_ID, readFileIfPresent, readSpoolDirectory } from "./install.ts";
import { openSpool, systemFiles } from "./spool.ts";
import { followTerminal } from "./terminal.ts";

export default Plugin.define({
  id: PLUGIN_ID,
  setup({ options, renderer, ui }) {
    const directory = readSpoolDirectory({ path: installFilePath(), options, readFile: readFileIfPresent });
    const now = Date.now;
    const spool = openSpool({
      directory,
      part: "tui",
      processID: process.pid,
      now,
      randomBytes,
      files: systemFiles,
    });
    return followTerminal({ renderer, router: ui.router, spool, every: systemEvery, now });
  },
});

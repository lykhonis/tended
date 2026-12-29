import { type Host, runApp, systemHost } from "../../src/app.ts";
import { sampleDependencies } from "./sample.ts";

const [appFolder, startDelay] = process.argv.slice(2);
if (appFolder === undefined) throw new Error("usage: interrupt-driver.ts <app folder> [start delay in ms]");
const delay = Number(startDelay ?? 0);
const host: Host = {
  ...systemHost,
  start: (executable) => {
    const app = systemHost.start(executable);
    const until = Date.now() + delay;
    while (Date.now() < until);
    return app;
  },
};
process.exit(await runApp("debug", appFolder, sampleDependencies([], false, appFolder), host));

import { runApp, systemHost } from "../../src/app.ts";
import { sampleDependencies } from "./sample.ts";

const [appFolder] = process.argv.slice(2);
if (appFolder === undefined) throw new Error("usage: interrupt-driver.ts <app folder>");
process.exit(await runApp("debug", appFolder, sampleDependencies([], false, appFolder), systemHost));

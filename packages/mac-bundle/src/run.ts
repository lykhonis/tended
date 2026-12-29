import { runApp, systemHost } from "./app.ts";
import { fail, messageOf } from "./failure.ts";
import { parseConfiguration } from "./parts.ts";
import { appFolder, systemDependencies } from "./system.ts";

const configuration = parseConfiguration(process.argv.slice(2));
if (configuration === undefined) fail("usage: run.ts <debug|release>", 2);

try {
  process.exit(await runApp(configuration, appFolder, systemDependencies(), systemHost));
} catch (error) {
  fail(messageOf(error), 1);
}

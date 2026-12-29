import { createBundle } from "./bundle.ts";
import { fail, messageOf } from "./failure.ts";
import { parseConfiguration } from "./parts.ts";
import { appFolder, systemDependencies } from "./system.ts";

const configuration = parseConfiguration(process.argv.slice(2));
if (configuration === undefined) fail("usage: main.ts <debug|release>", 2);

try {
  console.log(createBundle(configuration, appFolder, systemDependencies()));
} catch (error) {
  fail(messageOf(error), 1);
}

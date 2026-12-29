import { execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { copyPlugin } from "../../opencode-plugin/tools/copy-plugin.ts";
import { createBundle } from "./bundle.ts";
import { parseConfiguration } from "./parts.ts";

const appFolder = fileURLToPath(new URL("../../../apps/mac", import.meta.url));

function fail(message: string, code: number): never {
  console.error(`mac-bundle: ${message}`);
  process.exit(code);
}

const configuration = parseConfiguration(process.argv.slice(2));
if (configuration === undefined) fail("usage: main.ts <debug|release>", 2);

try {
  const bundle = createBundle(configuration, appFolder, {
    prefix: process.env.BUNDLE_ID_PREFIX,
    run: (command, args) => {
      execFileSync(command, args, { cwd: appFolder, stdio: "inherit" });
    },
    capture: (command, args) =>
      execFileSync(command, args, { cwd: appFolder, stdio: ["ignore", "pipe", "inherit"], encoding: "utf8" }),
    files: {
      read: (path) => (existsSync(path) ? readFileSync(path, "utf8") : undefined),
      write: writeFileSync,
      copy: copyFileSync,
      createFolder: (path) => {
        mkdirSync(path, { recursive: true });
      },
      remove: (path) => rmSync(path, { recursive: true, force: true }),
    },
    copyPlugin,
  });
  console.log(bundle);
} catch (error) {
  fail(error instanceof Error ? error.message : String(error), 1);
}

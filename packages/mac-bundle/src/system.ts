import { execFileSync } from "node:child_process";
import { copyFileSync, existsSync, mkdirSync, readFileSync, rmSync, writeFileSync } from "node:fs";
import { fileURLToPath } from "node:url";
import { copyPlugin } from "../../opencode-plugin/tools/copy-plugin.ts";
import type { Dependencies } from "./bundle.ts";

export const appFolder = fileURLToPath(new URL("../../../apps/mac", import.meta.url));

export function systemDependencies(): Dependencies {
  return {
    prefix: process.env.BUNDLE_ID_PREFIX,
    identity: process.env.SIGNING_IDENTITY,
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
  };
}

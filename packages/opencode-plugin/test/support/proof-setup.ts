import { mkdirSync } from "node:fs";
import { join } from "node:path";
import manifest from "../../package.json" with { type: "json" };
import { copyPlugin } from "../../tools/copy-plugin.ts";
import { configureFakeModel, sandboxFolder, writeJSON } from "./model-setup.ts";

export interface ProofFolders {
  readonly config: string;
  readonly plugin: string;
  readonly installFile: string;
  readonly spool: string;
  readonly locations: readonly [string, string, string];
}

export function proofFolders(sandbox: string): ProofFolders {
  const config = join(sandbox, "config", "opencode");
  const plugin = join(config, "plugins", manifest.name);
  const location = (name: string) => join(sandbox, "locations", name);
  return {
    config,
    plugin,
    installFile: join(plugin, "install.json"),
    spool: join(sandbox, "spool"),
    locations: [location("one"), location("two"), location("three")],
  };
}

async function setUp(): Promise<void> {
  const sandbox = sandboxFolder();
  const { config, plugin, installFile, spool, locations } = proofFolders(sandbox);
  for (const folder of [config, spool, ...locations]) mkdirSync(folder, { recursive: true, mode: 0o700 });

  copyPlugin(plugin);
  writeJSON(installFile, { spoolDirectory: spool, version: manifest.version });

  await configureFakeModel(sandbox, config);
  writeJSON(join(config, "cli.json"), { tabs: { mode: "on" } });
}

if (import.meta.main) await setUp();

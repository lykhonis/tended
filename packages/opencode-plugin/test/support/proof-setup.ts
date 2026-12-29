import { fork } from "node:child_process";
import { once } from "node:events";
import { mkdirSync, writeFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import manifest from "../../package.json" with { type: "json" };
import { copyPlugin } from "../../tools/copy-plugin.ts";

export interface ProofFolders {
  readonly config: string;
  readonly plugin: string;
  readonly installFile: string;
  readonly spool: string;
  readonly locations: readonly [string, string, string];
}

export function sandboxFolder(): string {
  const { TRACKER_SANDBOX: sandbox } = process.env;
  if (sandbox === undefined) throw new Error("this runs only inside opencode-sandbox");
  return sandbox;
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

async function startFakeModel(sandbox: string): Promise<number> {
  const model = fork(fileURLToPath(new URL("./fake-model.ts", import.meta.url)), ["0"], {
    detached: true,
    stdio: ["ignore", "inherit", "inherit", "ipc"],
  });
  writeFileSync(join(sandbox, "model.pid"), `${model.pid}\n`);
  const [port]: readonly unknown[] = await once(model, "message", { signal: AbortSignal.timeout(10_000) });
  if (typeof port !== "number") throw new Error("the fake model names no port");
  model.disconnect();
  model.unref();
  return port;
}

function writeJSON(file: string, content: object): void {
  writeFileSync(file, `${JSON.stringify(content, null, 2)}\n`, { mode: 0o600 });
}

async function setUp(): Promise<void> {
  const sandbox = sandboxFolder();
  const { config, plugin, installFile, spool, locations } = proofFolders(sandbox);
  for (const folder of [config, spool, ...locations]) mkdirSync(folder, { recursive: true, mode: 0o700 });

  copyPlugin(plugin);
  writeJSON(installFile, { spoolDirectory: spool, version: manifest.version });

  const port = await startFakeModel(sandbox);
  writeJSON(join(config, "opencode.jsonc"), {
    model: "fake/fake-1",
    providers: {
      fake: {
        package: "@opencode/ai/providers/openai-compatible",
        settings: { baseURL: `http://127.0.0.1:${port}/v1`, apiKey: "none" },
        models: { "fake-1": { name: "Fake 1" } },
      },
    },
    permissions: [{ action: "shell", resource: "*", effect: "ask" }],
  });
  writeJSON(join(config, "cli.json"), { tabs: { mode: "on" } });
}

if (import.meta.main) await setUp();
